#!/bin/sh
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$ROOT/src/libphotoreccore.a"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/photorec-smoke.XXXXXX")"
IMAGE="$WORKDIR/disk.img"
DEST="$WORKDIR/recovered"
BIN="$WORKDIR/smoke_recovery"
JPEG="$WORKDIR/source.jpg"

cleanup() {
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

if [ ! -f "$LIB" ]; then
  echo "Build the engine first: macosx/build_engine.sh" >&2
  exit 1
fi

mkdir -p "$DEST"

python3 - "$JPEG" <<'PY'
import sys
from PIL import Image
image = Image.new("RGB", (64, 64), (32, 96, 160))
image.save(sys.argv[1], format="JPEG", quality=90)
PY

dd if=/dev/zero of="$IMAGE" bs=1m count=4 status=none
dd if="$JPEG" of="$IMAGE" bs=1 seek=1048576 conv=notrunc status=none

clang -o "$BIN" "$ROOT/macosx/smoke_recovery.c" \
  -I "$ROOT/macosx/PhotoRecCore/include" \
  "$LIB" \
  -L /opt/homebrew/lib \
  -ljpeg -lz -liconv -lc++

"$BIN" "$IMAGE" "$DEST"

RECOVERED="$(find "$DEST" -name 'f0002048.jpg' -print | head -n 1)"
if [ -z "$RECOVERED" ]; then
  echo "Smoke test failed: f0002048.jpg was not recovered." >&2
  find "$DEST" -type f -print >&2
  exit 1
fi

if ! cmp -s "$JPEG" "$RECOVERED"; then
  echo "Smoke test failed: recovered JPEG does not match the source file." >&2
  exit 1
fi

echo "Smoke test passed: recovered $RECOVERED"

# Optionally test the separately built scripted tools on the same fixture.
if [ "$#" -eq 1 ]; then
  TOOLS="$(cd "$1" && pwd)"
  (
    cd "$WORKDIR"
    "$TOOLS/fidentify" source.jpg | grep -q 'jpg'
    "$TOOLS/photorec" /d "$WORKDIR/scripted" /cmd disk.img \
      partition_none,fileopt,everything,disable,jpg,enable,search
    cmp source.jpg scripted.1/f0002048.jpg
    "$TOOLS/testdisk" /list disk.img | grep -q 'Disk disk.img'

    # An unanswered confirmation must leave the image unchanged.
    cp disk.img disposable.img
    if "$TOOLS/testdisk" /cmd disposable.img partition_i386,delete 2>declined.log; then
      echo "Unexpected success for an unconfirmed partition write" >&2
      exit 1
    fi
    grep -q 'Write skipped' declined.log
    cmp disk.img disposable.img
  )
  echo "Scripted recovery and write confirmation checks passed."
fi
