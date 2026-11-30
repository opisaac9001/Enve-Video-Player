import Foundation
import UIKit
import Combine
import Network

private final class DownloadStorageReservations: @unchecked Sendable {
    private let lock = NSLock()
    private nonisolated(unsafe) var bytesByDownloadID: [String: Int64] = [:]

    nonisolated func reserve(downloadID: String, expectedBytes: Int64, availableBytes: Int64, minimumFreeBytes: Int64) -> Bool {
        lock.lock()
        defer { lock.unlock() }
        let alreadyReserved = bytesByDownloadID.values.reduce(0, +) - (bytesByDownloadID[downloadID] ?? 0)
        guard availableBytes - alreadyReserved >= expectedBytes + minimumFreeBytes else { return false }
        bytesByDownloadID[downloadID] = expectedBytes
        return true
    }

    nonisolated func release(downloadID: String) {
        lock.lock()
        bytesByDownloadID.removeValue(forKey: downloadID)
        lock.unlock()
    }
}

@MainActor
final class PlexDownloadService: NSObject, ObservableObject {
    static let shared = PlexDownloadService()
    static let backgroundSessionIdentifier = "com.enveplex.downloads.background"

    @Published var downloads: [PlexDownload] = []

    private(set) var session: URLSession!
    private(set) var sidecarSession: URLSession!
    private var activeTasks: [String: URLSessionDownloadTask] = [:]
    private var preparationTasks: [String: Task<Void, Never>] = [:]
    private var restoration: Task<Void, Never>?
    private var isRestoring = true
    private var backgroundCompletion: (() -> Void)?
    private nonisolated let storageReservations = DownloadStorageReservations()
    private nonisolated static let minimumFreeStorage: Int64 = 1_000_000_000
    private let store: PlexDownloadStore
    private let providerResolver: (@MainActor (String) -> MediaProvider?)?
    private let pathMonitor = NWPathMonitor()
    private var networkIsAvailable = false
    private var networkIsCellular = false
    private var handoffs = Set<String>()

    init(store: PlexDownloadStore = .shared,
         sessionIdentifier: String = PlexDownloadService.backgroundSessionIdentifier,
         providerResolver: (@MainActor (String) -> MediaProvider?)? = nil) {
        self.store = store
        self.providerResolver = providerResolver
        super.init()
        downloads = store.loadAll()
        #if os(iOS)
        let config = URLSessionConfiguration.background(withIdentifier: sessionIdentifier)
        config.sessionSendsLaunchEvents = true
        config.isDiscretionary = false
        #else
        let config = URLSessionConfiguration.default
        #endif
        Self.configure(config)
        session = URLSession(configuration: config, delegate: self, delegateQueue: .main)
        sidecarSession = URLSession.makeMediaSession(timeoutRequest: 20, timeoutResource: 60)
        pathMonitor.pathUpdateHandler = { [weak self] path in
            Task { @MainActor in
                guard let self else { return }
                self.updateConnectivity(isAvailable: path.status == .satisfied, isCellular: path.usesInterfaceType(.cellular))
            }
        }
        pathMonitor.start(queue: DispatchQueue(label: "com.enveplex.download-connectivity"))
        NotificationCenter.default.addObserver(self, selector: #selector(protectedDataDidBecomeAvailable),
                                               name: UIApplication.protectedDataDidBecomeAvailableNotification, object: nil)
        restoration = Task { [weak self] in await self?.restoreDownloads() }
    }

    deinit { pathMonitor.cancel() }

    @objc private func protectedDataDidBecomeAvailable() {
        guard store.indexIsUnreadable else { return }
        let unsaved = downloads
        let loaded = store.loadAll()
        guard !store.indexIsUnreadable else { return }
        downloads = loaded + unsaved.filter { new in !loaded.contains { $0.id == new.id } }
        restoration = Task { [weak self] in await self?.restoreDownloads() }
    }

    private static func configure(_ config: URLSessionConfiguration) {
        config.timeoutIntervalForRequest = 300
        config.timeoutIntervalForResource = 7 * 24 * 60 * 60
        config.waitsForConnectivity = true
        config.allowsCellularAccess = true
        config.allowsExpensiveNetworkAccess = true
        config.allowsConstrainedNetworkAccess = false
    }

    func handleBackgroundEvents(completion: @escaping () -> Void) {
        backgroundCompletion = completion
    }

    func updateConnectivity(isAvailable: Bool, isCellular: Bool) {
        let enteredCellular = isCellular && (!networkIsCellular || !networkIsAvailable)
        networkIsAvailable = isAvailable
        networkIsCellular = isCellular
        if isAvailable {
            if enteredCellular { recoverLocalTransfers() }
            resumePendingDownloads()
            Task { await OfflineProgressSync.flush() }
        }
    }

