#!/bin/bash
# Package the already-built, ad-hoc-signed Debug app as a DMG for this Mac only.
# This is not a distribution build: it has no Developer ID signature or notarization.
set -euo pipefail

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
APP="${1:-${RIGHTMAN_DERIVED:-/tmp/RMDerived}/Build/Products/Debug/RightMan.app}"
APP="$(cd "$(dirname "$APP")" && pwd)/$(basename "$APP")"

if [[ ! -d "$APP" ]]; then
  echo "No app at $APP; build it first with scripts/build_dev.sh." >&2
  exit 1
fi

CODE_SIGNATURE="$(codesign -dv --verbose=2 "$APP" 2>&1 || true)"
if ! grep -q 'Signature=adhoc' <<<"$CODE_SIGNATURE"; then
  echo "This packager is for a local ad-hoc build only (got: $CODE_SIGNATURE)." >&2
  exit 1
fi

VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
BUILD="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleVersion' "$APP/Contents/Info.plist")"
ARCHS="$(lipo -archs "$APP/Contents/MacOS/RightMan")"
ARCH_SLUG="${ARCHS// /-}"
OUT="${2:-$ROOT/build/local/RightMan-v${VERSION}-local-${ARCH_SLUG}.dmg}"
if [[ "$OUT" != /* ]]; then OUT="$ROOT/$OUT"; fi
OUT_DIR="$(dirname "$OUT")"
OUT_NAME="$(basename "$OUT")"

codesign --verify --deep --strict "$APP"
mkdir -p "$OUT_DIR"

STAGE="$(mktemp -d "${TMPDIR:-/tmp}/RightManDMGStage.XXXXXX")"
MOUNT=""
cleanup() {
  if [[ -n "$MOUNT" ]]; then hdiutil detach "$MOUNT" -quiet >/dev/null 2>&1 || true; fi
  [[ -n "$STAGE" ]] && rm -rf "$STAGE"
  [[ -n "$MOUNT" ]] && rmdir "$MOUNT" >/dev/null 2>&1 || true
}
trap cleanup EXIT

ditto "$APP" "$STAGE/RightMan.app"
ln -s /Applications "$STAGE/Applications"
find "$STAGE" -name '.DS_Store' -delete
cat > "$STAGE/安装说明.txt" <<EOF
右键侠 v${VERSION}（build ${BUILD}）— 本机自用安装包
架构：${ARCHS}
生成日期：$(date '+%Y-%m-%d')

签名：ad-hoc，没有 Apple Developer ID 签名，也未公证。
仅用于本机，不要转发给其他 Mac。

安装：
1. 如果已有右键侠正在运行，先退出（⌘Q）。
2. 将 RightMan.app 拖到旁边的 Applications（应用程序）文件夹。
3. 从“应用程序”打开右键侠。若 macOS 阻止，右键 App → 打开。
4. 在“设置”页确认访达扩展已启用，并按页面提示授予完全磁盘访问权限。

本包没有补跑 macOS 14/15 验证；在 macOS 26 arm64 本机验证。
EOF

hdiutil create \
  -volname "RightMan v${VERSION} Local" \
  -srcfolder "$STAGE" \
  -ov -format UDZO -fs HFS+ \
  "$OUT" >/dev/null

hdiutil verify "$OUT" >/dev/null
MOUNT="$(mktemp -d "${TMPDIR:-/tmp}/RightManDMGMount.XXXXXX")"
hdiutil attach -readonly -nobrowse -mountpoint "$MOUNT" "$OUT" >/dev/null
test -d "$MOUNT/RightMan.app"
test -L "$MOUNT/Applications"
test "$(readlink "$MOUNT/Applications")" = "/Applications"
test -f "$MOUNT/安装说明.txt"
cmp -s "$APP/Contents/MacOS/RightMan" "$MOUNT/RightMan.app/Contents/MacOS/RightMan"
codesign --verify --deep --strict "$MOUNT/RightMan.app"
hdiutil detach "$MOUNT" >/dev/null
rmdir "$MOUNT"
MOUNT=""

(
  cd "$OUT_DIR"
  shasum -a 256 "$OUT_NAME" > "$OUT_NAME.sha256"
)
echo "Built $OUT"
echo "SHA-256: $(shasum -a 256 "$OUT" | awk '{print $1}')"
