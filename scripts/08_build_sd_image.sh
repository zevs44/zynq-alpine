#!/bin/sh
# 08_build_sd_image.sh — build the SD card image (FAT boot + ext4 root).
#
# Usage: scripts/08_build_sd_image.sh [project_root]
# Inputs: bootloader files, build/fit.itb, build/rootfs.
# Output: build/sd.img.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
BOOT="$ROOT/sources_ro/bootloader/${BOOTLOADER_VARIANT:-mainline}"
BOOT_AUTHOR="$ROOT/sources_ro/bootloader/author"
FIT="$ROOT/build/fit.itb"
FIT_NAND="$ROOT/build/fit.nand.itb"
ROOTFS="$ROOT/build/rootfs"
IMG="$ROOT/build/sd.img"
TMP="$ROOT/tmp/image-build"
FAT_IMG="$TMP/fat.img"
ROOT_IMG="$TMP/root.img"

for file in "$BOOT/boot.bin" "$BOOT/u-boot.img" "$BOOT/uboot_env.bin" "$FIT" "$FIT_NAND" \
  "$BOOT_AUTHOR/uboot.bin" "$BOOT_AUTHOR/uboot_env_nand.bin" "$ROOTFS/bin/busybox"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

# BL-012: the variant manifest is checked; BL-009/NV-007: files stay as in the source.
if [ -f "$BOOT/sha256sums" ]; then
  (cd "$BOOT" && sha256sum -c sha256sums) \
    || { echo "ERROR: bootloader checksums do not match ${BOOT}" >&2; exit 1; }
fi
if [ -f "$BOOT_AUTHOR/sha256sums" ]; then
  (cd "$BOOT_AUTHOR" && sha256sum -c sha256sums) \
    || { echo "ERROR: bootloader checksums do not match ${BOOT_AUTHOR}" >&2; exit 1; }
fi
echo "bootloader variant: ${BOOTLOADER_VARIANT:-mainline}"

mkdir -p "$TMP"
rm -f "$FAT_IMG" "$ROOT_IMG" "$IMG"
echo "rootfs size: $(du -sh "$ROOTFS" | cut -f 1)"
df -h "$ROOT" | tail -n 1

# BL-022: каждый файл сверяется с целевым разделом до записи.
FAT_BYTES=$((FAT_SECTORS * 512))
ROOT_BYTES=$(( (IMAGE_SIZE_MB - EXT4_START_SECTOR / 2048) * 1024 * 1024 ))
FIT_BYTES=$(wc -c < "$FIT")
FIT_NAND_BYTES=$(wc -c < "$FIT_NAND")
BOOT_BYTES=$((FIT_BYTES + FIT_NAND_BYTES + $(wc -c < "$BOOT/boot.bin") + $(wc -c < "$BOOT/u-boot.img") + $(wc -c < "$BOOT/uboot_env.bin") + $(wc -c < "$BOOT_AUTHOR/uboot.bin") + $(wc -c < "$BOOT_AUTHOR/uboot_env_nand.bin") + $(wc -c < "$SCRIPT_DIR/08_uenv.txt")))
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

dd if=/dev/zero of="$FAT_IMG" bs=512 count="$FAT_SECTORS" status=none
mkfs.vfat -n "$FAT_LABEL" "$FAT_IMG" >/dev/null
mcopy -i "$FAT_IMG" "$BOOT/boot.bin" ::boot.bin
mcopy -i "$FAT_IMG" "$BOOT/u-boot.img" ::u-boot.img
mcopy -i "$FAT_IMG" "$BOOT/uboot_env.bin" ::uboot_env.bin
mcopy -i "$FAT_IMG" "$SCRIPT_DIR/08_uenv.txt" ::uEnv.txt
mcopy -i "$FAT_IMG" "$FIT" ::fit.itb
# NAND install files (12_nand_install.sh): bootloader from the author pair,
# environment for the NAND bootloader and the NAND FIT without ramdisk.
mcopy -i "$FAT_IMG" "$BOOT_AUTHOR/uboot.bin" ::uboot.bin
mcopy -i "$FAT_IMG" "$BOOT_AUTHOR/uboot_env_nand.bin" ::uboot_env_nand.bin
mcopy -i "$FAT_IMG" "$FIT_NAND" ::fit.nand.itb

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
