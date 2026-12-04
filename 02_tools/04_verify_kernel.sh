#!/bin/sh
# 04_verify_kernel.sh — verify the extracted kernel artifacts (W-15, W-77).
#
# Usage: 02_tools/04_verify_kernel.sh [project_root]
# One input, one exit code: 0 — artifacts are valid, 1 — finding.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"
# shellcheck source=03_kernel.env
. "$SCRIPT_DIR/03_kernel.env"

ROOT="${1:-.}"
DIR="$ROOT/05_images/kernel"
VMLINUZ="$DIR/vmlinuz-lts"
MODULES="$DIR/modules.tar.gz"
RELEASE="$DIR/kernel.release"
DTB="$DIR/${DTS_PROJECT_NAME}.dtb"

fail=0

for file in "$VMLINUZ" "$MODULES" "$RELEASE" "$DTB"; do
  if [ ! -f "$file" ]; then
    echo "ERROR: missing ${file}"
    fail=1
  fi
done

if [ -f "$VMLINUZ" ]; then
  size="$(wc -c < "$VMLINUZ")"
  echo "vmlinuz-lts: ${size} bytes"
  if [ "$size" -ge 10485760 ]; then
    echo "ERROR: kernel does not fit the 10 MiB NAND partition"
    fail=1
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
  for module in macb sdhci-of-arasan ubi ubifs; do
    if ! printf '%s\n' "$listing" | grep -q "/${module}.ko"; then
      echo "ERROR: module not present: ${module}"
      fail=1
    fi
  done
fi

if [ "$fail" -eq 0 ]; then
  echo "OK: kernel artifacts verified"
fi
exit "$fail"