    func resumePendingDownloads() {
        guard !isRestoring else { return }
        for download in downloads where download.status == .pending && activeTasks[download.id] == nil && !handoffs.contains(download.id) {
            if preparationTasks[download.id] == nil || preparationTasks[download.id]?.isCancelled == true {
                schedule(downloadID: download.id)
            }
        }
    }

    private func restoreDownloads() async {
        let tasks = await session.allTasks
        // Without the real queue, every system task looks orphaned; leave them and
        // the index untouched until it can be read.
        guard !store.indexIsUnreadable else { return }
        for task in tasks {
            guard task.state == .running || task.state == .suspended else { continue }
            guard let task = task as? URLSessionDownloadTask,
                  let parsed = parseTaskDescription(task.taskDescription),
                  let index = downloads.firstIndex(where: { $0.id == parsed.downloadID && $0.transferID == parsed.transferID
                      && $0.status != .completed && $0.status != .failed }) else {
                task.cancel()
                continue
            }
            if let adopted = activeTasks[parsed.downloadID] {
                if adopted !== task { task.cancel() }
                continue
            }
            activeTasks[parsed.downloadID] = task
            downloads[index].status = .downloading
            if task.state == .suspended { task.resume() }
        }
        isRestoring = false
        store.save(downloads)
        recoverLocalTransfers()
        for download in downloads where (download.status == .pending || download.status == .downloading)
            && activeTasks[download.id] == nil && preparationTasks[download.id] == nil && !handoffs.contains(download.id) {
            schedule(downloadID: download.id)
        }
    }

    private func recoverLocalTransfers() {
        guard networkIsAvailable, networkIsCellular else { return }
        for (id, task) in activeTasks {
            guard task.state == .running || task.state == .suspended,
                  let host = task.originalRequest?.url?.host, NetworkHostUtils.isLocalNetworkHost(host),
                  let index = downloads.firstIndex(where: { $0.id == id }) else { continue }
            let handoffID = UUID()
            downloads[index].transferID = handoffID
            handoffs.insert(id)
            activeTasks[id] = nil
            releaseStorageReservation(for: id)
            update(downloadID: id, status: .pending, message: "Reconnecting…")
            task.cancel(byProducingResumeData: { [weak self] data in
                Task { @MainActor in
                    guard let self, self.downloads.contains(where: { $0.id == id && $0.transferID == handoffID }) else { return }
                    self.saveResumeData(data, downloadID: id, task: task)
                    self.handoffs.remove(id)
                    self.schedule(downloadID: id)
                }
            })
        }
    }

    var downloadsDirectory: URL {
        var dir = store.downloadsDirectory
        try? FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        var values = URLResourceValues()
        values.isExcludedFromBackup = true
        try? dir.setResourceValues(values)
        return dir
    }

    private func releaseStorageReservation(for downloadID: String) {
        storageReservations.release(downloadID: downloadID)
    }

    func enqueue(item: PlexPlayable, provider: MediaProvider, quality: PlexVideoQuality? = nil) {
        let quality = quality
            ?? PlexVideoQuality(rawValue: UserDefaults.standard.string(forKey: "enveplex.downloadQuality") ?? "")
            ?? .high
        let sourceKey = provider.connectionId.uuidString
        let id = downloadID(ratingKey: item.ratingKey, sourceKey: sourceKey)
        if let existing = downloads.first(where: { $0.id == id }) {
            if existing.status == .failed { retry(downloadID: id, quality: quality) }
            return
        }
        var download = PlexDownload(
            sourceKey: sourceKey, ratingKey: id, mediaRatingKey: item.ratingKey,
            displayTitle: item.displayTitle, thumbPath: item.thumbPath,
            status: .pending, progress: 0, localFileName: nil, addedAt: Date(),
            durationMillis: item.durationMillis, isMovie: item.isMovie,
            resumeMillis: item.resumeMillis, librarySectionID: item.librarySectionID,
            libraryItemRatingKey: item.libraryItemRatingKey
        )
        download.quality = quality
        download.partKey = item.partKey.flatMap { URL(string: $0)?.scheme == nil ? $0 : nil }
        downloads.append(download)
        store.save(downloads)
        schedule(downloadID: id, provider: provider, item: item)
    }

