#!/bin/sh
# 03_prepare_kernel.sh — extract the pinned Alpine kernel package.
#
# Usage: 02_tools/03_prepare_kernel.sh [project_root]
#
# The official armv7 linux-lts package is used as is; the board DTB is built
# separately by 02_prepare_dts.mjs, so no kernel compilation is needed.
# Pinned values live in 01_sources.env and 03_kernel.env (W-76).
# Outputs: 05_images/kernel/.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"
# shellcheck source=03_kernel.env
. "$SCRIPT_DIR/03_kernel.env"

ROOT="${1:-.}"
WORK="$ROOT/tmp/build/stock-kernel"
ART="$ROOT/05_images/kernel"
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

release="$(cat "$EXTRACT/usr/share/kernel/lts/kernel.release")"
if [ "$release" != "$KERNEL_RELEASE" ]; then
  die "kernel release mismatch: ${release}, expected ${KERNEL_RELEASE}"
fi

cp "$EXTRACT/boot/vmlinuz-lts" "$ART/vmlinuz-lts"
cp "$ROOT/05_images/dts/${DTS_PROJECT_NAME}.dtb" "$ART/${DTS_PROJECT_NAME}.dtb"
if [ -f "$EXTRACT/boot/dtbs-lts/zynq-zed.dtb" ]; then
  cp "$EXTRACT/boot/dtbs-lts/zynq-zed.dtb" "$ART/zynq_zed.dtb"
fi
cp "$EXTRACT/usr/share/kernel/lts/kernel.release" "$ART/kernel.release"
tar -C "$EXTRACT/lib/modules" -czf "$ART/modules.tar.gz" .

echo "OK: ${KERNEL_PACKAGE_FILE} extracted"
echo "kernel release: ${release}"
