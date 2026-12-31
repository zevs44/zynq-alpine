#!/bin/sh
# qemu_kernel_smoke.sh — launch the built kernel in qemu-system-arm (BL-018).
#
# Usage: scripts/qemu_kernel_smoke.sh <kernel-dir> [log]
#   <kernel-dir> holds zImage and ${DTS_PROJECT_NAME}.dtb.
#   [log] defaults to tmp/qemu-kernel.log.
#
# The board console is ttyPS0 = UART1 at 0xe0001000, so UART1 is wired
# to stdio; UART0 stays unused. The board device tree describes 1 GiB of RAM,
# so the machine is started with the same size.
# Names, console and the qemu machine come from scripts/env.sh (BL-014).
#
# The check confirms that the kernel starts. FPGA, NAND, Ethernet and the
# real board are not checked here (BL-002); the board run covers them.
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

DIR="${1:?usage: qemu_kernel_smoke.sh <kernel-dir> [log]}"
LOG="${2:-$QEMU_KERNEL_LOG}"
DTB_NAME="${DTS_DTB_NAME}"

[ -f "$DIR/${KERNEL_IMAGE_NAME}" ] || { echo "ERROR: $DIR/${KERNEL_IMAGE_NAME} is missing" >&2; exit 1; }
[ -f "$DIR/$DTB_NAME" ] || { echo "ERROR: $DIR/$DTB_NAME is missing" >&2; exit 1; }

mkdir -p "$(dirname -- "$LOG")"

set +e
timeout "$QEMU_KERNEL_TIMEOUT" qemu-system-arm -M "$QEMU_SYSTEM_ARM_MACHINE" -m "$QEMU_KERNEL_MEMORY" \
  -kernel "$DIR/${KERNEL_IMAGE_NAME}" -dtb "$DIR/$DTB_NAME" \
  -append "console=${ROOTFS_CONSOLE_TTY},${ROOTFS_CONSOLE_BAUD}" \
  -display none -serial null -serial stdio -monitor none -no-reboot \
  > "$LOG" 2>&1
set -e

cat "$LOG"
# The expected end of this smoke is a VFS root-mount panic: no rootfs is
# attached. The kernel must print its version line first, and any other panic
# means the kernel failed before init.
release=""
if [ -f "$DIR/${KERNEL_RELEASE_ARTIFACT}" ]; then
  release="$(cat "$DIR/${KERNEL_RELEASE_ARTIFACT}")"
fi
if [ -n "$release" ]; then
  grep -q "Linux version ${release}" "$LOG" \
    || { echo "ERROR: qemu did not reach the kernel (expected Linux version ${release})" >&2; exit 1; }
else
  grep -q "Booting Linux" "$LOG" \
    || { echo "ERROR: qemu did not start the kernel" >&2; exit 1; }
fi

if grep -q "Kernel panic" "$LOG"; then
  grep -q "Kernel panic - not syncing: VFS: Unable to mount root fs" "$LOG" \
    || { echo "ERROR: unexpected kernel panic before init" >&2; exit 1; }
  echo "NOTE: root mount panics as expected: no rootfs is attached in this smoke"
fi

echo "OK: kernel starts in qemu-system-arm; board peripherals are not checked"