    private func schedule(downloadID: String, provider: MediaProvider? = nil, item: PlexPlayable? = nil, delay: TimeInterval = 0) {
        preparationTasks[downloadID]?.cancel()
        preparationTasks[downloadID] = Task { [weak self] in
            guard let self else { return }
            let assertion = UIApplication.shared.beginBackgroundTask(withName: "Prepare video download") {
                self.preparationTasks[downloadID]?.cancel()
            }
            defer { if assertion != .invalid { UIApplication.shared.endBackgroundTask(assertion) } }
            await self.restoration?.value
            guard !Task.isCancelled,
                  let download = self.downloads.first(where: { $0.id == downloadID }),
                  download.status == .pending || download.status == .downloading,
                  self.activeTasks[downloadID] == nil else { return }
            guard self.networkIsAvailable else {
                self.update(downloadID: downloadID, status: .pending, message: "Waiting for connection…")
                self.preparationTasks[downloadID] = nil
                return
            }
            guard let provider = provider ?? self.provider(forSourceKey: download.sourceKey) else {
                self.update(downloadID: downloadID, status: .failed, message: "Reconnect this source to download")
                self.preparationTasks[downloadID] = nil
                return
            }
            let item = item ?? self.playable(from: download)
            let source = await provider.prepareDownloadSource(item: item, quality: download.quality ?? .high, mediaIndex: 0)
            guard !Task.isCancelled, self.downloads.contains(where: { $0.id == downloadID }) else { return }
            guard let source else {
                self.preparationTasks[downloadID] = nil
                self.retryOrFail(downloadID: downloadID, message: "Can't reach the download source")
                return
            }
            await self.downloadSidecars(downloadID: downloadID, item: item, provider: provider, mediaIndex: 0)
            guard !Task.isCancelled, self.downloads.contains(where: { $0.id == downloadID }) else { return }
            self.preparationTasks[downloadID] = nil
            self.startDownload(download: download, source: source, delay: delay)
        }
    }

    private func startDownload(download: PlexDownload, source: DownloadSource, delay: TimeInterval) {
        var request = URLRequest(url: source.url)
        request.timeoutInterval = 300
        request.allowsCellularAccess = true
        for (name, value) in source.headers { request.setValue(value, forHTTPHeaderField: name) }
        let selectedSession = session!
        let task: URLSessionDownloadTask
        if let data = store.resumeData(downloadID: download.id, request: request) {
            task = selectedSession.downloadTask(withResumeData: data)
        } else {
            task = selectedSession.downloadTask(with: request)
            if let index = downloads.firstIndex(where: { $0.id == download.id }) { downloads[index].progress = 0 }
        }
        let transferID = UUID()
        guard let index = downloads.firstIndex(where: { $0.id == download.id }) else {
            task.cancel()
            return
        }
        downloads[index].transferID = transferID
        downloads[index].offlineProgressIdentity = source.offlineProgressIdentity
        task.taskDescription = "\(download.id)\n\(source.ext)\n\(transferID.uuidString)"
        if delay > 0 { task.earliestBeginDate = Date().addingTimeInterval(delay) }
        activeTasks[download.id] = task
        update(downloadID: download.id, status: delay > 0 ? .pending : .downloading,
               message: delay > 0 ? "Waiting to retry…" : nil)
        task.resume()
    }

    func download(forRatingKey ratingKey: String, provider: MediaProvider) -> PlexDownload? {
        downloads.first { $0.id == downloadID(ratingKey: ratingKey, sourceKey: provider.connectionId.uuidString) }
    }

    func updateLibraryContext(
        downloadID: String,
        librarySectionID: String?,
        libraryItemRatingKey: String
    ) {
        guard let index = downloads.firstIndex(where: { $0.id == downloadID }) else { return }
        guard downloads[index].librarySectionID != librarySectionID
            || downloads[index].libraryItemRatingKey != libraryItemRatingKey
        else { return }
        downloads[index].librarySectionID = librarySectionID
        downloads[index].libraryItemRatingKey = libraryItemRatingKey
        store.save(downloads)
    }

    func cancel(downloadID: String) {
        preparationTasks.removeValue(forKey: downloadID)?.cancel()
        handoffs.remove(downloadID)
        store.removeResumeData(downloadID: downloadID)
        activeTasks[downloadID]?.cancel()
        activeTasks.removeValue(forKey: downloadID)
        releaseStorageReservation(for: downloadID)
        if let dl = downloads.first(where: { $0.id == downloadID }) {
            if let localURL = dl.localURL { try? FileManager.default.removeItem(at: localURL) }
            for url in dl.subtitleSidecarURLs { try? FileManager.default.removeItem(at: url) }
        }
        downloads.removeAll { $0.id == downloadID }
        store.save(downloads)
    }

