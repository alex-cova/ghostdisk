#!/bin/sh
set -e
export MACOSX_DEPLOYMENT_TARGET=27.0
ROOT="$(cd "$(dirname "$0")/.." && pwd)"
cd "$ROOT"

export PATH="/opt/homebrew/bin:$PATH"
export PKG_CONFIG_PATH="/opt/homebrew/lib/pkgconfig:${PKG_CONFIG_PATH:-}"

if ! command -v pkg-config >/dev/null 2>&1; then
  echo "Install pkgconf: brew install pkgconf" >&2
  exit 1
fi

if [ ! -f "$ROOT/config.status" ] || [ "$ROOT/configure" -nt "$ROOT/config.status" ] || ! grep -q enable-macos-gui "$ROOT/config.status" 2>/dev/null; then
  CPPFLAGS="-I/opt/homebrew/opt/gettext/include ${CPPFLAGS:-}"
  LDFLAGS="-L/opt/homebrew/lib ${LDFLAGS:-}"
  ./configure --enable-macos-gui \
    CPPFLAGS="$CPPFLAGS" LDFLAGS="$LDFLAGS"
fi

make -C src -j"$(sysctl -n hw.ncpu)" libphotoreccore.a
echo "Built: $ROOT/src/libphotoreccore.a"