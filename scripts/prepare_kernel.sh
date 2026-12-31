#!/bin/sh
# prepare_kernel.sh — extract the pinned Alpine kernel package.
#
# Usage: scripts/prepare_kernel.sh [project_root]
#
# The official armv7 linux-lts package is used as is; the board DTB is built
# separately by prepare_dts.mjs, so no kernel compilation is needed.
# Pinned values live in sources.env and kernel.env (BL-014).
# Outputs: build/kernel/.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
WORK="$ROOT/tmp/build/stock-kernel"
ART="$ROOT/${KERNEL_STOCK_DIR}"
APK="$WORK/$KERNEL_PACKAGE_FILE"
EXTRACT="$WORK/extract"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

mkdir -p "$WORK" "$ART"

if [ ! -f "$APK" ]; then
  echo "downloading: ${KERNEL_PACKAGE_FILE}"
  curl -fsSL --retry 3 -o "${APK}.part" "$KERNEL_PACKAGE_URL" || die "download failed"
  mv "${APK}.part" "$APK"
fi

actual="$(sha256sum "$APK" | cut -d ' ' -f 1)"
if [ "$actual" != "$KERNEL_PACKAGE_SHA256" ]; then
  echo "expected: ${KERNEL_PACKAGE_SHA256}" >&2
  echo "actual:   ${actual}" >&2
  die "checksum mismatch: ${KERNEL_PACKAGE_FILE}"
fi

rm -rf "$EXTRACT"
mkdir -p "$EXTRACT"
tar -xzf "$APK" -C "$EXTRACT" --warning=no-unknown-keyword 2>/dev/null \
  || tar -xzf "$APK" -C "$EXTRACT"

release="$(cat "$EXTRACT/${KERNEL_RELEASE_FILE}")"
if [ "$release" != "$KERNEL_RELEASE" ]; then
  die "kernel release mismatch: ${release}, expected ${KERNEL_RELEASE}"
fi

cp "$EXTRACT/${KERNEL_VMLINUZ_PACKAGE_PATH}" "$ART/${KERNEL_VMLINUZ_NAME}"
cp "$ROOT/${DTS_DTB_PATH}" "$ART/${DTS_DTB_NAME}"
cp "$EXTRACT/${KERNEL_RELEASE_FILE}" "$ART/${KERNEL_RELEASE_ARTIFACT}"
tar -C "$EXTRACT/lib/modules" -czf "$ART/${KERNEL_MODULES_ARCHIVE}" .

echo "OK: ${KERNEL_PACKAGE_FILE} extracted"
echo "kernel release: ${release}"
