#!/bin/sh
# Builds macosx/dist/GhostDisk.app: C engine, SwiftUI app, then the bundle.
#
#   macosx/build_all.sh          build the app
#   macosx/build_all.sh --open   build it, then launch it
set -e
export MACOSX_DEPLOYMENT_TARGET=27.0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
UI="$ROOT/macosx/PhotoRecUI"
APP="$ROOT/macosx/dist/GhostDisk.app"
export PATH="/opt/homebrew/bin:$PATH"

OPEN=0
case "${1:-}" in
  "") ;;
  --open) OPEN=1 ;;
  *) echo "usage: $0 [--open]" >&2; exit 2 ;;
esac

# Check everything up front, so a missing tool does not fail the build halfway.
missing=""
command -v swift >/dev/null 2>&1 || { echo "Install Xcode or its command line tools." >&2; exit 1; }
command -v pkg-config >/dev/null 2>&1 || missing="$missing pkgconf"
[ -e /opt/homebrew/opt/jpeg-turbo/lib/libjpeg.dylib ] || missing="$missing jpeg-turbo"
if [ -n "$missing" ]; then
  echo "Missing dependencies. Run: brew install$missing" >&2
  exit 1
fi

"$ROOT/macosx/build_engine.sh"

# SwiftPM does not track libphotoreccore.a: remove the old binary to force a relink.
rm -f "$UI/.build/release/GhostDisk" "$UI/.build/out/Products/Release/GhostDisk"
(cd "$UI" && swift build -c release)

"$ROOT/macosx/package_app.sh"
codesign --verify --deep --strict "$APP"

echo "Built: $APP"
if [ "$OPEN" = 1 ]; then
  open "$APP"
fi
