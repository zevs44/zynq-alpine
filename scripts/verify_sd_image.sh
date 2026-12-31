#!/bin/sh
# verify_sd_image.sh — verify the SD image structure and labels (BL-001, BL-015).
#
# Usage: scripts/verify_sd_image.sh [project_root]
# One input, one exit code: 0 — image is valid, 1 — finding.
# Expected files, labels and limits come from scripts/env.sh (BL-014).
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
IMG="$ROOT/${SD_IMAGE_PATH}"
FIT="$ROOT/${FIT_PATH}"
FIT_NAND="$ROOT/${FIT_NAND_PATH}"
TMP="$ROOT/${TMP_DIR}/image-check"
FAT_OFFSET=$((FAT_START_SECTOR * SECTOR_SIZE))
EXT4_OFFSET=$((EXT4_START_SECTOR * SECTOR_SIZE))

fail=0

[ -f "$IMG" ] || { echo "ERROR: missing ${IMG}" >&2; exit 1; }
mkdir -p "$TMP"

if ! dumpimage -l "$FIT" > "$TMP/fit.txt" 2>&1; then
  echo "ERROR: FIT structure is invalid"
  fail=1
fi
for entry in $FIT_IMAGES; do
  if ! grep -q " ${entry}" "$TMP/fit.txt"; then
    echo "ERROR: FIT has no ${entry} image"
    fail=1
  fi
done

[ -f "$FIT_NAND" ] || { echo "ERROR: missing ${FIT_NAND}" >&2; exit 1; }
if ! dumpimage -l "$FIT_NAND" > "$TMP/fit_nand.txt" 2>&1; then
  echo "ERROR: NAND FIT structure is invalid"
  fail=1
fi
for entry in $FIT_NAND_IMAGES; do
  if ! grep -q " ${entry}" "$TMP/fit_nand.txt"; then
    echo "ERROR: NAND FIT has no ${entry} image"
    fail=1
  fi
done
if grep -q " ${FIT_NAND_FORBIDDEN}" "$TMP/fit_nand.txt"; then
  echo "ERROR: NAND FIT must not contain a ${FIT_NAND_FORBIDDEN}"
  fail=1
fi
fit_nand_size=$(wc -c < "$FIT_NAND")
if [ "$fit_nand_size" -gt "$NAND_KERNEL_PARTITION_SIZE" ]; then
  echo "ERROR: NAND FIT (${fit_nand_size} B) is larger than the kernel partition (${NAND_KERNEL_PARTITION_SIZE} B)"
  fail=1
fi

dd if="$IMG" of="$TMP/fat.img" bs="$SECTOR_SIZE" skip="$FAT_START_SECTOR" \
  count="$FAT_SECTORS" status=none
if ! fsck.fat -n "$TMP/fat.img" > "$TMP/fat.txt" 2>&1; then
  echo "ERROR: FAT filesystem check failed"
  cat "$TMP/fat.txt"
  fail=1
fi
for file in $FAT_CHECK_FILES; do
  if ! mdir -i "$TMP/fat.img" "::${file}" > /dev/null 2>&1; then
    echo "ERROR: missing ${file} on the FAT partition"
    fail=1
  fi
done
if ! mtype -i "$TMP/fat.img" "::${FAT_UENV_TARGET}" | grep -q "${FAT_UENV_ROOT}"; then
  echo "ERROR: ${FAT_UENV_TARGET} does not point to the SD root"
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