    func delete(downloadID: String) {
        cancel(downloadID: downloadID)
    }

    func purgeDownloads(forSourceKey key: String) {
        for id in downloads.filter({ $0.sourceKey == key }).map(\.id) {
            cancel(downloadID: id)
        }
    }

    func retry(downloadID: String, quality: PlexVideoQuality? = nil) {
        guard let index = downloads.firstIndex(where: { $0.id == downloadID && $0.status == .failed }) else { return }
        if let quality, downloads[index].quality != quality {
            downloads[index].quality = quality
            store.removeResumeData(downloadID: downloadID)
        }
        downloads[index].automaticRetryCount = 0
        update(downloadID: downloadID, status: .pending)
        schedule(downloadID: downloadID)
    }

    private func retryOrFail(downloadID: String, message: String) {
        guard let index = downloads.firstIndex(where: { $0.id == downloadID }) else { return }
        guard networkIsAvailable else {
            update(downloadID: downloadID, status: .pending, message: "Waiting for connection…")
            return
        }
        let count = downloads[index].automaticRetryCount
        guard count < 3 else {
            update(downloadID: downloadID, status: .failed, message: message)
            return
        }
        downloads[index].automaticRetryCount += 1
        update(downloadID: downloadID, status: .pending, message: "Waiting to retry…")
        schedule(downloadID: downloadID, delay: [2, 5, 15][count])
    }

    private func saveResumeData(_ data: Data?, downloadID: String, task: URLSessionTask) {
        guard let data, let request = task.originalRequest else { return }
        do { try store.saveResumeData(data, downloadID: downloadID, request: request) }
        catch { store.removeResumeData(downloadID: downloadID) }
    }

    private func downloadSidecars(downloadID: String, item: PlexPlayable, provider: MediaProvider, mediaIndex: Int) async {
        let sidecars = await provider.subtitleSidecars(for: item, mediaIndex: mediaIndex)
        guard !sidecars.isEmpty else { return }
        let dir = downloadsDirectory
        let batchID = UUID().uuidString
        var stored: [DownloadedSubtitle] = []
        func discardStored() {
            for s in stored { try? FileManager.default.removeItem(at: dir.appendingPathComponent(s.fileName)) }
        }
        for (i, sc) in sidecars.enumerated() {
            guard !Task.isCancelled, downloads.contains(where: { $0.id == downloadID }) else { discardStored(); return }
            guard let (data, response) = try? await sidecarSession.data(from: sc.url),
                  let http = response as? HTTPURLResponse, (200...299).contains(http.statusCode),
                  !data.isEmpty else { continue }
            let fileName = "\(fileSafeID(downloadID))-\(batchID).sub\(i).\(sc.ext)"
            let dest = dir.appendingPathComponent(fileName)
            try? FileManager.default.removeItem(at: dest)
            guard (try? data.write(to: dest)) != nil else { continue }
            stored.append(DownloadedSubtitle(
                fileName: fileName,
                language: sc.language,
                displayTitle: sc.displayTitle,
                isForced: sc.isForced
            ))
        }
        guard !stored.isEmpty else { return }
        guard !Task.isCancelled, let idx = downloads.firstIndex(where: { $0.id == downloadID }) else { discardStored(); return }
        for url in downloads[idx].subtitleSidecarURLs { try? FileManager.default.removeItem(at: url) }
        downloads[idx].subtitles = stored
        store.save(downloads)
    }

    func localURL(downloadID: String) -> URL? {
        downloads.first(where: { $0.id == downloadID && $0.status == .completed })?.localURL
    }

    private func downloadID(ratingKey: String, sourceKey: String) -> String {
        "\(sourceKey)|\(ratingKey)"
    }

    private func provider(forSourceKey sourceKey: String) -> MediaProvider? {
        if let providerResolver { return providerResolver(sourceKey) }
        let connections = ConnectionStore.shared.mediaSourceConnections
        if let id = UUID(uuidString: sourceKey),
           let connection = connections.first(where: { $0.id == id }) {
            return ProviderRegistry.shared.mediaProvider(for: connection)
        }
        // Legacy downloads predate per-connection IDs — resolve the Plex connection.
        if sourceKey == "legacy", let connection = connections.first(where: { $0.type == .plex }) {
            return ProviderRegistry.shared.mediaProvider(for: connection)
        }
        return nil
    }

