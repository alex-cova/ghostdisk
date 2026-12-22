#!/bin/sh
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UI="$ROOT/macosx/PhotoRecUI"
BIN=""

if [ -x "$UI/.build/release/GhostDisk" ]; then
  BIN="$UI/.build/release/GhostDisk"
elif [ -x "$UI/.build/out/Products/Release/GhostDisk" ]; then
  BIN="$UI/.build/out/Products/Release/GhostDisk"
else
  echo "Release binary not found. Run macosx/build_all.sh first." >&2
  exit 1
fi

APP="${PHOTOREC_APP:-$ROOT/macosx/dist/GhostDisk.app}"
CONTENTS="$APP/Contents"
MACOS_DIR="$CONTENTS/MacOS"
RES_DIR="$CONTENTS/Resources"
FW_DIR="$CONTENTS/Frameworks"

TMPDIR_ICON="$(mktemp -d)"
ICONSET="$TMPDIR_ICON/AppIcon.iconset"

cleanup() {
  rm -rf "$TMPDIR_ICON"
}
trap cleanup EXIT

rm -rf "$APP"
mkdir -p "$MACOS_DIR" "$RES_DIR" "$FW_DIR" "$ROOT/macosx/dist"

cp "$BIN" "$MACOS_DIR/GhostDisk"
chmod 755 "$MACOS_DIR/GhostDisk"
# License texts are loaded from Contents/Resources/Licenses in the packaged app.
cp -R "$UI/Sources/PhotoRecUI/Licenses" "$RES_DIR/Licenses"
# Keep the SwiftPM resource bundle as well, for Bundle.module lookups.
BIN_DIR="$(dirname "$BIN")"
for bundle in "$BIN_DIR"/*.bundle; do
  [ -d "$bundle" ] || continue
  cp -R "$bundle" "$RES_DIR/"
done
cp "$UI/Resources/Info.plist" "$CONTENTS/Info.plist"
printf 'APPL????' > "$CONTENTS/PkgInfo"

swift "$ROOT/macosx/make_app_icon.swift" "$UI/Resources/GhostDisk.png" "$ICONSET"
iconutil -c icns "$ICONSET" -o "$RES_DIR/AppIcon.icns"

JPEG_REF="$(otool -L "$MACOS_DIR/GhostDisk" | awk '/libjpeg/{print $1; exit}')"
if [ -z "$JPEG_REF" ]; then
  echo "GhostDisk is not linked against libjpeg." >&2
  exit 1
fi

if [ ! -e "$JPEG_REF" ]; then
  echo "Linked libjpeg not found: $JPEG_REF" >&2
  exit 1
fi

JPEG_REAL="$(python3 -c 'import os,sys; print(os.path.realpath(sys.argv[1]))' "$JPEG_REF")"
cp "$JPEG_REAL" "$FW_DIR/libjpeg.8.dylib"
chmod 755 "$FW_DIR/libjpeg.8.dylib"

install_name_tool -id "@executable_path/../Frameworks/libjpeg.8.dylib" "$FW_DIR/libjpeg.8.dylib"
install_name_tool -change "$JPEG_REF" "@executable_path/../Frameworks/libjpeg.8.dylib" "$MACOS_DIR/GhostDisk"

codesign --force --sign - "$FW_DIR/libjpeg.8.dylib"
codesign --force --sign - \
  --identifier org.cgsecurity.PhotoRec \
  --entitlements "$UI/Resources/PhotoRec.entitlements" \
  "$APP"

echo "App: $APP"
