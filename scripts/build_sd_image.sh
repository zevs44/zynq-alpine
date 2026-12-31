#!/bin/sh
# build_sd_image.sh — build the SD card image (FAT boot + ext4 root).
#
# Usage: scripts/build_sd_image.sh [project_root]
# Inputs: bootloader files, ${FIT_PATH}, ${FIT_NAND_PATH}, ${ROOTFS_DIR}.
# Output: ${SD_IMAGE_PATH}.
# Layout, labels and file lists come from scripts/image.env (BL-014).
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
BOOT="$ROOT/${BOOTLOADER_DIR}"
FIT="$ROOT/${FIT_PATH}"
FIT_NAND="$ROOT/${FIT_NAND_PATH}"
ROOTFS="$ROOT/${ROOTFS_DIR}"
IMG="$ROOT/${SD_IMAGE_PATH}"
TMP="$ROOT/${TMP_DIR}/image-build"
FAT_IMG="$TMP/fat.img"
ROOT_IMG="$TMP/root.img"

for file in "$FIT" "$FIT_NAND" "$ROOTFS/bin/busybox"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done
for file in $FAT_FILES_BOOT; do
  [ -f "$BOOT/$file" ] || { echo "ERROR: missing $BOOT/$file" >&2; exit 1; }
done

# BL-012: the variant manifest is checked; BL-009/NV-007: files stay as in the source.
if [ -f "$BOOT/sha256sums" ]; then
  (cd "$BOOT" && sha256sum -c sha256sums) \
    || { echo "ERROR: bootloader checksums do not match ${BOOT}" >&2; exit 1; }
fi
echo "bootloader variant: ${BOOTLOADER_VARIANT}"

mkdir -p "$TMP"
rm -f "$FAT_IMG" "$ROOT_IMG" "$IMG"
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f 1)"
df -h "$ROOT" | tail -n 1

# BL-022: каждый файл сверяется с целевым разделом до записи.
FAT_BYTES=$((FAT_SECTORS * SECTOR_SIZE))
ROOT_MB=$((IMAGE_SIZE_MB - EXT4_START_SECTOR / SECTORS_PER_MB))
ROOT_BYTES=$((ROOT_MB * 1024 * 1024))
FIT_BYTES=$(wc -c < "$FIT")
FIT_NAND_BYTES=$(wc -c < "$FIT_NAND")
BOOT_BYTES=$((FIT_BYTES + FIT_NAND_BYTES + $(wc -c < "$ROOT/${FAT_UENV_SOURCE}")))
for file in $FAT_FILES_BOOT; do
  BOOT_BYTES=$((BOOT_BYTES + $(wc -c < "$BOOT/$file")))
done
echo "FAT partition: ${FAT_BYTES} bytes, boot files: ${BOOT_BYTES} bytes, FIT: ${FIT_BYTES} bytes, NAND FIT: ${FIT_NAND_BYTES} bytes"
if [ "$FIT_BYTES" -ge "$FAT_BYTES" ] || [ "$BOOT_BYTES" -ge "$FAT_BYTES" ]; then
  echo "ERROR: boot files do not fit the FAT partition" >&2
  exit 1
fi

# BL-023: размер корня сверяется с бюджетом образа до записи.
ROOTFS_BYTES=$(du -sb "$ROOTFS" | cut -f 1)
echo "root partition: ${ROOT_BYTES} bytes, rootfs: ${ROOTFS_BYTES} bytes"
if [ "$ROOTFS_BYTES" -ge "$ROOT_BYTES" ]; then
  echo "ERROR: rootfs does not fit the root partition" >&2
  echo "largest paths:" >&2
  du -sk "$ROOTFS"/* 2>/dev/null | sort -rn | head -n 10 >&2
  exit 1
fi

dd if=/dev/zero of="$FAT_IMG" bs="$SECTOR_SIZE" count="$FAT_SECTORS" status=none
mkfs.vfat -n "$FAT_LABEL" "$FAT_IMG" >/dev/null
for file in $FAT_FILES_BOOT; do
  mcopy -i "$FAT_IMG" "$BOOT/$file" "::${file}"
done
mcopy -i "$FAT_IMG" "$ROOT/${FAT_UENV_SOURCE}" "::${FAT_UENV_TARGET}"
for file in $FAT_FILES_FIT; do
  mcopy -i "$FAT_IMG" "$ROOT/${FIT_PATH%/*}/$file" "::${file}"
done

dd if=/dev/zero of="$ROOT_IMG" bs=1M count="$ROOT_MB" status=none
mkfs.ext4 -F -q -L "$ROOT_LABEL" -b "$EXT4_BLOCK_SIZE" -d "$ROOTFS" "$ROOT_IMG"

dd if=/dev/zero of="$IMG" bs=1M count="$IMAGE_SIZE_MB" status=none
sfdisk "$IMG" >/dev/null <<EOF
label: dos
start=${FAT_START_SECTOR}, size=${FAT_SECTORS}, type=${FAT_PARTITION_TYPE}, bootable
start=${EXT4_START_SECTOR}, type=${ROOT_PARTITION_TYPE}
EOF

dd if="$FAT_IMG" of="$IMG" bs="$SECTOR_SIZE" seek="$FAT_START_SECTOR" conv=notrunc status=none
dd if="$ROOT_IMG" of="$IMG" bs="$SECTOR_SIZE" seek="$EXT4_START_SECTOR" conv=notrunc status=none

echo "OK: sd.img $(wc -c < "$IMG") bytes"
