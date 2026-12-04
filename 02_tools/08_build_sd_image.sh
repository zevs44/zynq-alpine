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

for file in "$BOOT/boot.bin" "$BOOT/u-boot.img" "$FIT" "$ROOTFS/bin/busybox"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

rm -f "$IMG"
dd if=/dev/zero of="$IMG" bs=1M count="$IMAGE_SIZE_MB" status=none

sfdisk "$IMG" >/dev/null <<EOF
label: dos
start=${FAT_START_SECTOR}, size=${FAT_SECTORS}, type=c, bootable
start=${EXT4_START_SECTOR}, type=83
EOF

FAT_OFFSET=$((FAT_START_SECTOR * 512))
EXT4_OFFSET=$((EXT4_START_SECTOR * 512))

mkfs.vfat --offset "$FAT_START_SECTOR" -n "$FAT_LABEL" "$IMG" "$FAT_SECTORS" >/dev/null
mcopy -i "$IMG@@${FAT_OFFSET}" "$BOOT/boot.bin" ::boot.bin
mcopy -i "$IMG@@${FAT_OFFSET}" "$BOOT/u-boot.img" ::u-boot.img
mcopy -i "$IMG@@${FAT_OFFSET}" "$SCRIPT_DIR/08_uenv.txt" ::uEnv.txt
mcopy -i "$IMG@@${FAT_OFFSET}" "$FIT" ::fit.itb

EXT4_BYTES=$((IMAGE_SIZE_MB * 1024 * 1024 - EXT4_OFFSET))
EXT4_BLOCKS=$((EXT4_BYTES / 4096))
mkfs.ext4 -F -q -L "$ROOT_LABEL" -b 4096 -E "offset=${EXT4_OFFSET}" \
  -d "$ROOTFS" "$IMG" "$EXT4_BLOCKS"

echo "OK: sd.img $(wc -c < "$IMG") bytes"
