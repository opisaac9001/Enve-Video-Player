import Foundation

struct SiloPlaybackSelection: Equatable {
    let quality: PlexVideoQuality
    let mediaIndex: Int
    let audioStreamID: Int?
    let subtitleStreamID: Int?
}

struct SiloActivePlayback {
    let sessionID: String
    let installationID: String
    let playbackAttemptID: String
    let requestedFileID: String
    let stopID: String
    var planAttemptID: String
    var plan: SiloPlaybackPlan
    var selection: SiloPlaybackSelection
    var attemptCount = 1
    var attemptedPlanKeys: [String] = []
    var nextSequence: Int64 = 1
    var lastSourcePosition: Double
    var ended = false
}

enum SiloSubtitleIntent: Equatable {
    case off
    case track(SiloTrackIdentity)
    case unresolved

    var identity: SiloTrackIdentity? {
        if case .track(let identity) = self { return identity }
        return nil
    }
}

extension SiloMediaProvider {
    // MARK: - Source

    func playbackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) -> PlaybackSource? {
        let selection = SiloPlaybackSelection(
            quality: quality, mediaIndex: mediaIndex,
            audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID
        )
        guard let active = activePlayback[item.ratingKey], !active.ended, active.selection == selection else {
            return nil
        }
        return playbackSource(for: active.plan)
    }

    /// The plan URL is replayed as issued; the account token rides it only on the saved server's origin.
    func playbackSource(for plan: SiloPlaybackPlan) -> PlaybackSource? {
        let resolved: URL?
        if let absolute = URL(string: plan.stream.url), absolute.scheme != nil {
            resolved = absolute
        } else {
            resolved = URL(string: normalizedBase + plan.stream.url)
        }
        guard let resolved else { return nil }
        let timeline = plan.timeline
        func source(_ url: URL, headers: [String: String]) -> PlaybackSource {
            let isHLS = plan.delivery.hasSuffix("_hls")
            return PlaybackSource(
                url: url,
                headers: headers,
                container: isHLS ? "hls" : plan.stream.container,
                isHLS: isHLS,
                startPositionMillis: Int(((timeline.playerStartSeconds + timeline.timelineOffsetSeconds) * 1000).rounded()),
                timelineOffsetMillis: Int((timeline.timelineOffsetSeconds * 1000).rounded()),
                sourceDurationMillis: plan.source.durationSeconds.map { Int(($0 * 1000).rounded()) },
                requiresServerSeek: !timeline.canSeekAnywhere
            )
        }
        guard SiloOrigin.serialize(resolved.absoluteString) == SiloOrigin.serialize(normalizedBase),
              let accessToken, !accessToken.isEmpty,
              var components = URLComponents(url: resolved, resolvingAgainstBaseURL: false)
        else { return source(resolved, headers: plan.stream.headers) }
        var items = components.queryItems ?? []
        if !items.contains(where: { $0.name == "token" }) {
            items.append(URLQueryItem(name: "token", value: accessToken))
            components.queryItems = items
            components.percentEncodedQuery = components.percentEncodedQuery?
                .replacingOccurrences(of: "+", with: "%2B")
        }
        var headers = plan.stream.headers
        headers["Authorization"] = "Bearer \(accessToken)"
        if let profileID { headers["X-Profile-Id"] = profileID }
        if let profileToken, !profileToken.isEmpty { headers["X-Profile-Token"] = profileToken }
        return source(components.url ?? resolved, headers: headers)
    }

    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?
    ) async -> PlaybackSource? {
        await preparePlaybackSource(
            item: item, quality: quality, mediaIndex: mediaIndex,
            audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID,
            offsetMillis: offsetMillis,
            reason: offsetMillis == nil ? .start : .selectionChange
        )
    }

    /// `offsetMillis` is a source position. The server route decides direct, remux or transcode.
    func preparePlaybackSource(
        item: PlexPlayable,
        quality: PlexVideoQuality,
        mediaIndex: Int,
        audioStreamID: Int?,
        subtitleStreamID: Int?,
        offsetMillis: Int?,
        reason: PlaybackPreparationReason
    ) async -> PlaybackSource? {
        lastPlaybackError = nil
        let key = item.ratingKey
        if reason == .start {
            serverEndedItems.remove(key)
        } else if serverEndedItems.contains(key) {
            lastPlaybackError = .playbackSessionEnded
            return nil
        }
        let selection = SiloPlaybackSelection(
            quality: quality, mediaIndex: mediaIndex,
            audioStreamID: audioStreamID, subtitleStreamID: subtitleStreamID
        )
        let position = Double(max(0, offsetMillis ?? item.resumeMillis)) / 1000
        do {
            try await ensureFreshAccessToken()
            let active = try await establishPlayback(key: key, selection: selection, position: position, reason: reason)
            return playbackSource(for: active.plan)
        } catch let error as SiloError {
            lastPlaybackError = error
        } catch {
            lastPlaybackError = .playbackUnavailable(error.localizedDescription)
        }
        return nil
    }

    private func establishPlayback(
        key: String,
        selection: SiloPlaybackSelection,
        position: Double,
        reason: PlaybackPreparationReason
    ) async throws -> SiloActivePlayback {
        guard let version = try await playableVersion(key: key, mediaIndex: selection.mediaIndex) else {
            throw SiloError.noPlayableVersion
        }
        let previous = activePlayback[key]
        if reason != .start, let current = previous, !current.ended, current.requestedFileID == version.fileId {
            let operation: String
            switch reason {
            case .recovery:
                operation = "failure_recovery"
            case .seek:
                operation = "seek_reanchor"
            default:
                operation = current.selection.quality != selection.quality ? "quality_change" : "track_change"
            }
            do {
                return try await replan(current, key: key, operation: operation, selection: selection, version: version, position: position)
            } catch SiloError.problem(let problem) where problem.status == 404 || problem.status == 409 {
                markEnded(key: key, sessionID: current.sessionID, byServer: false)
            }
        }

        var active = try await start(key: key, selection: selection, version: version, startPosition: position)
        if let previous, !previous.ended, previous.sessionID != active.sessionID {
            await stop(previous, position: previous.lastSourcePosition)
        }
        let intent = subtitleIntent(selection.subtitleStreamID, version: version, inventory: active.plan.subtitle.inventory)
        if intent != .unresolved, intent.identity?.id != active.plan.selectedTracks.subtitle?.id {
            active = try await replan(active, key: key, operation: "track_change", selection: selection, version: version, position: position)
        }
        return active
    }

    func playableVersion(key: String, mediaIndex: Int) async throws -> SiloWatchFileVersion? {
        let watch: SiloWatchDetail
        if let cached = watchDetails[key] { watch = cached } else { watch = try await watchDetail(key) }
        return watch.versions.indices.contains(mediaIndex) ? watch.versions[mediaIndex] : watch.versions.first
    }

    private func start(
        key: String,
        selection: SiloPlaybackSelection,
        version: SiloWatchFileVersion,
        startPosition: Double
    ) async throws -> SiloActivePlayback {
        guard let profileID else { throw SiloError.missingProfile }
        var capabilities = try await currentPlaybackCapabilities()
        let device = SiloPlaybackDeviceProfile.current
        let attemptID = UUID().uuidString.lowercased()
        func startBody(_ capabilities: SiloPlaybackCapabilities) throws -> Data {
            try body(SiloPlaybackStartBody(
                installationId: capabilities.installationId ?? "",
                fileId: version.fileId,
                profileId: profileID,
                playbackAttemptId: attemptID,
                clientFeatures: Self.clientFeatures(capabilities),
                qualityPreference: SiloPlaybackDeviceProfile.qualityPreference(for: selection.quality),
                startPosition: startPosition,
                audioTrackIndex: Self.requestedAudioIndex(selection.audioStreamID, version: version),
                clientCapabilities: device.clientCapabilities,
                clientPlaybackContext: device.playbackContext
            ))
        }
        let decision: SiloPlaybackDecision
        do {
            decision = try await postStart(try startBody(capabilities))
        } catch SiloError.problem(let problem) where problem.code == "installation_changed" {
            capabilities = try await currentPlaybackCapabilities(force: true)
            decision = try await postStart(try startBody(capabilities))
        }
        guard decision.outcome == "playable", let plan = decision.playbackPlan,
              let sessionID = plan.sessionId ?? decision.sessionId
        else { throw SiloError.playbackUnavailable(decision.terminal?.message ?? "") }
        let active = SiloActivePlayback(
            sessionID: sessionID,
            installationID: capabilities.installationId ?? "",
            playbackAttemptID: attemptID,
            requestedFileID: version.fileId,
            stopID: UUID().uuidString.lowercased(),
            planAttemptID: UUID().uuidString.lowercased(),
            plan: plan,
            selection: selection,
            lastSourcePosition: startPosition
        )
        activePlayback[key] = active
        return active
    }

    // Idempotent on playback_attempt_id plus body digest, so a lost reply retries the identical body.
    private func postStart(_ payload: Data) async throws -> SiloPlaybackDecision {
        var attempt = 0
        while true {
            do {
                return try await send(SiloPlaybackDecision.self) {
                    var urlRequest = try request("/playback/start", method: "POST", body: payload)
                    urlRequest.timeoutInterval = 45
                    return urlRequest
                }
            } catch where attempt < 2 && Self.isTransient(error) {
                attempt += 1
                try await Task.sleep(for: .seconds(attempt))
            }
        }
    }

    private func replan(
        _ current: SiloActivePlayback,
        key: String,
        operation: String,
        selection: SiloPlaybackSelection,
        version: SiloWatchFileVersion,
        position: Double
    ) async throws -> SiloActivePlayback {
        let capabilities = try await currentPlaybackCapabilities()
        let device = SiloPlaybackDeviceProfile.current
        let isRecovery = operation == "failure_recovery"
        let attemptedKeys = isRecovery
            ? Array((current.attemptedPlanKeys + [current.plan.planAttemptKey]).suffix(16))
            : current.attemptedPlanKeys
        let attemptCount = isRecovery ? current.attemptCount + 1 : current.attemptCount
        guard attemptCount <= 8 else { throw SiloError.playbackUnavailable("") }
        let audio: SiloTrackIdentity?
        if let index = selection.audioStreamID, index != current.selection.audioStreamID {
            audio = SiloTrackIdentity(id: "file:\(current.plan.effectiveMediaFileId):audio:\(index)", index: index)
        } else {
            audio = current.plan.selectedTracks.audio
        }
        let subtitle: SiloTrackIdentity?
        switch subtitleIntent(selection.subtitleStreamID, version: version, inventory: current.plan.subtitle.inventory) {
        case .off:              subtitle = nil
        case .track(let track): subtitle = track
        case .unresolved:       subtitle = current.plan.selectedTracks.subtitle
        }
        // Seek operations are validated against the current plan's tracks byte-for-byte.
        let tracks = operation == "seek_reanchor"
            ? current.plan.selectedTracks
            : SiloSelectedTracks(audio: audio, subtitle: subtitle)
        let payload = try body(SiloPlaybackReplanBody(
            installationId: current.installationID,
            operation: operation,
            playbackAttemptId: current.playbackAttemptID,
            replanRequestId: UUID().uuidString.lowercased(),
            failedPlanId: current.plan.planId,
            planAttemptId: current.planAttemptID,
            planAttemptKey: current.plan.planAttemptKey,
            attemptedPlanKeys: attemptedKeys,
            attemptCount: attemptCount,
            qualityPreference: SiloPlaybackDeviceProfile.qualityPreference(for: selection.quality),
            failure: isRecovery ? SiloPlaybackFailure(classification: "network_degraded") : nil,
            positionSeconds: position,
            selectedTracks: tracks,
            clientFeatures: Self.clientFeatures(capabilities),
            clientCapabilities: device.clientCapabilities,
            clientPlaybackContext: device.playbackContext
        ))
        let decision: SiloPlaybackDecision
        do {
            decision = try await send(SiloPlaybackDecision.self) {
                var urlRequest = try request(
                    "/playback/\(Self.segment(current.sessionID))/replan",
                    method: "POST",
                    body: payload
                )
                urlRequest.timeoutInterval = 45
                return urlRequest
            }
        } catch SiloError.problem(let problem) where problem.code == "playback_session_ended" {
            markEnded(key: key, sessionID: current.sessionID, byServer: true)
            throw SiloError.playbackSessionEnded
        }
        guard decision.outcome == "playable", let plan = decision.playbackPlan else {
            throw SiloError.playbackUnavailable(decision.terminal?.message ?? "")
        }
        guard var updated = activePlayback[key], updated.sessionID == current.sessionID, !updated.ended else {
            throw CancellationError()
        }
        updated.plan = plan
        updated.planAttemptID = UUID().uuidString.lowercased()
        updated.selection = selection
        updated.attemptCount = attemptCount
        updated.attemptedPlanKeys = attemptedKeys
        updated.lastSourcePosition = position
        activePlayback[key] = updated
        return updated
    }

    func currentPlaybackCapabilities(force: Bool = false) async throws -> SiloPlaybackCapabilities {
        if !force, let cached = playbackCapabilities, Date().timeIntervalSince(cached.fetchedAt) < 60 {
            return cached.value
        }
        let capabilities = try await send(SiloPlaybackCapabilities.self) {
            try request("/playback/capabilities")
        }
        guard capabilities.state == "available", capabilities.allowed,
              capabilities.installationId?.isEmpty == false,
              capabilities.protocolVersions.contains(3)
        else { throw SiloError.playbackUnavailable("Playback isn't available for this Silo account.") }
        playbackCapabilities = (capabilities, Date())
        return capabilities
    }

    static func clientFeatures(_ capabilities: SiloPlaybackCapabilities) -> [String] {
        ["playback_plan_v3", "neutral_playback_v3_contract_v1", "seek_reanchor_v1", "plan_source_duration_v1"]
            .filter(capabilities.features.contains)
    }

    /// Nil when the viewer kept the server's own pick, so its preference resolution still applies.
    static func requestedAudioIndex(_ audioStreamID: Int?, version: SiloWatchFileVersion) -> Int? {
        guard let audioStreamID, (version.audioTracks ?? []).indices.contains(audioStreamID) else { return nil }
        let serverPick = version.effectiveAudioTrackIndex ?? version.audioTracks?.firstIndex { $0.isDefault }
        return audioStreamID == serverPick ? nil : audioStreamID
    }

    /// Maps a player subtitle id onto the plan's inventory by source and flags; never by counting ordinals.
    func subtitleIntent(
        _ subtitleStreamID: Int?,
        version: SiloWatchFileVersion,
        inventory: [SiloSubtitleInventoryItem]
    ) -> SiloSubtitleIntent {
        guard let subtitleStreamID, subtitleStreamID != PlexVideoTrack.subtitlesOffID else { return .off }
        let tracks = version.subtitleTracks ?? []
        let position = subtitleStreamID - 1
        guard tracks.indices.contains(position) else { return .unresolved }
        let track = tracks[position]
        func matchesTrack(_ other: SiloSubtitleTrack) -> Bool {
            other.external == track.external && other.forced == track.forced
                && other.hearingImpaired == track.hearingImpaired
                && other.language?.lowercased() == track.language?.lowercased()
        }
        func matchesEntry(_ entry: SiloSubtitleInventoryItem) -> Bool {
            entry.source != "downloaded" && (entry.source == "external") == track.external
                && entry.forced == track.forced && entry.hearingImpaired == track.hearingImpaired
                && entry.language?.lowercased() == track.language?.lowercased()
        }
        let rank = tracks[..<position].filter(matchesTrack).count
        let candidates = inventory.filter(matchesEntry)
        guard candidates.indices.contains(rank) else { return .unresolved }
        let entry = candidates[rank]
        return .track(SiloTrackIdentity(id: entry.trackId, index: entry.combinedIndex))
    }

    // MARK: - Session reporting

    func reportPlaybackStart(ratingKey: String, offset: Int) async {
        await reportPlaybackProgress(ratingKey: ratingKey, offset: offset, duration: 0, paused: false)
    }

    func reportPlaybackProgress(ratingKey: String, offset: Int, duration: Int, paused: Bool) async {
        guard var active = activePlayback[ratingKey], !active.ended else { return }
        let sequence = active.nextSequence
        let position = Double(max(0, offset)) / 1000
        active.nextSequence += 1
        active.lastSourcePosition = position
        activePlayback[ratingKey] = active
        let payload = SiloProgressBody(
            installationId: active.installationID,
            sequence: sequence,
            position: position,
            isPaused: paused
        )
        do {
            try await perform {
                try request("/playback/\(Self.segment(active.sessionID))/progress", method: "POST", body: try body(payload))
            }
        } catch SiloError.problem(let problem) where problem.code == "playback_session_ended" {
            markEnded(key: ratingKey, sessionID: active.sessionID, byServer: true)
        } catch SiloError.problem(let problem) where problem.status == 404 {
            markEnded(key: ratingKey, sessionID: active.sessionID, byServer: false)
        } catch {}
    }

    func reportPlaybackStop(ratingKey: String, offset: Int, duration: Int) async {
        // Claimed before any suspension so a replay of the same item starts clean.
        guard let active = activePlayback.removeValue(forKey: ratingKey) else { return }
        watchDetails[ratingKey] = nil
        guard !active.ended else { return }
        await stop(active, position: Double(max(0, offset)) / 1000)
    }

    // Retries reuse the session's stop_id, so every later reply is the stored receipt.
    private func stop(_ active: SiloActivePlayback, position: Double) async {
        let payload = SiloStopBody(
            installationId: active.installationID,
            stopId: active.stopID,
            sequence: active.nextSequence,
            position: position,
            isPaused: true
        )
        for attempt in 0..<3 {
            do {
                try await perform {
                    try request("/playback/\(Self.segment(active.sessionID))", method: "DELETE", body: try body(payload))
                }
                return
            } catch where Self.isTransient(error) {
                try? await Task.sleep(for: .seconds(1 << attempt))
            } catch {
                return
            }
        }
    }

    private func markEnded(key: String, sessionID: String, byServer: Bool) {
        guard activePlayback[key]?.sessionID == sessionID else { return }
        activePlayback[key]?.ended = true
        if byServer { serverEndedItems.insert(key) }
    }

    static func isTransient(_ error: Error) -> Bool {
        switch error {
        case let urlError as URLError:
            return urlError.code != .cancelled
        case SiloError.serviceUnavailable:
            return true
        case SiloError.problem(let problem):
            return problem.status >= 500
        case SiloError.httpError(let status):
            return status >= 500
        default:
            return false
        }
    }

    // MARK: - Downloads

    func downloadURL(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) -> (url: URL, ext: String)? {
        nil
    }

    /// Original bytes from `/direct-download`, authenticated by header; no credential rides the URL.
    func prepareDownloadSource(item: PlexPlayable, quality: PlexVideoQuality, mediaIndex: Int) async -> DownloadSource? {
        guard supportsDownload else { return nil }
        do {
            try await ensureFreshAccessToken()
            guard let version = try await playableVersion(key: item.ratingKey, mediaIndex: mediaIndex) else { return nil }
            let identity = try await offlineProgressIdentity()
            var urlRequest = try request("/direct-download", query: [URLQueryItem(name: "file_id", value: version.fileId)])
            urlRequest.setValue("*/*", forHTTPHeaderField: "Accept")
            guard let url = urlRequest.url else { return nil }
            let ext = version.container.split(separator: ",").first.map(String.init) ?? ""
            return DownloadSource(url: url, ext: ext.isEmpty ? "mkv" : ext, headers: urlRequest.allHTTPHeaderFields ?? [:], offlineProgressIdentity: identity)
        } catch {
            return nil
        }
    }
}
