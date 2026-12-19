#!/bin/sh
# 09_verify_sd_image.sh — verify the SD image structure and labels (BL-001, BL-015).
#
# Usage: scripts/09_verify_sd_image.sh [project_root]
# One input, one exit code: 0 — image is valid, 1 — finding.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
IMG="$ROOT/build/sd.img"
FIT="$ROOT/build/fit.itb"
TMP="$ROOT/tmp/image-check"
FAT_OFFSET=$((FAT_START_SECTOR * 512))
EXT4_OFFSET=$((EXT4_START_SECTOR * 512))

fail=0

[ -f "$IMG" ] || { echo "ERROR: missing ${IMG}" >&2; exit 1; }
mkdir -p "$TMP"

if ! dumpimage -l "$FIT" > "$TMP/fit.txt" 2>&1; then
  echo "ERROR: FIT structure is invalid"
  fail=1
fi
for entry in kernel fdt ramdisk; do
  if ! grep -q " ${entry}" "$TMP/fit.txt"; then
    echo "ERROR: FIT has no ${entry} image"
    fail=1
  fi
done

FIT_NAND="$ROOT/build/fit.nand.itb"
[ -f "$FIT_NAND" ] || { echo "ERROR: missing ${FIT_NAND}" >&2; exit 1; }
if ! dumpimage -l "$FIT_NAND" > "$TMP/fit_nand.txt" 2>&1; then
  echo "ERROR: NAND FIT structure is invalid"
  fail=1
fi
for entry in kernel fdt; do
  if ! grep -q " ${entry}" "$TMP/fit_nand.txt"; then
    echo "ERROR: NAND FIT has no ${entry} image"
    fail=1
  fi
done
if grep -q " ramdisk" "$TMP/fit_nand.txt"; then
  echo "ERROR: NAND FIT must not contain a ramdisk"
  fail=1
fi
fit_nand_size=$(wc -c < "$FIT_NAND")
if [ "$fit_nand_size" -gt 10485760 ]; then
  echo "ERROR: NAND FIT (${fit_nand_size} B) is larger than the kernel partition (10485760 B)"
  fail=1
fi

dd if="$IMG" of="$TMP/fat.img" bs=512 skip="$FAT_START_SECTOR" \
  count="$FAT_SECTORS" status=none
if ! fsck.fat -n "$TMP/fat.img" > "$TMP/fat.txt" 2>&1; then
  echo "ERROR: FAT filesystem check failed"
  cat "$TMP/fat.txt"
  fail=1
fi
for file in boot.bin u-boot.img uboot_env.bin uEnv.txt fit.itb uboot.bin uboot_env_nand.bin fit.nand.itb; do
  if ! mdir -i "$TMP/fat.img" "::${file}" > /dev/null 2>&1; then
    echo "ERROR: missing ${file} on the FAT partition"
    fail=1
  fi
done
if ! mtype -i "$TMP/fat.img" ::uEnv.txt | grep -q "root=/dev/mmcblk0p2"; then
  echo "ERROR: uEnv.txt does not point to the SD root"
  fail=1
fi

fat_label="$(blkid -p -s LABEL -o value -O "$FAT_OFFSET" "$IMG" || true)"
root_label="$(blkid -p -s LABEL -o value -O "$EXT4_OFFSET" "$IMG" || true)"
[ "$fat_label" = "$FAT_LABEL" ] || { echo "ERROR: FAT label ${fat_label}"; fail=1; }
[ "$root_label" = "$ROOT_LABEL" ] || { echo "ERROR: root label ${root_label}"; fail=1; }

if [ "$fail" -eq 0 ]; then
  echo "OK: SD image verified (labels ${FAT_LABEL}/${ROOT_LABEL})"
fi
exit "$fail"
