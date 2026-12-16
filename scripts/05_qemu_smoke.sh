#!/bin/sh
# 05_qemu_smoke.sh — run the Alpine armv7 userspace under qemu-user (BL-001, BL-002).
#
# Usage: scripts/05_qemu_smoke.sh [project_root]
# One input, one exit code: 0 — userspace starts, 1 — finding.
#
# The check unpacks the pinned Alpine minirootfs and runs shell, busybox and apk
# through qemu-arm-static in a chroot. It does not boot the kernel and does not
# test the bootloader, NAND or Ethernet — those are checked on the board.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
WORK="$ROOT/tmp/qemu"
LOG="$ROOT/build/qemu/qemu-smoke.log"
MINIROOTFS="$ROOT/sources_ro/alpine/${ALPINE_MINIROOTFS}"
BUILT_ROOTFS="$ROOT/build/rootfs"
ROOTFS="$WORK/rootfs"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# В chroot нет glibc хоста: динамический qemu-arm падает с ENOENT.
# Нужен статический бинарь из пакета qemu-user-static.
# Без binfmt_misc на хосте qemu-user перезапускает себя через /proc/self/exe
# внутри chroot и не находит его; тогда используется proot с примонтированными
# /dev, /proc и /sys (см. 06_build_rootfs.sh).
QEMU_BIN=$(command -v qemu-arm-static 2>/dev/null || command -v qemu-arm 2>/dev/null || true)
[ -n "$QEMU_BIN" ] || die "qemu-arm-static is missing (install qemu-user-static)"
PROOT_BIN=$(command -v proot 2>/dev/null || true)

mkdir -p "$ROOT/build/qemu"

if [ -d "$BUILT_ROOTFS" ]; then
  ROOTFS="$BUILT_ROOTFS"
  [ -f "$ROOTFS/boot/initramfs-lts" ] || die "missing initramfs in ${ROOTFS}"
  find "$ROOTFS/lib/modules" -name "sdhci-of-arasan.ko*" | grep -q . \
    || die "missing sdhci-of-arasan module in ${ROOTFS}"
else
  if [ ! -f "$MINIROOTFS" ]; then
    sh "$SCRIPT_DIR/01_fetch_sources.sh" "$ROOT/sources_ro/alpine"
  fi
  rm -rf "$ROOTFS"
  mkdir -p "$ROOTFS"
  tar -xzf "$MINIROOTFS" -C "$ROOTFS"
fi

ROOTFS_ABS=$(CDPATH='' cd -- "$ROOTFS" && pwd)

run_guest() {
  if [ -n "$PROOT_BIN" ]; then
    sudo env PROOT=1 QEMU="$QEMU_BIN" "$PROOT_BIN" -0 -r "$ROOTFS_ABS" -q "$QEMU_BIN" \
      -b /dev -b /proc -b /sys -w / /bin/sh -c \
      'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin; exec "$@"' sh "$@"
  else
    sudo chroot "$ROOTFS_ABS" /usr/bin/qemu-arm "$@"
  fi
}

cp "$QEMU_BIN" "$ROOTFS_ABS/usr/bin/qemu-arm"

set +e
# shellcheck disable=SC2024 # the log file is written by the current user
run_guest /bin/sh -c \
  'echo "QEMU-SMOKE: userspace booted"; /bin/busybox | head -n 1; apk --version' \
  > "$LOG" 2>&1
status=$?
set -e

if grep -q "QEMU-SMOKE: userspace booted" "$LOG"; then
  :
else
  echo "ERROR: qemu-user smoke failed (exit ${status})"
  cat "$LOG"
  exit 1
fi

DIAG_LOG="$ROOT/build/qemu/board-diag-qemu.log"
set +e
# shellcheck disable=SC2024 # the log file is written by the current user
run_guest /bin/sh /myscripts/run_diag_boot.sh \
  --qemu --no-network > "$DIAG_LOG" 2>&1
diag_status=$?
set -e

if [ "$diag_status" -ne 0 ] || ! grep -q "RESULT: PASS" "$DIAG_LOG"; then # reads the diagnostic log, is not a diagnostic itself
  echo "ERROR: /myscripts/run_diag_boot.sh failed in qemu mode (exit ${diag_status})"
  cat "$DIAG_LOG"
  exit 1
fi

echo "OK: Alpine ${ALPINE_VERSION} ${TARGET_ARCH} userspace starts under qemu-user"
echo "OK: /myscripts/run_diag_boot.sh passed in qemu mode"
echo "NOTE: kernel, bootloader, NAND and Ethernet are checked on the board"
exit 0
