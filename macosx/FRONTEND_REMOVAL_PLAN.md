# Retire QPhotoRec and the ncurses frontends

**Implementation record** — Both interactive frontends were removed. SwiftUI remains the interactive interface. The separate CLI build retains scripted commands. The inventory and filenames below describe the pre-removal tree.

Keep GhostDisk's SwiftUI app, MCP server, both C/C++ bridges, recovery engines, file signatures, filesystem support and fidentify. Keep Autotools for this change. Do not remove disk backends or unrelated platform support.

**Compatibility decision before phase 3** — Retiring the interactive testdisk and photorec programs also affects callers that use their command-line flags or scripted commands. Inventory those callers first. Preserve required noninteractive behavior in a headless entry point with regression tests. If the binaries are retired entirely, document the command breakage explicitly.

## 1. Establish a reproducible baseline

- Save a recoverable snapshot of all source files, including untracked files. Work in an isolated copy with no existing objects, generated configuration, static archive or Swift build cache.
- Build with macosx/build_all.sh, build the MCP server with swift build --package-path macosx/MCPServer, and build fidentify. Run both smoke scripts below. Record public bridge symbols, supported formats and fixture results for comparison.
- Expand the source lists in src/Makefile.am and inspect compiler dependency files and symbol references. Classify each candidate as shared, UI-only or needed by another target. Include headers, Android recipes, analysis targets, fuzzers and scripts.

## 2. Remove Qt in one independently testable change

- Retire the qphotorec target and its qmainrec.cpp, qphotorec.cpp, qphbs.cpp, qpsearch.cpp and qphotorec.h. Preserve the Qt-free scan and block-size implementations in macosx/PhotoRecCore.
- Follow both QRC manifests to remove exclusive translations, generated resources, icons and artwork. Check references before deleting shared assets. Remove Qt icon installation, manual pages and distribution entries.
- Remove Qt detection, flags, link lists, USEQT, moc, rcc and lrelease rules. Update macosx/build_engine.sh and other configure callers in the same change. Keep C++ support for both bridges.
- Regenerate and run the verification checklist. Check a clean build without Qt tools installed or on PATH.

## 3. Separate terminal code from the engines

The two ncurses C lists contain 64 distinct files. **27 are directly included in the native archive source lists.** Preserve these files and inspect any conditional UI sections individually.

```
addpart.c adv.c askloc.c chgarch.c chgtype.c dimage.c dirpart.c
ext2_sb.c ext2_sbn.c fat1x.c fat32.c fat_adv.c fat_cluster.c
fat_unformat.c geometry.c godmode.c intrface.c io_redir.c
ntfs_adv.c ntfs_fix.c ntfs_udl.c tdelete.c texfat.c thfs.c
tmbrcode.c tntfs.c tpartwr.c
```

- Review the other 37 files against all retained targets. Start with phmain.c and testdisk.c, then trace menus, screen rendering, argument parsing and recovery loops. Absence from the archive alone does not prove a file is disposable.
- Move required declarations from intrfn.h into a small UI-independent header before retiring terminal headers. Preserve need_to_stop, logging and cancellation behavior. Verify all callers of ask_confirmation. The current testdisk_noconsole.c returns yes and relies on SwiftUI confirmation. Keep write authorization at the caller and verify cancellation leaves the image unchanged.
- Remove UI-only branches from mixed files using the existing no-ncurses behavior as the baseline. Preserve recovery algorithms, return codes, error handling, partition writes and public bridge signatures. Test PhotoRec and TestDisk separately after each extraction.

## 4. Retire terminal targets and dependencies

- Remove obsolete program targets and exclusive files only after phase 3. Resolve photorecf, extras, static builds, analysis recipes and generated Android source lists explicitly. Keep independent utilities and tests working.
- Remove curses, ncursesw, PDCurses and tinfo probes, header checks, linker flags and obsolete feature guards. Retain unrelated threading, gettext, filesystem and image dependencies.
- Ensure the supported macOS configuration still builds libphotoreccore.a and fidentify. Avoid a default configuration that references deleted programs. Update configure callers, Homebrew hints, cached configuration checks, CI, install rules, localized manuals and README files.

## Verification after each removal

1. Regenerate Autotools files with aclocal -I m4, autoheader, autoconf and automake. Test a fresh configure and build, then an incremental rebuild from the previous configuration.
2. Repeat the baseline builds. Run sh macosx/smoke_recovery.sh for byte-identical JPEG recovery and sh macosx/smoke_testdisk.sh for FAT analysis, file copy and partition-table recovery. Use disposable images only.
3. Compare bridge exports and format inventory against baseline. Exercise image opening, scan cancellation, progress, file selection, read-only browsing and rejected writes in GhostDisk. Verify retained scripted workflows and MCP operations.
4. Inspect linked libraries with otool -L and unresolved archive symbols with nm -u. Check active build recipes and packaged files for retired dependencies, generated code, binaries and manuals. Verify installation into a temporary DESTDIR.
5. If a check regresses, revert the affected phase and isolate the missing dependency before continuing. Keep the baseline snapshot until final acceptance.