    private func playable(from download: PlexDownload) -> PlexPlayable {
        if download.isMovie {
            return .movie(PlexMovie(
                id: download.mediaRatingKey,
                ratingKey: download.mediaRatingKey,
                title: download.displayTitle,
                year: nil,
                summary: nil,
                contentRating: nil,
                studio: nil,
                audienceRating: nil,
                criticRating: nil,
                durationMillis: download.durationMillis > 0 ? download.durationMillis : nil,
                viewOffsetMillis: download.resumeMillis > 0 ? download.resumeMillis : nil,
                viewCount: nil,
                thumbPath: download.thumbPath,
                artPath: nil,
                partKey: download.partKey,
                addedAt: nil,
                genres: [],
                directors: [],
                writers: [],
                cast: [],
                originallyAvailableAt: nil,
                versions: [],
                librarySectionID: nil
            ))
        }

        return .episode(PlexEpisode(
            id: download.mediaRatingKey,
            ratingKey: download.mediaRatingKey,
            title: download.displayTitle,
            summary: nil,
            index: nil,
            parentIndex: nil,
            durationMillis: download.durationMillis > 0 ? download.durationMillis : nil,
            viewOffsetMillis: download.resumeMillis > 0 ? download.resumeMillis : nil,
            viewCount: nil,
            thumbPath: download.thumbPath,
            artPath: nil,
            grandparentTitle: nil,
            grandparentRatingKey: nil,
            grandparentThumbPath: nil,
            parentTitle: nil,
            parentRatingKey: nil,
            librarySectionID: nil,
            partKey: download.partKey,
            addedAt: nil,
            versions: []
        ))
    }

    private func update(downloadID: String, status: PlexDownload.Status, message: String? = nil) {
        guard let index = downloads.firstIndex(where: { $0.id == downloadID }) else { return }
        downloads[index].status = status
        downloads[index].statusMessage = message
        store.save(downloads)
    }

    func updateResumePosition(downloadID: String, millis: Int, completed: Bool = false) {
        guard let idx = downloads.firstIndex(where: { $0.id == downloadID }) else { return }
        let dur = downloads[idx].durationMillis
        let nearEnd = dur > 0 && millis >= dur - 30_000
        let normalized = completed || nearEnd ? 0 : max(0, millis)
        if let identity = downloads[idx].offlineProgressIdentity {
            let event = OfflinePlaybackProgress(identity: identity, ratingKey: downloads[idx].mediaRatingKey,
                positionMillis: completed ? max(dur, millis) : millis, durationMillis: dur)
            do {
                try OfflineProgressStore.shared.enqueue(event)
                if networkIsAvailable { OfflineProgressSync.schedule() }
            } catch {
                downloads[idx].statusMessage = "Couldn't save progress for server sync"
            }
        }
        guard downloads[idx].resumeMillis != normalized else { return }
        downloads[idx].resumeMillis = normalized
        store.save(downloads)
    }

    private nonisolated func fileSafeID(_ id: String) -> String {
        id.map { ch in
            ch.isLetter || ch.isNumber || ch == "-" || ch == "_" || ch == "." ? ch : "_"
        }.map(String.init).joined()
    }

    private nonisolated func availableStorageCapacity() -> Int64 {
        let documents = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let attributes = try? FileManager.default.attributesOfFileSystem(forPath: documents.path)
        return attributes?[.systemFreeSize] as? Int64 ?? 0
    }
}

extension PlexDownloadService: URLSessionDownloadDelegate {
    // Delegate events use the main queue so file commits precede background completion.
    private func accepts(_ task: URLSessionTask, downloadID: String, transferID: UUID) -> Bool {
        guard downloads.contains(where: { $0.id == downloadID && $0.transferID == transferID
            && $0.status != .completed && $0.status != .failed }) else { return false }
        if let active = activeTasks[downloadID] { return active === task }
        guard let task = task as? URLSessionDownloadTask else { return false }
        activeTasks[downloadID] = task
        preparationTasks.removeValue(forKey: downloadID)?.cancel()
        return true
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask,
                               didReceive challenge: URLAuthenticationChallenge,
                               completionHandler: @escaping (URLSession.AuthChallengeDisposition, URLCredential?) -> Void) {
        guard challenge.protectionSpace.authenticationMethod == NSURLAuthenticationMethodServerTrust,
              let trust = challenge.protectionSpace.serverTrust,
              NetworkHostUtils.isLocalNetworkHost(challenge.protectionSpace.host) else {
            completionHandler(.performDefaultHandling, nil)
            return
        }
        completionHandler(.useCredential, URLCredential(trust: trust))
    }

