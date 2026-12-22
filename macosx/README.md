# GhostDisk for macOS

Native **Apple Silicon / macOS 27 or later** frontend for PhotoRec and TestDisk. The recovery engine stays in C; `win32.c` / `hdwin32.c` are omitted from the macOS library build.

## Build the engine

```bash
brew install pkgconf gettext jpeg-turbo
chmod +x macosx/build_engine.sh macosx/build_all.sh macosx/package_app.sh
macosx/build_engine.sh
```

This runs `./configure --enable-macos-gui` and produces `src/libphotoreccore.a`.

SwiftUI is the interactive interface. The separate scripted command-line programs are omitted in this mode.

## Build & run the Mac app

```bash
macosx/build_all.sh
open macosx/dist/GhostDisk.app
```

`build_all.sh` compiles the engine, builds the SwiftUI frontend, and packages `macosx/dist/GhostDisk.app` with an Info.plist, app icon, bundled `libjpeg`, and an ad-hoc signature. Launch that bundle from Finder or with `open`.

Recovery needs read access to disks (often **Full Disk Access** in System Settings). Use **Help > Full Disk Access Settings** if the disk list is empty. Writes recovered files only to the destination folder you choose. After a successful run, **Show Recovered Files** opens the `recup_dir` folder in Finder.

Open a disk image from **File > Open Disk Image…**, drop it on the window, or use **Add Image…**.

Switch the window mode to **TestDisk** to analyse partition tables, run Quick Search or Deeper Search, change a partition type, list and copy files from FAT/exFAT/NTFS/ext partitions, repair boot sectors, and write a recovered partition table. TestDisk writes require a writable disk or disk image. The TestDisk log is `testdisk.log` in `~/Library/Application Support/PhotoRec`.

Open **Help > Third-Party Licenses…** to read the licenses for PhotoRec, TestDisk, bundled engine code, linked libraries, and the MCP server dependencies.

## Smoke test

```bash
chmod +x macosx/smoke_recovery.sh
macosx/smoke_recovery.sh
```

The script builds a 4 MiB disk image with a JPEG at offset 1 MiB, recovers it through the C bridge, and checks that `f0002048.jpg` matches the source file.

Run `macosx/smoke_testdisk.sh` to test partition recovery on a temporary disk image. If you also built the scripted tools in a separate source tree, pass their directory to `macosx/smoke_recovery.sh /path/to/tools` to test JPEG recovery, partition listing, and refusal of an unconfirmed write. The JPEG fixture requires Python with Pillow.

## Layout

| Path | Role |
|------|------|
| `macosx/PhotoRecCore/` | C/C++ bridge + scan loop |
| `macosx/TestDiskCore/` | C/C++ TestDisk bridge |
| `macosx/PhotoRecUI/` | SwiftUI application |
| `macosx/dist/GhostDisk.app` | Packaged Mac app |
| `macosx/smoke_recovery.sh` | JPEG recovery smoke test |
| `macosx/smoke_testdisk.sh` | TestDisk analyse and file-list smoke test |
| `src/libphotoreccore.a` | Static engine library |

## Re-configure

```bash
./configure --enable-macos-gui
make -C src libphotoreccore.a
```
