# PhotoRec MCP server

An [MCP](https://modelcontextprotocol.io) server over stdio that exposes the PhotoRec and TestDisk engines, built with the [Swift SDK](https://github.com/modelcontextprotocol/swift-sdk) 1.0.

## Build

Needs Swift 6.2.3 or later and macOS 15 or later.

```bash
macosx/build_engine.sh                      # builds src/libphotoreccore.a
cd macosx/MCPServer && swift build -c release
```

After rebuilding the engine, delete `.build` to force a relink.

## Register

```bash
claude mcp add photorec -- "$PWD/macosx/MCPServer/.build/release/photorec-mcp"
```

The binary links Homebrew's `libjpeg`, so it runs on a Mac that has `jpeg-turbo` installed.

## Tools

| Tool | What it does |
|------|--------------|
| `list_disks` | Disks the process can read |
| `list_recovery_targets` | Whole disk and partitions, for `recover_files` |
| `list_file_types` | File types PhotoRec can carve |
| `recover_files` | Start carving into a destination folder |
| `continue_recovery` | Resume a recovery paused on a full or unwritable destination |
| `find_partitions` | Read the partition table, or search for lost partitions |
| `list_files` | Browse FAT, exFAT, NTFS or ext, including deleted files |
| `copy_files` | Copy files or directories off a partition |
| `create_image` | Copy a source or one partition into an image file |
| `inspect_boot` | Check a boot sector without changing it |
| `job_status`, `stop_job` | Follow or stop a background recovery, search or image |

## Write tools

Registered only when the server is started with `--allow-writes`:

```bash
claude mcp add photorec-write -- "$PWD/macosx/MCPServer/.build/release/photorec-mcp" --allow-writes
```

| Tool | What it does |
|------|--------------|
| `repair_boot` | Rebuild or copy boot sectors, repair FAT or MFT |
| `write_partition_table` | Write the partitions found by `find_partitions` |
| `write_mbr_code` | Write new Intel MBR boot code |
| `delete_partition_table` | Clear the partition table |

On a damaged or wiped disk the detected partition table type can be wrong (a wiped MBR disk may read as GPT). Pass `table_type` to `find_partitions` and check it in the write preview.

**These cannot be undone.** Each previews unless `confirm` repeats the source path. That stops accidental calls, but the model supplies the value itself: your MCP client's approval prompt is the real check, so do not auto-approve these tools. Image a disk with `create_image` before writing to it. Before a table write or delete, the old partition list is appended to `mcp/backup.log`.

A `source` is an absolute path to a disk image or device. Raw devices usually need root or Full Disk Access; disk images do not.

## Safety

- Sources are opened read-only. With `--allow-writes`, a source is writable only while a confirmed write runs.
- The destination must be an existing folder. For a device source it must be on a different disk.
- `copy_files` can overwrite files already in the destination.
- Logs and sessions go to `~/Library/Application Support/PhotoRec` (sessions in `mcp/`).
