#!/bin/sh
set -e

ROOT="$(cd "$(dirname "$0")/.." && pwd)"
LIB="$ROOT/src/libphotoreccore.a"
WORKDIR="$(mktemp -d "${TMPDIR:-/tmp}/testdisk-smoke.XXXXXX")"
IMAGE="$WORKDIR/disk.img"
DEST="$WORKDIR/copied"
COPIED_IMAGE="$WORKDIR/partition.img"
BIN="$WORKDIR/smoke_testdisk"
SOURCE="$WORKDIR/HELLO.TXT"
ATTACH=""

cleanup() {
  if [ -n "$ATTACH" ]; then
    diskutil unmountDisk "$ATTACH" >/dev/null 2>&1 || true
    hdiutil detach "$ATTACH" >/dev/null 2>&1 || true
  fi
  rm -rf "$WORKDIR"
}
trap cleanup EXIT

if [ ! -f "$LIB" ]; then
  echo "Build the engine first: macosx/build_engine.sh" >&2
  exit 1
fi

mkdir -p "$DEST"
printf 'testdisk-smoke\n' > "$SOURCE"

dd if=/dev/zero of="$IMAGE" bs=1m count=64 status=none
ATTACH="$(hdiutil attach -nomount -imagekey diskimage-class=CRawDiskImage "$IMAGE" | awk 'NR==1 { print $1 }')"
diskutil partitionDisk "$ATTACH" MBR FAT32 TESTDISK 100% >/dev/null
if [ ! -d /Volumes/TESTDISK ]; then
  echo "Smoke test failed: FAT volume did not mount." >&2
  exit 1
fi
cp "$SOURCE" /Volumes/TESTDISK/HELLO.TXT
sync
diskutil unmountDisk "$ATTACH" >/dev/null
hdiutil detach "$ATTACH" >/dev/null
ATTACH=""

clang -o "$BIN" "$ROOT/macosx/smoke_testdisk.c" \
  -I "$ROOT/macosx/TestDiskCore/include" \
  "$LIB" \
  -L /opt/homebrew/lib \
  -ljpeg -lz -liconv -lc++

"$BIN" "$IMAGE" "$DEST" "$COPIED_IMAGE"

if [ ! -s "$COPIED_IMAGE" ]; then
  echo "Smoke test failed: partition image was not written." >&2
  exit 1
fi

COPIED="$(find "$DEST" -iname 'HELLO.TXT' -print | head -n 1)"
if [ -z "$COPIED" ]; then
  echo "Smoke test failed: HELLO.TXT was not copied." >&2
  find "$DEST" -print >&2
  exit 1
fi

if ! cmp -s "$SOURCE" "$COPIED"; then
  echo "Smoke test failed: copied HELLO.TXT does not match the source file." >&2
  exit 1
fi

echo "Smoke test passed: analysed FAT image, copied $COPIED, recovered and wrote the partition table"
