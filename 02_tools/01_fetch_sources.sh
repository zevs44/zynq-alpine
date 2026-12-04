#!/bin/sh
# 01_fetch_sources.sh — download pinned Alpine inputs and verify checksums.
#
# Usage: 02_tools/01_fetch_sources.sh [output_dir]
# Default output: 04_upstream_ro/alpine/
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

ALPINE_VERSION="3.25.0"
ALPINE_BRANCH="v3.25"
MINIROOTFS="alpine-minirootfs-${ALPINE_VERSION}-armv7.tar.gz"
BASE_URL="https://dl-cdn.alpinelinux.org/alpine/${ALPINE_BRANCH}/releases/armv7"
EXPECTED_SHA256="0bfc1d72e51e9549422457c6af82d9372bf9eb843da3750a81b74af71b05cc8f"

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
OUT_DIR="${1:-${SCRIPT_DIR}/../04_upstream_ro/alpine}"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

mkdir -p "$OUT_DIR"

TARGET="${OUT_DIR}/${MINIROOTFS}"

if [ -f "$TARGET" ]; then
  echo "already present: ${MINIROOTFS}"
else
  echo "downloading: ${MINIROOTFS}"
  curl -fsSL --retry 3 -o "${TARGET}.part" "${BASE_URL}/${MINIROOTFS}" || die "download failed"
  mv "${TARGET}.part" "$TARGET"
fi

echo "${EXPECTED_SHA256}  ${MINIROOTFS}" > "${TARGET}.sha256"

ACTUAL_SHA256=$(sha256sum "$TARGET" | cut -d ' ' -f 1)
if [ "$ACTUAL_SHA256" != "$EXPECTED_SHA256" ]; then
  echo "expected: ${EXPECTED_SHA256}" >&2
  echo "actual:   ${ACTUAL_SHA256}" >&2
  die "checksum mismatch for ${MINIROOTFS}"
fi

echo "OK: ${MINIROOTFS} (sha256 ${ACTUAL_SHA256})"
