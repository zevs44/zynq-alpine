#!/bin/sh
# 05_qemu_smoke.sh — boot the kernel and DTB under qemu (W-15, W-16).
#
# Usage: 02_tools/05_qemu_smoke.sh [project_root]
# One input, one exit code: 0 — the kernel reached userspace, 1 — finding.
#
# The check builds a minimal initramfs with static busybox and boots
# qemu-system-arm. It does not test the bootloader, NAND or Ethernet.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"
# shellcheck source=03_kernel.env
. "$SCRIPT_DIR/03_kernel.env"
# shellcheck source=05_qemu.env
. "$SCRIPT_DIR/05_qemu.env"

ROOT="${1:-.}"
ART="$ROOT/05_images/kernel"
WORK="$ROOT/tmp/qemu"
ROOTFS="$WORK/rootfs"
LOG="$ROOT/05_images/qemu/qemu-smoke.log"
KERNEL="$ART/vmlinuz-lts"
DTB="$ART/${DTS_PROJECT_NAME}.dtb"

die() {
  echo "ERROR: $*" >&2
  exit 1
}

mkdir -p "$WORK" "$ROOT/05_images/qemu"

APK="$WORK/$BUSYBOX_FILE"
if [ ! -f "$APK" ]; then
  curl -fsSL --retry 3 -o "$APK" "$BUSYBOX_URL" || die "download failed: $BUSYBOX_URL"
fi
actual="$(sha256sum "$APK" | cut -d ' ' -f 1)"
[ "$actual" = "$BUSYBOX_SHA256" ] || die "busybox checksum mismatch"

rm -rf "$WORK/bb" "$ROOTFS"
mkdir -p "$WORK/bb" "$ROOTFS/bin" "$ROOTFS/dev" "$ROOTFS/proc" "$ROOTFS/sys" "$ROOTFS/tmp"
tar -xzf "$APK" -C "$WORK/bb" --warning=no-unknown-keyword 2>/dev/null \
  || tar -xzf "$APK" -C "$WORK/bb"

cp "$WORK/bb/bin/busybox.static" "$ROOTFS/bin/busybox"
chmod +x "$ROOTFS/bin/busybox"
for applet in sh mount cat echo poweroff sleep uname dmesg; do
  ln -s busybox "$ROOTFS/bin/$applet"
done

cat > "$ROOTFS/init" <<'EOF'
#!/bin/sh
mount -t proc proc /proc
mount -t sysfs sysfs /sys
mount -t devtmpfs devtmpfs /dev 2>/dev/null || true
echo "QEMU-SMOKE: kernel booted"
cat /proc/version
poweroff -f
EOF
chmod +x "$ROOTFS/init"

( cd "$ROOTFS" && find . -print | cpio -o -H newc ) 2>/dev/null | gzip -9 > "$WORK/initramfs.gz"

# qemu memory is smaller than the board; adjust only the qemu copy of the DTB.
sed 's/reg = <0x0 0x40000000>;/reg = <0x0 0x20000000>;/' \
  "$ROOT/05_images/dts/${DTS_PROJECT_NAME}.dts" > "$WORK/qemu_${DTS_PROJECT_NAME}.dts"
dtc -I dts -O dtb -o "$WORK/qemu_${DTS_PROJECT_NAME}.dtb" "$WORK/qemu_${DTS_PROJECT_NAME}.dts"

set +e
timeout "$QEMU_TIMEOUT" qemu-system-arm \
  -M "$QEMU_MACHINE" -m "$QEMU_MEMORY_MB" \
  -kernel "$KERNEL" -dtb "$WORK/qemu_${DTS_PROJECT_NAME}.dtb" \
  -initrd "$WORK/initramfs.gz" \
  -append "console=ttyPS0,115200 earlycon rdinit=/init" \
  -display none -serial stdio -monitor none -no-reboot > "$LOG" 2>&1
status=$?
set -e

if grep -q "QEMU-SMOKE: kernel booted" "$LOG"; then
  echo "OK: kernel reached userspace under ${QEMU_MACHINE}"
  exit 0
fi

echo "ERROR: qemu smoke failed (exit ${status})"
tail -40 "$LOG"
exit 1
