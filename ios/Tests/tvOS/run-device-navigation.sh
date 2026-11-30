#!/bin/bash
set -euo pipefail

task_root="$(cd "$(dirname "$0")/../.." && pwd -P)"
: "${ENVE_TV_DEVICE_ID:?Set ENVE_TV_DEVICE_ID to the paired Apple TV UDID}"
test_project="$(mktemp -d /private/tmp/enve-tv-device-tests.XXXXXX)"
cleanup() {
    xcrun devicectl device uninstall app --device "$ENVE_TV_DEVICE_ID" com.enveplex.DeviceNavigationTests.xctrunner >/dev/null 2>&1 || true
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
    info:
      properties:
        ITSAppUsesNonExemptEncryption: false
    settings:
      base:
        PRODUCT_BUNDLE_IDENTIFIER: com.enveplex.EnvePlex
  EnveDeviceNavigationTests:
    type: bundle.ui-testing
    configFiles:
      Debug: "{root}/Configs/Base.xcconfig"
      Release: "{root}/Configs/Base.xcconfig"
    platform: tvOS
    deploymentTarget: "17.0"
    sources:
      - path: "{root}/Tests/tvOS/DeviceNavigationTests.swift"
    dependencies:
      - target: EnvePlex-tvOS
    settings:
      base:
        SWIFT_VERSION: "6.0"
        GENERATE_INFOPLIST_FILE: YES
        PRODUCT_BUNDLE_IDENTIFIER: com.enveplex.DeviceNavigationTests
        CODE_SIGN_STYLE: Automatic
        TEST_TARGET_NAME: EnvePlex-tvOS
schemes:
  DeviceNavigation:
    build:
      targets:
        EnvePlex-tvOS: all
        EnveDeviceNavigationTests: [test]
    test:
      targets: [EnveDeviceNavigationTests]
''')
for name in ('Frameworks', 'Configs'):
    (project / name).symlink_to(root / name)
PY
xcodegen generate --spec "$test_project/project.yml" --project-root "$task_root" --project "$test_project" --quiet
xcodebuild -project "$test_project/EnvePlex.xcodeproj" -scheme DeviceNavigation -destination "platform=tvOS,id=$ENVE_TV_DEVICE_ID" -derivedDataPath /private/tmp/enve-video-build-cache/DerivedData-video-tv-device-ui -allowProvisioningUpdates -jobs 4 -parallel-testing-enabled NO -collect-test-diagnostics never test > /private/tmp/enve-tv-device-navigation.log 2>&1
