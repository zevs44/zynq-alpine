#!/bin/sh
# verify_kernel.sh — verify the extracted kernel artifacts (BL-001, BL-015).
#
# Usage: scripts/verify_kernel.sh [project_root]
# One input, one exit code: 0 — artifacts are valid, 1 — finding.
#
# The stock kernel is used for SD boot: the FAT boot partition (FAT_SECTORS
# in image.env) is the limit.
# The NAND kernel partition is 10 MiB; the stock image exceeds it, so NAND
# needs compression or a smaller kernel — reported, not failed (BL-002).
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
DIR="$ROOT/${KERNEL_STOCK_DIR}"
VMLINUZ="$DIR/${KERNEL_VMLINUZ_NAME}"
MODULES="$DIR/${KERNEL_MODULES_ARCHIVE}"
RELEASE="$DIR/${KERNEL_RELEASE_ARTIFACT}"
DTB="$DIR/${DTS_DTB_NAME}"
FAT_BYTES=$((FAT_SECTORS * SECTOR_SIZE))
NAND_BYTES="$NAND_KERNEL_PARTITION_SIZE"

fail=0

for file in "$VMLINUZ" "$MODULES" "$RELEASE" "$DTB"; do
  if [ ! -f "$file" ]; then
    echo "ERROR: missing ${file}"
    fail=1
  fi
done

if [ -f "$VMLINUZ" ]; then
  size="$(wc -c < "$VMLINUZ")"
  echo "${KERNEL_VMLINUZ_NAME}: ${size} bytes"
  if [ "$size" -ge "$FAT_BYTES" ]; then
    echo "ERROR: kernel does not fit the FAT boot partition (${FAT_BYTES} bytes)"
    fail=1
  elif [ "$size" -ge "$NAND_BYTES" ]; then
    echo "NOTE: kernel exceeds the NAND kernel partition (${NAND_BYTES} bytes); NAND needs compression or a smaller kernel"
  fi
fi

if [ -f "$RELEASE" ]; then
  release="$(cat "$RELEASE")"
  if [ "$release" != "$KERNEL_RELEASE" ]; then
    echo "ERROR: kernel release ${release}, expected ${KERNEL_RELEASE}"
    fail=1
  fi
fi

if [ -f "$MODULES" ]; then
  listing="$(tar -tzf "$MODULES")"
  for module in $KERNEL_VERIFY_MODULES; do
    case "$listing" in
      *"/${module}.ko"*) ;;
      *)
        echo "ERROR: module not present: ${module}"
        fail=1
        ;;
    esac
  done
fi

if [ "$fail" -eq 0 ]; then
  echo "OK: kernel artifacts verified"
fi
exit "$fail"