    nonisolated func urlSession(_ session: URLSession, taskIsWaitingForConnectivity task: URLSessionTask) {
        MainActor.assumeIsolated {
            guard let parsed = parseTaskDescription(task.taskDescription), accepts(task, downloadID: parsed.downloadID, transferID: parsed.transferID) else { return }
            update(downloadID: parsed.downloadID, status: .downloading, message: "Waiting for connection…")
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                               didWriteData bytesWritten: Int64, totalBytesWritten: Int64, totalBytesExpectedToWrite: Int64) {
        MainActor.assumeIsolated {
            guard let parsed = parseTaskDescription(downloadTask.taskDescription),
                  accepts(downloadTask, downloadID: parsed.downloadID, transferID: parsed.transferID) else { return }
            let remaining = max(0, totalBytesExpectedToWrite - totalBytesWritten)
            guard storageReservations.reserve(downloadID: parsed.downloadID, expectedBytes: remaining,
                                              availableBytes: availableStorageCapacity(), minimumFreeBytes: Self.minimumFreeStorage) else {
                activeTasks[parsed.downloadID] = nil
                releaseStorageReservation(for: parsed.downloadID)
                store.removeResumeData(downloadID: parsed.downloadID)
                update(downloadID: parsed.downloadID, status: .failed, message: "Not enough free storage")
                downloadTask.cancel()
                return
            }
            guard let index = downloads.firstIndex(where: { $0.id == parsed.downloadID }) else { return }
            downloads[index].progress = totalBytesExpectedToWrite > 0 ? Double(totalBytesWritten) / Double(totalBytesExpectedToWrite) : 0
            downloads[index].status = .downloading
            downloads[index].statusMessage = nil
        }
    }

    nonisolated func urlSession(_ session: URLSession, downloadTask: URLSessionDownloadTask,
                               didFinishDownloadingTo location: URL) {
        MainActor.assumeIsolated {
            guard let parsed = parseTaskDescription(downloadTask.taskDescription),
                  accepts(downloadTask, downloadID: parsed.downloadID, transferID: parsed.transferID) else { return }
            activeTasks[parsed.downloadID] = nil
            releaseStorageReservation(for: parsed.downloadID)
            let status = (downloadTask.response as? HTTPURLResponse)?.statusCode ?? 0
            guard (200...299).contains(status) else {
                if status == 408 || status == 429 || (500...599).contains(status) {
                    retryOrFail(downloadID: parsed.downloadID, message: "Server temporarily unavailable")
                } else {
                    store.removeResumeData(downloadID: parsed.downloadID)
                    update(downloadID: parsed.downloadID, status: .failed,
                           message: status == 401 || status == 403 ? "Server denied the download; check access" : "Server couldn't provide this download")
                }
                return
            }
            let size = (try? location.resourceValues(forKeys: [.fileSizeKey]).fileSize).map(Int64.init) ?? 0
            let expected = downloadTask.response?.expectedContentLength ?? -1
            guard size > 1024, expected <= 0 || size >= expected else {
                retryOrFail(downloadID: parsed.downloadID, message: "Server sent an incomplete file")
                return
            }
            let ext = suggestedExtension(from: downloadTask.response) ?? parsed.ext
            let name = "\(fileSafeID(parsed.downloadID))-\(UUID().uuidString).\(ext)"
            let destination = downloadsDirectory.appendingPathComponent(name)
            do {
                try FileManager.default.moveItem(at: location, to: destination)
                guard let index = downloads.firstIndex(where: { $0.id == parsed.downloadID }) else { return }
                downloads[index].localFileName = name
                downloads[index].progress = 1
                downloads[index].automaticRetryCount = 0
                store.removeResumeData(downloadID: parsed.downloadID)
                update(downloadID: parsed.downloadID, status: .completed)
            } catch {
                update(downloadID: parsed.downloadID, status: .failed, message: "Couldn't save the downloaded file")
            }
        }
    }

    nonisolated func urlSession(_ session: URLSession, task: URLSessionTask, didCompleteWithError error: Error?) {
        MainActor.assumeIsolated {
            guard let error, let parsed = parseTaskDescription(task.taskDescription),
                  accepts(task, downloadID: parsed.downloadID, transferID: parsed.transferID) else { return }
            let nsError = error as NSError
            let data = nsError.userInfo[NSURLSessionDownloadTaskResumeData] as? Data
            saveResumeData(data, downloadID: parsed.downloadID, task: task)
            activeTasks[parsed.downloadID] = nil
            releaseStorageReservation(for: parsed.downloadID)
            guard nsError.domain == NSURLErrorDomain else {
                update(downloadID: parsed.downloadID, status: .failed, message: "Download interrupted; tap to retry")
                return
            }
            switch URLError.Code(rawValue: nsError.code) {
            case .timedOut, .networkConnectionLost, .notConnectedToInternet,
                 .cannotConnectToHost, .cannotFindHost, .dnsLookupFailed, .cancelled,
                 .backgroundSessionWasDisconnected:
                retryOrFail(downloadID: parsed.downloadID, message: "Connection interrupted; tap to resume")
            case .unknown, .cannotDecodeRawData, .cannotDecodeContentData:
                store.removeResumeData(downloadID: parsed.downloadID)
                retryOrFail(downloadID: parsed.downloadID, message: "Couldn't resume; tap to retry")
            case .dataNotAllowed, .internationalRoamingOff:
                update(downloadID: parsed.downloadID, status: .failed, message: "Cellular data isn't allowed for this connection")
            default:
                update(downloadID: parsed.downloadID, status: .failed, message: "Download interrupted; tap to retry")
            }
        }
    }

    nonisolated func urlSessionDidFinishEvents(forBackgroundURLSession session: URLSession) {
        MainActor.assumeIsolated {
            let completion = backgroundCompletion
            backgroundCompletion = nil
            completion?()
        }
    }

    private nonisolated func parseTaskDescription(_ description: String?) -> (downloadID: String, ext: String, transferID: UUID)? {
        guard let parts = description?.split(separator: "\n", omittingEmptySubsequences: false), parts.count == 3,
              !parts[0].isEmpty, let transferID = UUID(uuidString: String(parts[2])) else { return nil }
        return (String(parts[0]), parts[1].isEmpty ? "mp4" : String(parts[1]), transferID)
    }

    private nonisolated func suggestedExtension(from response: URLResponse?) -> String? {
        guard let name = response?.suggestedFilename else { return nil }
        let ext = (name as NSString).pathExtension.lowercased()
        return ext.isEmpty ? nil : ext
    }
}

struct PlexDownload: Identifiable, Codable {
    let sourceKey: String
    let ratingKey: String
    let mediaRatingKey: String
    let displayTitle: String
    let thumbPath: String?
    var status: Status
    var progress: Double
    // Sandbox container paths change between installs; persist only the filename.
    var localFileName: String?
    let addedAt: Date
    let durationMillis: Int
    let isMovie: Bool
    var resumeMillis: Int
    var subtitles: [DownloadedSubtitle]
    var librarySectionID: String?
    var libraryItemRatingKey: String?
    var quality: PlexVideoQuality?
    var partKey: String?
    var statusMessage: String?
    var automaticRetryCount = 0
    var transferID: UUID?
    var offlineProgressIdentity: OfflineProgressIdentity?

