#!/bin/bash
# Ad-hoc sign the Debug build with the App Group entitlement.
#
# The local machine has no Apple Developer team / provisioning profile, so
# Xcode's normal "requires a provisioning profile" check blocks App Group
# entitlements. We build with CODE_SIGNING_ALLOWED=NO and then apply the
# entitlements here. This is a local-development-only workaround.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-$ROOT/build/DerivedData/Build/Products/Debug/RightMan.app}"
APPEX="$APP/Contents/PlugIns/RightManFinder.appex"

codesign --force --sign - --timestamp=none --generate-entitlement-der \
  --entitlements "$ROOT/RightManFinder/RightManFinder.entitlements" "$APPEX"
codesign --force --sign - --timestamp=none --generate-entitlement-der \
  --entitlements "$ROOT/RightMan/RightMan.entitlements" "$APP"
codesign --verify --deep --strict "$APP"
echo "signed $APP"
