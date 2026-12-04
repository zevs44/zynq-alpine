#!/bin/sh
# 05_qemu_smoke.sh — run the Alpine armv7 userspace under qemu-user (W-15, W-16).
#
# Usage: 02_tools/05_qemu_smoke.sh [project_root]
# One input, one exit code: 0 — userspace starts, 1 — finding.
#
# The check unpacks the pinned Alpine minirootfs and runs shell, busybox and apk
# through qemu-arm-static in a chroot. It does not boot the kernel and does not
# test the bootloader, NAND or Ethernet — those are checked on the board.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"

ROOT="${1:-.}"
WORK="$ROOT/tmp/qemu"
LOG="$ROOT/05_images/qemu/qemu-smoke.log"
MINIROOTFS="$ROOT/04_upstream_ro/alpine/${ALPINE_MINIROOTFS}"
BUILT_ROOTFS="$ROOT/05_images/rootfs"
ROOTFS="$WORK/rootfs"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

QEMU_BIN=$(command -v qemu-arm-static 2>/dev/null || command -v qemu-arm 2>/dev/null || true)
[ -n "$QEMU_BIN" ] || die "qemu-arm is missing"

mkdir -p "$ROOT/05_images/qemu"

if [ -d "$BUILT_ROOTFS" ]; then
  ROOTFS="$BUILT_ROOTFS"
  [ -f "$ROOTFS/boot/initramfs-lts" ] || die "missing initramfs in ${ROOTFS}"
  find "$ROOTFS/lib/modules" -name "sdhci-of-arasan.ko*" | grep -q . \
    || die "missing sdhci-of-arasan module in ${ROOTFS}"
else
  if [ ! -f "$MINIROOTFS" ]; then
    sh "$SCRIPT_DIR/01_fetch_sources.sh" "$ROOT/04_upstream_ro/alpine"
  fi
  rm -rf "$ROOTFS"
  mkdir -p "$ROOTFS"
  tar -xzf "$MINIROOTFS" -C "$ROOTFS"
fi

cp "$QEMU_BIN" "$ROOTFS/usr/bin/qemu-arm"

set +e
# shellcheck disable=SC2024 # the log file is written by the current user
sudo chroot "$ROOTFS" /usr/bin/qemu-arm /bin/sh -c \
  'echo "QEMU-SMOKE: userspace booted"; /bin/busybox | head -n 1; apk --version' \
  > "$LOG" 2>&1
status=$?
set -e

if grep -q "QEMU-SMOKE: userspace booted" "$LOG"; then
  echo "OK: Alpine ${ALPINE_VERSION} ${TARGET_ARCH} userspace starts under qemu-user"
  echo "NOTE: kernel, bootloader, NAND and Ethernet are checked on the board"
  exit 0
fi

echo "ERROR: qemu-user smoke failed (exit ${status})"
cat "$LOG"
exit 1
