#!/bin/sh
# SPDX-License-Identifier: GPL-3.0-or-later
# Build read-only SquashFS /system image (system.sqsh) for VeraDroid Mini v0.4.0.
# Usage: sh builder/mk-mini-squashfs.sh <rootfs_tar_gz> <out_sqsh> [gzip|gzip32|lz4|nod]
set -eu
ROOTFS_TGZ=${1:?missing rootfs tar.gz}
OUT_SQSH=${2:?missing output system.sqsh}
COMP=${3:-gzip}

command -v mksquashfs >/dev/null 2>&1 || { echo "ERROR: mksquashfs not found" >&2; exit 1; }
WORK=$(mktemp -d /tmp/mini-sqsh-build.XXXXXX)
trap 'rm -rf "$WORK"' EXIT

tar -xzf "$ROOTFS_TGZ" -C "$WORK"
[ -d "$WORK/system" ] || { echo "ERROR: $ROOTFS_TGZ does not contain system/" >&2; exit 1; }

case "$COMP" in
    lz4)
        mksquashfs "$WORK/system" "$OUT_SQSH.tmp" -comp lz4 -Xhc -b 131072 -no-progress -noappend
        ;;
    gzip32)
        # 32 KB block size cuts random 4 KB page-fault decompression work by 4x on 256-512 MB A7/A9 Kindles (+3 MB image)
        mksquashfs "$WORK/system" "$OUT_SQSH.tmp" -comp gzip -b 32768 -no-progress -noappend
        ;;
    nod)
        mksquashfs "$WORK/system" "$OUT_SQSH.tmp" -noD -noI -noF -b 65536 -no-progress -noappend
        ;;
    *)
        mksquashfs "$WORK/system" "$OUT_SQSH.tmp" -comp gzip -b 131072 -no-progress -noappend
        ;;
esac
chmod 644 "$OUT_SQSH.tmp"
mv -f "$OUT_SQSH.tmp" "$OUT_SQSH"
ls -lh "$OUT_SQSH"
