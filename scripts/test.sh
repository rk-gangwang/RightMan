#!/bin/bash
# Run the Xcode unit tests. The app's real App Group entitlement needs a
# provisioning profile, so the test action uses a no-App-Group entitlements
# file (tests only cover RightManKit logic and do not need the shared container).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${RIGHTMAN_DERIVED:-/tmp/RMDerived}"

cd "$ROOT"
xcodebuild -project RightMan.xcodeproj -scheme RightMan -configuration Debug \
  -derivedDataPath "$DERIVED" -destination 'platform=macOS' test \
  CODE_SIGN_ENTITLEMENTS="$ROOT/scripts/NoGroup.entitlements" "$@"

# xcodebuild test overwrote the locally-signed products with the no-group
# test build. Rebuild the dev app so right-click regression checks keep working.
"$ROOT/scripts/build_dev.sh" >/dev/null
echo "test.sh: rebuilt dev app at $DERIVED/Build/Products/Debug/RightMan.app"
