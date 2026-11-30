#!/bin/bash
set -euo pipefail

# Requires XcodeGen and ffmpeg; runs production players in an isolated fixture app.

task_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
test_project="${ENVE_PLAYER_TEST_PROJECT:-$(mktemp -d /private/tmp/enve-video-player-tests.XXXXXX)}"
test_sim="${1:?Pass an iPad or iPhone Simulator UDID}"
shift
export ENVE_TEST_ROOT="$task_root" ENVE_TEST_PROJECT="$test_project"
mkdir -p "$test_project"
ffmpeg -hide_banner -loglevel error -y -f lavfi -i 'testsrc2=size=320x180:rate=15' -t 120 -c:v libx264 -preset ultrafast -pix_fmt yuv420p "$test_project/playback.mp4"
python3 - <<'PY'
import json
import os
import subprocess
from pathlib import Path
root = Path(os.environ['ENVE_TEST_ROOT'])
project = Path(os.environ['ENVE_TEST_PROJECT'])
spec = json.loads(subprocess.check_output(['ruby', '-rjson', '-ryaml', '-e', 'puts JSON.generate(YAML.load_file(ARGV[0]))', str(root / 'project.yml')], text=True))
for folder in ('EnvePlex', 'Tests', 'Frameworks'):
    link = project / folder
    if not link.exists():
        link.symlink_to(root / folder)
app = spec['targets']['EnvePlex']
app.pop('configFiles', None)
app['sources'] = [
    {'path': 'EnvePlex', 'excludes': ['App/EnvePlexApp.swift', 'Info.plist']},
    {'path': 'Tests/iOS/PlayerControlsFixture.swift'},
    {'path': 'playback.mp4', 'buildPhase': 'resources'}]
app['dependencies'] = [{'framework': 'Frameworks/MobileVLCKit.xcframework', 'embed': True}]
base = app['settings']['base']
base.pop('CODE_SIGN_ENTITLEMENTS', None)
base['PRODUCT_BUNDLE_IDENTIFIER'] = 'com.enveplex.PlayerControlsFixture'
base['FRAMEWORK_SEARCH_PATHS'] = '$(inherited) $(SRCROOT)/Frameworks'
app['info']['path'] = str(project / 'Info.plist')
app['info']['properties']['CFBundleDisplayName'] = 'Player Controls Fixture'
spec['targets'] = {'EnvePlex': app, 'PlayerControlsUITests': {
    'type': 'bundle.ui-testing', 'platform': 'iOS', 'deploymentTarget': '17.0',
    'sources': [{'path': 'Tests/iOS/PlayerControlsUITests.swift'}],
    'dependencies': [{'target': 'EnvePlex'}],
    'settings': {'base': {'SWIFT_VERSION': '6.0', 'GENERATE_INFOPLIST_FILE': 'YES',
        'PRODUCT_BUNDLE_IDENTIFIER': 'com.enveplex.PlayerControlsUITests', 'TEST_TARGET_NAME': 'EnvePlex'}}}}
spec['schemes'] = {'PlayerControls': {'build': {'targets': {'EnvePlex': 'all', 'PlayerControlsUITests': ['test']}}, 'test': {'targets': ['PlayerControlsUITests']}}}
(project / 'project.json').write_text(json.dumps(spec))
PY
xcodegen generate --spec "$test_project/project.json" --project-root "$test_project" --project "$test_project" --quiet
test_derived="${ENVE_TEST_DERIVED_DATA:-$task_root/.build/player-tests}"
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme PlayerControls -destination "platform=iOS Simulator,id=$test_sim" -derivedDataPath "$test_derived" -resultBundlePath "$test_project/results-$(date +%s).xcresult" -parallel-testing-enabled NO -collect-test-diagnostics never -quiet test "$@"
