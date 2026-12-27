#!/bin/sh
# verify_dtb.sh — verify the board DTB structure (BL-001, BL-015).
#
# Usage: scripts/verify_dtb.sh <dtb>
# One input, one exit code: 0 — structure is valid, 1 — finding.
# Required and forbidden entries come from scripts/dts.env (BL-014).
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

DTB="${1:-}"
if [ -z "$DTB" ]; then
  echo "usage: $0 <dtb>" >&2
  exit 2
fi

TMP="${TMPDIR:-/tmp}/dtb-check.$$.dts"
trap 'rm -f "$TMP"' EXIT

dtc -I dtb -O dts "$DTB" > "$TMP"

fail=0
for forbidden in $DTS_VERIFY_FORBIDDEN; do
  if grep -q "$forbidden" "$TMP"; then
    echo "ERROR: forbidden entry remains: ${forbidden}"
    fail=1
  fi
done
for required in $DTS_VERIFY_REQUIRED; do
  if ! grep -q "$required" "$TMP"; then
    echo "ERROR: required entry missing: ${required}"
    fail=1
  fi
done

if [ "$fail" -eq 0 ]; then
  echo "OK: DTB structure verified"
fi
exit "$fail"
