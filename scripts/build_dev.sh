#!/bin/bash
# Local development build:
#   - DerivedData under /tmp (the test runner cannot read DerivedData inside
#     Documents without a TCC prompt)
#   - CODE_SIGNING_ALLOWED=NO, then ad-hoc sign with App Group entitlements
#     (there is no Apple Developer Team on this machine yet).
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
DERIVED="${RIGHTMAN_DERIVED:-/tmp/RMDerived}"

cd "$ROOT"
xcodebuild -project RightMan.xcodeproj -scheme RightMan -configuration Debug \
  -derivedDataPath "$DERIVED" build CODE_SIGNING_ALLOWED=NO "$@"
"$ROOT/scripts/sign_dev.sh" "$DERIVED/Build/Products/Debug/RightMan.app"
