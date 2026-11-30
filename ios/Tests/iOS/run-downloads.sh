#!/bin/bash
set -euo pipefail

task_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
test_project="$(mktemp -d /private/tmp/enve-video-download-tests.XXXXXX)"
test_sim="$(xcrun simctl create 'Enve Video Download Air' com.apple.CoreSimulator.SimDeviceType.iPhone-Air com.apple.CoreSimulator.SimRuntime.iOS-27-0)"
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
import json
import os
import subprocess
from pathlib import Path
root, project = Path(os.environ['ENVE_TEST_ROOT']), Path(os.environ['ENVE_TEST_PROJECT'])
spec = json.loads(subprocess.check_output(['ruby', '-rjson', '-ryaml', '-e', 'puts JSON.generate(YAML.load_file(ARGV[0]))', str(root / 'project.yml')], text=True))
for name, target in spec['targets'].items():
    for source in target.get('sources', []):
        source['path'] = str(root / source['path'])
        source.setdefault('excludes', []).append('Info.plist')
    if 'info' in target:
        target['info']['path'] = str(project / (name + '-Info.plist'))
    settings = target.get('settings', {}).get('base', {})
    if 'CODE_SIGN_ENTITLEMENTS' in settings:
        settings['CODE_SIGN_ENTITLEMENTS'] = str(root / settings['CODE_SIGN_ENTITLEMENTS'])
spec['targets']['DownloadRegressionTests'] = {
    'type': 'bundle.unit-test', 'platform': 'iOS', 'deploymentTarget': '17.0',
    'sources': [{'path': str(root / 'Tests/iOS/DownloadServiceTests.swift')}],
    'dependencies': [{'target': 'EnvePlex'}],
    'settings': {'base': {'SWIFT_VERSION': '6.0', 'GENERATE_INFOPLIST_FILE': 'YES',
        'PRODUCT_BUNDLE_IDENTIFIER': 'com.enveplex.DownloadRegressionTests',
        'TEST_HOST': '$(BUILT_PRODUCTS_DIR)/EnvePlex.app/EnvePlex', 'BUNDLE_LOADER': '$(TEST_HOST)'}}}
spec['targets']['DownloadBackgroundUITests'] = {
    'type': 'bundle.ui-testing', 'platform': 'iOS', 'deploymentTarget': '17.0',
    'sources': [{'path': str(root / 'Tests/iOS/DownloadBackgroundUITests.swift')}],
    'dependencies': [{'target': 'EnvePlex'}],
    'settings': {'base': {'SWIFT_VERSION': '6.0', 'GENERATE_INFOPLIST_FILE': 'YES',
        'PRODUCT_BUNDLE_IDENTIFIER': 'com.enveplex.DownloadBackgroundUITests', 'TEST_TARGET_NAME': 'EnvePlex'}}}
spec['schemes'] = {
    'DownloadRegression': {'build': {'targets': {'EnvePlex': 'all', 'DownloadRegressionTests': ['test']}}, 'test': {'targets': ['DownloadRegressionTests']}},
    'DownloadBackground': {'build': {'targets': {'EnvePlex': 'all', 'DownloadBackgroundUITests': ['test']}}, 'test': {'targets': ['DownloadBackgroundUITests']}}}
(project / 'project.json').write_text(json.dumps(spec))
for name in ('Frameworks', 'Configs'):
    (project / name).symlink_to(root / name)
PY
openssl req -x509 -newkey rsa:2048 -nodes -keyout "$test_project/key.pem" -out "$test_project/cert.pem" -days 1 -subj '/CN=localhost' -addext 'subjectAltName=DNS:localhost,IP:127.0.0.1' >/dev/null 2>&1
python3 "$task_root/Tests/iOS/download_fixture.py" --certificate "$test_project/cert.pem" --key "$test_project/key.pem" > "$test_project/fixture.log" 2>&1 &
fixture_pid=$!
xcrun simctl boot "$test_sim"
xcrun simctl bootstatus "$test_sim" -b
xcodegen generate --spec "$test_project/project.json" --project-root "$task_root" --project "$test_project" --quiet
test_derived="${ENVE_TEST_DERIVED_DATA:-$task_root/.build/download-tests}"
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme DownloadRegression -destination "platform=iOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -resultBundlePath "$test_project/unit.xcresult" -parallel-testing-enabled NO -collect-test-diagnostics never -quiet test
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme DownloadBackground -destination "platform=iOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -parallel-testing-enabled NO -collect-test-diagnostics never -quiet build-for-testing
xcrun simctl terminate "$test_sim" com.enveplex.EnvePlex >/dev/null 2>&1 || true
xcrun simctl install "$test_sim" "$test_derived/Build/Products/Debug-iphonesimulator/EnvePlex.app"
export ENVE_DOWNLOAD_TEST_SIM="$test_sim"
python3 - <<'PY'
import json
import os
import plistlib
import subprocess
import time
from pathlib import Path
container = Path(subprocess.check_output(['xcrun', 'simctl', 'get_app_container', os.environ['ENVE_DOWNLOAD_TEST_SIM'], 'com.enveplex.EnvePlex', 'data'], text=True).strip())
provider = '11111111-1111-1111-1111-111111111111'
prefs = container / 'Library/Preferences/com.enveplex.EnvePlex.plist'
values = plistlib.loads(prefs.read_bytes()) if prefs.exists() else {}
values['enveplex.connections.v1'] = json.dumps([{'id': provider, 'name': 'Download Fixture', 'url': 'http://127.0.0.1:57871', 'type': 'jellyfin', 'userId': 'fixture', 'isConnected': True}]).encode()
prefs.parent.mkdir(parents=True, exist_ok=True)
prefs.write_bytes(plistlib.dumps(values))
records = [{'sourceKey': provider, 'ratingKey': provider + '|' + name, 'mediaRatingKey': name, 'displayTitle': 'Fixture ' + name, 'status': 'pending', 'progress': 0, 'addedAt': time.time() - 978307200, 'durationMillis': 60000, 'isMovie': True} for name in ['background', 'relaunch']]
queue = container / 'Documents/Downloads/.resume/queue.json'
queue.parent.mkdir(parents=True, exist_ok=True)
queue.write_text(json.dumps(records))
PY
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme DownloadBackground -destination "platform=iOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -resultBundlePath "$test_project/ui.xcresult" -parallel-testing-enabled NO -collect-test-diagnostics never -quiet test-without-building