    var id: String { ratingKey }

    enum Status: String, Codable {
        case pending, downloading, completed, failed
    }

    var localURL: URL? {
        guard let name = localFileName, !name.isEmpty else { return nil }
        let base = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
        let url = base.appendingPathComponent("Downloads", isDirectory: true).appendingPathComponent(name)
        return FileManager.default.fileExists(atPath: url.path) ? url : nil
    }

    var subtitleSidecarURLs: [URL] {
        let dir = FileManager.default.urls(for: .documentDirectory, in: .userDomainMask).first!
            .appendingPathComponent("Downloads", isDirectory: true)
        return subtitles.compactMap { sub in
            let url = dir.appendingPathComponent(sub.fileName)
            return FileManager.default.fileExists(atPath: url.path) ? url : nil
        }
    }

    enum CodingKeys: String, CodingKey {
        case sourceKey, ratingKey, mediaRatingKey, displayTitle, thumbPath, status, progress, localFileName, localURL, addedAt, durationMillis, isMovie, resumeMillis, subtitles, librarySectionID, libraryItemRatingKey, quality, partKey, statusMessage, automaticRetryCount, transferID, offlineProgressIdentity
    }

    init(
        sourceKey: String = "legacy",
        ratingKey: String,
        mediaRatingKey: String? = nil,
        displayTitle: String,
        thumbPath: String?,
        status: Status,
        progress: Double,
        localFileName: String?,
        addedAt: Date,
        durationMillis: Int,
        isMovie: Bool,
        resumeMillis: Int = 0,
        subtitles: [DownloadedSubtitle] = [],
        librarySectionID: String? = nil,
        libraryItemRatingKey: String? = nil
    ) {
        self.sourceKey = sourceKey
        self.ratingKey = ratingKey
        self.mediaRatingKey = mediaRatingKey ?? ratingKey
        self.displayTitle = displayTitle
        self.thumbPath = thumbPath
        self.status = status
        self.progress = progress
        self.localFileName = localFileName
        self.addedAt = addedAt
        self.durationMillis = durationMillis
        self.isMovie = isMovie
        self.resumeMillis = resumeMillis
        self.subtitles = subtitles
        self.librarySectionID = librarySectionID
        self.libraryItemRatingKey = libraryItemRatingKey
    }

