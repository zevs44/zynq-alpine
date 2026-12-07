#!/bin/sh
# 02_verify_dtb.sh — verify the board DTB structure (BL-001, BL-015).
#
# Usage: 02_tools/02_verify_dtb.sh <dtb>
# One input, one exit code: 0 — structure is valid, 1 — finding.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

DTB="${1:-}"
if [ -z "$DTB" ]; then
  echo "usage: $0 <dtb>" >&2
  exit 2
fi

TMP="${TMPDIR:-/tmp}/dtb-check.$$.dts"
trap 'rm -f "$TMP"' EXIT

dtc -I dtb -O dts "$DTB" > "$TMP"

fail=0
for forbidden in amba_pl fpga-full serial1 serial9; do
  if grep -q "$forbidden" "$TMP"; then
    echo "ERROR: forbidden entry remains: ${forbidden}"
    fail=1
  fi
done
for required in ttyPS0 "nand@0" "ethernet@e000b000" "sdhci@e0100000" "watchdog@f8005000"; do
  if ! grep -q "$required" "$TMP"; then
    echo "ERROR: required entry missing: ${required}"
    fail=1
  fi
done

if [ "$fail" -eq 0 ]; then
  echo "OK: DTB structure verified"
fi
exit "$fail"
