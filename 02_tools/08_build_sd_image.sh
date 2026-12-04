#!/bin/sh
# 08_build_sd_image.sh — build the SD card image (FAT boot + ext4 root).
#
# Usage: 02_tools/08_build_sd_image.sh [project_root]
# Inputs: bootloader files, 05_images/fit.itb, 05_images/rootfs.
# Output: 05_images/sd.img.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=08_image.env
. "$SCRIPT_DIR/08_image.env"

ROOT="${1:-.}"
BOOT="$ROOT/04_upstream_ro/bootloader/author"
FIT="$ROOT/05_images/fit.itb"
ROOTFS="$ROOT/05_images/rootfs"
IMG="$ROOT/05_images/sd.img"
TMP="$ROOT/tmp/image-build"
FAT_IMG="$TMP/fat.img"
ROOT_IMG="$TMP/root.img"

for file in "$BOOT/boot.bin" "$BOOT/u-boot.img" "$FIT" "$ROOTFS/bin/busybox"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

mkdir -p "$TMP"
rm -f "$FAT_IMG" "$ROOT_IMG" "$IMG"
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f 1)"
df -h "$ROOT" | tail -n 1

dd if=/dev/zero of="$FAT_IMG" bs=512 count="$FAT_SECTORS" status=none
mkfs.vfat -n "$FAT_LABEL" "$FAT_IMG" >/dev/null
mcopy -i "$FAT_IMG" "$BOOT/boot.bin" ::boot.bin
mcopy -i "$FAT_IMG" "$BOOT/u-boot.img" ::u-boot.img
mcopy -i "$FAT_IMG" "$SCRIPT_DIR/08_uenv.txt" ::uEnv.txt
mcopy -i "$FAT_IMG" "$FIT" ::fit.itb

ROOT_MB=$((IMAGE_SIZE_MB - EXT4_START_SECTOR / 2048))
dd if=/dev/zero of="$ROOT_IMG" bs=1M count="$ROOT_MB" status=none
mkfs.ext4 -F -q -L "$ROOT_LABEL" -b 4096 -d "$ROOTFS" "$ROOT_IMG"

dd if=/dev/zero of="$IMG" bs=1M count="$IMAGE_SIZE_MB" status=none
sfdisk "$IMG" >/dev/null <<EOF
label: dos
start=${FAT_START_SECTOR}, size=${FAT_SECTORS}, type=c, bootable
start=${EXT4_START_SECTOR}, type=83
EOF

dd if="$FAT_IMG" of="$IMG" bs=512 seek="$FAT_START_SECTOR" conv=notrunc status=none
dd if="$ROOT_IMG" of="$IMG" bs=512 seek="$EXT4_START_SECTOR" conv=notrunc status=none

echo "OK: sd.img $(wc -c < "$IMG") bytes"
