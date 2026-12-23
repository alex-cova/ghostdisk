<img src="macosx/PhotoRecUI/Resources/GhostDisk.png" width="128" alt="GhostDisk logo">

# GhostDisk

Native macOS app for recovering lost files (PhotoRec) and lost partitions (TestDisk). The [MCP server](macosx/MCPServer/README.md) uses the same recovery engines.

![GhostDisk showing the Recover Files screen for a disk image](screenshots/screenshot-1.png)

![GhostDisk scan in progress showing the scan dashboard and recovered files list](screenshots/screenshot-2.png)

## Requirements

- Apple Silicon Mac with macOS 27 or later
- Homebrew is needed only to build the app, not to run the packaged `GhostDisk.app`

## Build

```bash
brew install pkgconf gettext jpeg-turbo
macosx/build_all.sh
```

The app is created at `macosx/dist/GhostDisk.app`. See [macosx/README.md](macosx/README.md) for details.

## Run

```bash
open macosx/dist/GhostDisk.app
```

### Run with sudo

If the app can't access a disk, run it as root from the repository folder:

```bash
sudo -H macosx/dist/GhostDisk.app/Contents/MacOS/GhostDisk
```

If you copied the app to Applications, use `/Applications/GhostDisk.app/Contents/MacOS/GhostDisk`.

When run this way, the logs are in `/var/root/Library/Application Support/PhotoRec`, and recovered files are owned by `root`.

## Disk permissions

As an alternative to `sudo`, you can give your user access to one disk. Find its identifier first (the examples use `disk7`):

```bash
diskutil list
```

**Read only** (enough to recover files):

```bash
sudo chmod o+r /dev/disk7 /dev/rdisk7
```

**Read and write** (needed for TestDisk to write partition tables or repair boot sectors):

```bash
sudo chmod o+rw /dev/disk7 /dev/rdisk7
```

To remove the access again:

```bash
sudo chmod o-rw /dev/disk7 /dev/rdisk7
```

> **Warning:** these commands apply to every user and program on the Mac, not only GhostDisk. With write access, any of them can destroy the data on that disk. Check the identifier carefully, and remove the access when you finish. It can also reset when the disk is reconnected or the Mac restarts.

Partitions have their own device files (for example `/dev/disk7s1`), so change those too if you need to open a single partition. Save recovered files to a different disk from the one you are recovering.

## Command-line tools

The separate command-line build (`./configure && make`) provides `fidentify`, scripted `photorec /cmd` and `testdisk /cmd`, and `testdisk /list`. Interactive menus and the `inter` command have been retired. Commands that require a prompt fail without confirmation. Existing explicit write commands can still modify disks.

## Recovery engines

**TestDisk** checks the partition and boot sectors of your disks.
It is very useful in recovering lost partitions.

It works with:

- DOS/Windows FAT12, FAT16 and FAT32
- NTFS (Windows NT/2K/XP)
- Linux Ext2 and Ext3
- BeFS (BeOS)
- BSD disklabel (FreeBSD/OpenBSD/NetBSD)
- CramFS (Compressed File System)
- HFS and HFS+, Hierarchical File System
- JFS, IBM's Journaled File System
- Linux Raid
- Linux Swap (versions 1 and 2)
- LVM and LVM2, Linux Logical Volume Manager
- Netware NSS
- ReiserFS 3.5, 3.6 and 4
- Sun Solaris i386 disklabel
- UFS and UFS2 (Sun/BSD/...)
- XFS, SGI's Journaled File System

**PhotoRec** is file data recovery software designed to recover
lost pictures from digital camera memory or even hard disks.
It has been extended to search also for non audio/video headers.

It searches for:

- Sun/NeXT audio data (.au)
- RIFF audio/video (.avi/.wav)
- BMP bitmap (.bmp)
- bzip2 compressed data (.bz2)
- Source code written in C (.c)
- Canon Raw picture (.crw)
- Canon catalog (.ctg)
- FAT subdirectory
- Microsoft Office Document (.doc)
- Nikon dsc (.dsc)
- HTML page (.html)
- JPEG picture (.jpg)
- MOV video (.mov)
- MP3 audio (MPEG ADTS, layer III, v1) (.mp3)
- Moving Picture Experts Group video (.mpg)
- Minolta Raw picture (.mrw)
- Olympus Raw Format picture (.orf)
- Portable Document Format (.pdf)
- Perl script (.pl)
- Portable Network Graphics (.png)
- Raw Fujifilm picture (.raf)
- Contax picture (.raw)
- Rollei picture (.rdc)
- Rich Text Format (.rtf)
- Shell script (.sh)
- Tar archive (.tar)
- Tag Image File Format (.tiff)
- Microsoft ASF (.wma)
- Sigma/Foveon X3 raw picture (.x3f)
- Zip archive (.zip)

TestDisk and PhotoRec run on:

- DOS, Win 9x
- Windows
- Linux
- FreeBSD, NetBSD, OpenBSD
- SunOS

Both are licensed under the GNU General Public License.

See the [latest documentation](https://github.com/cgsecurity/testdisk_documentation)
To build from source, read [INSTALL](INSTALL).

Christophe GRENIER
[grenier@cgsecurity.org](mailto:grenier@cgsecurity.org)
[https://www.cgsecurity.org/](https://www.cgsecurity.org/)

[![Build Status](https://travis-ci.org/cgsecurity/testdisk.svg?branch=master)](https://travis-ci.org/cgsecurity/testdisk)
