#!/bin/sh
# 01_fetch_sources.sh — download pinned Alpine inputs and verify checksums.
#
# Usage: 02_tools/01_fetch_sources.sh [output_dir]
# Default output: 04_upstream_ro/alpine/
#
# Versions, URLs and checksums live in 01_sources.env (BL-014).
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

OUT_DIR="${1:-${SCRIPT_DIR}/../04_upstream_ro/alpine}"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

mkdir -p "$OUT_DIR"

TARGET="${OUT_DIR}/${ALPINE_MINIROOTFS}"

if [ -f "$TARGET" ]; then
  echo "already present: ${ALPINE_MINIROOTFS}"
else
  echo "downloading: ${ALPINE_MINIROOTFS}"
  curl -fsSL --retry 3 -o "${TARGET}.part" "${ALPINE_BASE_URL}/${ALPINE_MINIROOTFS}" \
    || die "download failed"
  mv "${TARGET}.part" "$TARGET"
fi

echo "${ALPINE_MINIROOTFS_SHA256}  ${ALPINE_MINIROOTFS}" > "${TARGET}.sha256"

ACTUAL_SHA256=$(sha256sum "$TARGET" | cut -d ' ' -f 1)
if [ "$ACTUAL_SHA256" != "$ALPINE_MINIROOTFS_SHA256" ]; then
  echo "expected: ${ALPINE_MINIROOTFS_SHA256}" >&2
  echo "actual:   ${ACTUAL_SHA256}" >&2
  die "checksum mismatch for ${ALPINE_MINIROOTFS}"
fi

echo "OK: ${ALPINE_MINIROOTFS} (sha256 ${ACTUAL_SHA256})"