    init(from decoder: Decoder) throws {
        let c = try decoder.container(keyedBy: CodingKeys.self)
        self.sourceKey = try c.decodeIfPresent(String.self, forKey: .sourceKey) ?? "legacy"
        self.ratingKey = try c.decode(String.self, forKey: .ratingKey)
        self.mediaRatingKey = try c.decodeIfPresent(String.self, forKey: .mediaRatingKey) ?? self.ratingKey
        self.displayTitle = try c.decode(String.self, forKey: .displayTitle)
        self.thumbPath = try c.decodeIfPresent(String.self, forKey: .thumbPath)
        self.status = try c.decode(Status.self, forKey: .status)
        self.progress = try c.decode(Double.self, forKey: .progress)
        self.addedAt = try c.decode(Date.self, forKey: .addedAt)
        self.durationMillis = try c.decode(Int.self, forKey: .durationMillis)
        self.isMovie = try c.decode(Bool.self, forKey: .isMovie)
        self.resumeMillis = try c.decodeIfPresent(Int.self, forKey: .resumeMillis) ?? 0
        self.subtitles = try c.decodeIfPresent([DownloadedSubtitle].self, forKey: .subtitles) ?? []
        self.librarySectionID = try c.decodeIfPresent(String.self, forKey: .librarySectionID)
        self.libraryItemRatingKey = try c.decodeIfPresent(String.self, forKey: .libraryItemRatingKey)
        self.quality = try c.decodeIfPresent(PlexVideoQuality.self, forKey: .quality)
        self.partKey = try c.decodeIfPresent(String.self, forKey: .partKey)
        self.statusMessage = try c.decodeIfPresent(String.self, forKey: .statusMessage)
        self.automaticRetryCount = try c.decodeIfPresent(Int.self, forKey: .automaticRetryCount) ?? 0
        self.transferID = try c.decodeIfPresent(UUID.self, forKey: .transferID)
        self.offlineProgressIdentity = try c.decodeIfPresent(OfflineProgressIdentity.self, forKey: .offlineProgressIdentity)
        // Migration: prior versions stored an absolute URL. Pull the lastPathComponent.
        if let name = try c.decodeIfPresent(String.self, forKey: .localFileName) {
            self.localFileName = name
        } else if let legacyURL = try c.decodeIfPresent(URL.self, forKey: .localURL) {
            self.localFileName = legacyURL.lastPathComponent
        } else {
            self.localFileName = nil
        }
    }

    func encode(to encoder: Encoder) throws {
        var c = encoder.container(keyedBy: CodingKeys.self)
        try c.encode(sourceKey, forKey: .sourceKey)
        try c.encode(ratingKey, forKey: .ratingKey)
        try c.encode(mediaRatingKey, forKey: .mediaRatingKey)
        try c.encode(displayTitle, forKey: .displayTitle)
        try c.encodeIfPresent(thumbPath, forKey: .thumbPath)
        try c.encode(status, forKey: .status)
        try c.encode(progress, forKey: .progress)
        try c.encodeIfPresent(localFileName, forKey: .localFileName)
        try c.encode(addedAt, forKey: .addedAt)
        try c.encode(durationMillis, forKey: .durationMillis)
        try c.encode(isMovie, forKey: .isMovie)
        try c.encode(resumeMillis, forKey: .resumeMillis)
        try c.encode(subtitles, forKey: .subtitles)
        try c.encodeIfPresent(librarySectionID, forKey: .librarySectionID)
        try c.encodeIfPresent(libraryItemRatingKey, forKey: .libraryItemRatingKey)
        try c.encodeIfPresent(quality, forKey: .quality)
        try c.encodeIfPresent(partKey, forKey: .partKey)
        try c.encodeIfPresent(statusMessage, forKey: .statusMessage)
        try c.encode(automaticRetryCount, forKey: .automaticRetryCount)
        try c.encodeIfPresent(transferID, forKey: .transferID)
        try c.encodeIfPresent(offlineProgressIdentity, forKey: .offlineProgressIdentity)
    }
}

struct DownloadedSubtitle: Codable, Hashable {
    let fileName: String
    let language: String?
    let displayTitle: String
    let isForced: Bool
}

private extension PlexPlayable {
    var isMovie: Bool {
        if case .movie = self { return true }
        return false
    }
}
