#!/bin/bash
set -euo pipefail

task_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
test_project="$(mktemp -d /private/tmp/enve-video-tests.XXXXXX)"
test_sim="$(xcrun simctl create 'Enve Video Connection Tests' com.apple.CoreSimulator.SimDeviceType.Apple-TV-4K-3rd-generation-1080p com.apple.CoreSimulator.SimRuntime.tvOS-27-0)"
fixture_pid=""
cleanup() {
    if [[ -n "$fixture_pid" ]]; then
        kill "$fixture_pid" 2>/dev/null || true
        wait "$fixture_pid" 2>/dev/null || true
    fi
    xcrun simctl shutdown "$test_sim" >/dev/null 2>&1 || true
    xcrun simctl delete "$test_sim" >/dev/null 2>&1 || true
}
trap cleanup EXIT

export ENVE_TEST_ROOT="$task_root" ENVE_TEST_PROJECT="$test_project"
python3 - <<'PY'
import os
from pathlib import Path
root, project = Path(os.environ['ENVE_TEST_ROOT']), Path(os.environ['ENVE_TEST_PROJECT'])
(project / 'project.yml').write_text(f'''
include:
  - path: "{root}/project.yml"
    relativePaths: true
targets:
  EnvePlex-tvOS:
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.enveplex.EnvePlexTV
    info:
      properties:
        ITSAppUsesNonExemptEncryption: false
  EnveConnectionTests:
    type: bundle.unit-test
    platform: tvOS
    deploymentTarget: "17.0"
    sources:
      - path: "{root}/Tests/tvOS/JellyfinAuthenticationTests.swift"
      - path: "{root}/Tests/tvOS/ArtworkLoadingTests.swift"
      - path: "{root}/Tests/tvOS/PlaybackEngineTests.swift"
    dependencies:
      - target: EnvePlex-tvOS
    settings:
      base:
        SWIFT_VERSION: "6.0"
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.enveplex.ConnectionTests
        TEST_HOST: "$(BUILT_PRODUCTS_DIR)/EnvePlexTV.app/EnvePlexTV"
        BUNDLE_LOADER: "$(TEST_HOST)"
  EnveConnectionUITests:
    type: bundle.ui-testing
    platform: tvOS
    deploymentTarget: "17.0"
    sources:
      - path: "{root}/Tests/tvOS/SettingsNavigationTests.swift"
      - path: "{root}/Tests/tvOS/BrowsingTests.swift"
      - path: "{root}/Tests/tvOS/PlaybackNavigationTests.swift"
    dependencies:
      - target: EnvePlex-tvOS
    settings:
      base:
        SWIFT_VERSION: "6.0"
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.enveplex.ConnectionUITests
        TEST_TARGET_NAME: EnvePlex-tvOS
schemes:
  ConnectionRegression:
    build:
      targets:
        EnvePlex-tvOS: all
        EnveConnectionTests: [test]
    test:
      targets: [EnveConnectionTests]
  ConnectionNavigation:
    build:
      targets:
        EnvePlex-tvOS: all
        EnveConnectionUITests: [test]
    test:
      targets: [EnveConnectionUITests]
''')
for name in ('Frameworks', 'Configs'):
    (project / name).symlink_to(root / name)
PY

export ENVE_PLAYBACK_FIXTURES="$test_project/PlaybackFixtures"
mkdir -p "$ENVE_PLAYBACK_FIXTURES"
ffmpeg -hide_banner -loglevel error -f lavfi -i 'testsrc2=size=320x180:rate=10' -f lavfi -i 'sine=frequency=440:sample_rate=48000' -t 90 -c:v libx264 -preset ultrafast -crf 36 -g 10 -c:a aac -b:a 64k -movflags +faststart "$ENVE_PLAYBACK_FIXTURES/tone.mp4"
ffmpeg -hide_banner -loglevel error -i "$ENVE_PLAYBACK_FIXTURES/tone.mp4" -c copy "$ENVE_PLAYBACK_FIXTURES/tone.mkv"
mkdir -p "$ENVE_PLAYBACK_FIXTURES/hls"
ffmpeg -hide_banner -loglevel error -i "$ENVE_PLAYBACK_FIXTURES/tone.mp4" -c copy -hls_time 1 -hls_list_size 0 -hls_segment_filename "$ENVE_PLAYBACK_FIXTURES/hls/tone%d.ts" "$ENVE_PLAYBACK_FIXTURES/hls/tone.m3u8"
python3 "$task_root/Tests/tvOS/jellyfin_fixture.py" &
fixture_pid=$!
xcrun simctl boot "$test_sim"
xcrun simctl bootstatus "$test_sim" -b
xcodegen generate --spec "$test_project/project.yml" --project-root "$task_root" --project "$test_project" --quiet
test_derived="${ENVE_TEST_DERIVED_DATA:-$task_root/.build/tv-tests}"
if [[ -z "${ENVE_TEST_ONLY:-}" || "${ENVE_TEST_UNITS:-0}" == 1 ]]; then
    xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme ConnectionRegression -destination "platform=tvOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -jobs 4 -parallel-testing-enabled NO -collect-test-diagnostics never -quiet test
fi
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme ConnectionNavigation -destination "platform=tvOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -jobs 4 -parallel-testing-enabled NO -collect-test-diagnostics never -quiet build-for-testing
xcrun simctl install "$test_sim" "$test_derived/Build/Products/Debug-appletvsimulator/EnvePlexTV.app"
export ENVE_TEST_SIM="$test_sim"
python3 - <<'PY'
import json, os, plistlib, subprocess
from pathlib import Path
container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', os.environ['ENVE_TEST_SIM'], 'com.enveplex.EnvePlexTV', 'data'], text=True).strip())
prefs = container / 'Library/Preferences/com.enveplex.EnvePlexTV.plist'
values = plistlib.loads(prefs.read_bytes()) if prefs.exists() else {}
values['enveplex.connections.v1'] = json.dumps([{
    'id': '11111111-1111-1111-1111-111111111111', 'name': 'Jellyfin Fixture',
    'url': 'http://127.0.0.1:18096', 'type': 'jellyfin', 'username': 'fixture',
    'userId': 'fixture-user', 'isConnected': True
}]).encode()
prefs.parent.mkdir(parents=True, exist_ok=True)
prefs.write_bytes(plistlib.dumps(values))
PY
set -- xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme ConnectionNavigation -destination "platform=tvOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -jobs 4 -parallel-testing-enabled NO -collect-test-diagnostics never test-without-building
if [[ -n "${ENVE_TEST_ONLY:-}" ]]; then
    IFS=, read -r -a selectors <<< "$ENVE_TEST_ONLY"
    for selector in "${selectors[@]}"; do
        set -- "$@" "-only-testing:$selector"
    done
fi
"$@"
