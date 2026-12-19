#!/bin/sh
# build_rootfs.sh — build the Alpine armv7 root filesystem (runs in armv7 Alpine).
#
# Usage (inside the armv7 container): scripts/build_rootfs.sh [project_root]
# Inputs: sources_ro/alpine minirootfs and build/kernel modules.
# Output: build/rootfs with packages, services and initramfs.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
MINIROOTFS="$ROOT/sources_ro/alpine/${ALPINE_MINIROOTFS}"
ROOTFS="$ROOT/build/rootfs"
ROOTFS_ABS=""
QEMU="${QEMU:-}"
QEMU_IN_ROOT=""

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# Transient mirror errors ("Host is unreachable") must not fail the build.
retry_cmd() {
  attempts=3
  n=1
  while [ "$n" -le "$attempts" ]; do
    if "$@"; then
      return 0
    fi
    if [ "$n" -eq "$attempts" ]; then
      return 1
    fi
    echo "command failed (attempt ${n}/${attempts}); retrying"
    n=$((n + 1))
    sleep 5
  done
}

[ -f "$MINIROOTFS" ] || die "missing ${MINIROOTFS}"
[ -d "$ROOT/build/kernel" ] || die "missing build/kernel"

rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar -xzf "$MINIROOTFS" -C "$ROOTFS"
ROOTFS_ABS="$(cd "$ROOTFS" && pwd)"

# AL-002/AL-003: repositories come from the project file, same branch.
cp "$SCRIPT_DIR/apk_repositories.txt" "$ROOTFS/etc/apk/repositories"

if [ -n "$QEMU" ] && [ -z "${PROOT:-}" ]; then
  [ -x "$QEMU" ] || die "QEMU interpreter is missing: ${QEMU}"
  QEMU_IN_ROOT="/usr/bin/$(basename "$QEMU")"
  cp "$QEMU" "$ROOTFS$QEMU_IN_ROOT"
  chmod 0755 "$ROOTFS$QEMU_IN_ROOT"
fi

run_chroot() {
  if [ -n "${PROOT:-}" ]; then
    proot -0 -r "$ROOTFS_ABS" -q "$QEMU" -b /dev -b /proc -b /sys -w / \
      /bin/sh -c 'PATH=/usr/local/sbin:/usr/local/bin:/usr/sbin:/usr/bin:/sbin:/bin; exec "$@"' sh "$@"
  elif [ -n "$QEMU" ]; then
    chroot "$ROOTFS_ABS" "$QEMU_IN_ROOT" "$@"
  else
    chroot "$ROOTFS_ABS" "$@"
  fi
}

cp /etc/resolv.conf "$ROOTFS/etc/resolv.conf"

echo "updating apk index"
retry_cmd run_chroot /sbin/apk update --no-progress || die "apk update failed after retries"

echo "checking package availability"
for pkg in $ROOTFS_PACKAGES; do
  found="$(run_chroot /sbin/apk search -x "$pkg" 2>/dev/null || true)"
  if [ -z "$found" ]; then
    die "package $pkg is not available in the configured apk repositories"
  fi
done

echo "installing packages"
# shellcheck disable=SC2086
retry_cmd run_chroot /sbin/apk add --no-progress $ROOTFS_PACKAGES || die "apk add failed after retries"

echo "installing kernel modules"
mkdir -p "$ROOTFS/lib/modules" "$ROOTFS/usr/share/kernel/lts"
tar -C "$ROOTFS/lib/modules" -xzf "$ROOT/build/kernel/modules.tar.gz"
# BL-014: the archive is rooted either at lib/modules (official package) or at
# the install prefix (kernel build); flatten the latter to one layout.
if [ -d "$ROOTFS/lib/modules/lib/modules" ]; then
  mv "$ROOTFS/lib/modules/lib/modules"/* "$ROOTFS/lib/modules/"
  rmdir "$ROOTFS/lib/modules/lib/modules" "$ROOTFS/lib/modules/lib"
fi
cp "$ROOT/build/kernel/kernel.release" "$ROOTFS/usr/share/kernel/lts/kernel.release"
release="$(cat "$ROOT/build/kernel/kernel.release")"

echo "pruning kernel modules"
MOD_ROOT="$ROOTFS/lib/modules/$release/kernel"
KEEP="$ROOTFS/tmp/modules-keep"
mkdir -p "$KEEP"
for rel in $MODULE_KEEP_DIRS; do
  if [ -d "$MOD_ROOT/$rel" ]; then
    mkdir -p "$KEEP/$(dirname "$rel")"
    mv "$MOD_ROOT/$rel" "$KEEP/$rel"
  fi
done
for rel in $MODULE_KEEP_FILES; do
  if [ -f "$MOD_ROOT/$rel" ]; then
    mkdir -p "$KEEP/$(dirname "$rel")"
    mv "$MOD_ROOT/$rel" "$KEEP/$rel"
  fi
done
rm -rf "$MOD_ROOT"
mkdir -p "$(dirname "$MOD_ROOT")"
mv "$KEEP" "$MOD_ROOT"
run_chroot depmod -a "$release"
for mod in $MODULE_REQUIRED; do
  if ! find "$ROOTFS/lib/modules/$release" -name "$mod.ko*" | grep -q .; then
    die "module $mod is missing after pruning"
  fi
done
echo "kernel modules kept: $(find "$ROOTFS/lib/modules/$release" -name '*.ko*' | wc -l)"

echo "configuring the system"
printf '%s\n' "zynq-alpine" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/network/interfaces" <<'EOF'
auto lo
iface lo inet loopback

auto eth0
iface eth0 inet dhcp
EOF
cat > "$ROOTFS/etc/init.d/antminer-mac" <<'EOF'
#!/sbin/openrc-run
description="Stable locally administered MAC for eth0"
depend() {
  need modules root
  before networking
}
start() {
  if [ ! -s /etc/antminer-mac ]; then
    rnd="$(head -c 32 /dev/urandom | md5sum | cut -c1-10)"
    mac="02:$(echo "$rnd" | sed 's/../&:/g; s/:$//')"
    echo "$mac" > /etc/antminer-mac
  fi
  mac="$(cat /etc/antminer-mac)"
  ip link set dev eth0 down 2>/dev/null || true
  ip link set dev eth0 address "$mac"
  ebegin "Setting eth0 MAC ${mac}"
  eend $?
}
EOF
chmod 0755 "$ROOTFS/etc/init.d/antminer-mac"
# default runlevel starts after boot: the root filesystem is read/write again.
run_chroot rc-update add antminer-mac default
if ! grep -q "ttyPS0" "$ROOTFS/etc/inittab"; then
  echo "ttyPS0::respawn:/sbin/getty -L ttyPS0 115200 vt100" >> "$ROOTFS/etc/inittab"
fi
printf '%s\n' macb af_packet > "$ROOTFS/etc/modules"
if [ -x "$ROOTFS/etc/init.d/modules" ]; then
  run_chroot rc-update add modules boot
fi
# OpenRC 0.64 (Alpine 3.25) no longer ships the 'dev' service, but
# hwdrivers still needs it. devtmpfs is already mounted; provide the name.
if [ ! -e "$ROOTFS/etc/init.d/dev" ]; then
  cat > "$ROOTFS/etc/init.d/dev" <<'EOF'
#!/sbin/openrc-run
description="Device nodes (compatibility service)"
depend() {
  provide dev
}
start() {
  :
}
EOF
  chmod 0755 "$ROOTFS/etc/init.d/dev"
fi
run_chroot rc-update add dev sysinit
# Без initramfs (загрузка из NAND) OpenRC не монтирует /sys и псевдофайловые
# системы: без них не работают /proc/device-tree, lsmod, ubinfo и pty для SSH
# (журнал 27b40f5). Служба монтирует недостающее и идемпотентна.
cat > "$ROOTFS/etc/init.d/pseudofs" <<'EOF'
#!/sbin/openrc-run
description="Pseudo filesystems for initramfs-less boot"
depend() {
  before boot
}
start() {
  grep -qs " /sys " /proc/mounts || mount -t sysfs sysfs /sys || return 1
  mkdir -p /dev/pts /dev/shm
  grep -qs " /dev/pts " /proc/mounts || mount -t devpts devpts /dev/pts || return 1
  grep -qs " /dev/shm " /proc/mounts || mount -t tmpfs -o mode=1777,nosuid,nodev shm /dev/shm || return 1
}
EOF
chmod 0755 "$ROOTFS/etc/init.d/pseudofs"
run_chroot rc-update add pseudofs sysinit
# Root console login is checked against /etc/securetty; ttyPS0 is not listed.
if [ -f "$ROOTFS/etc/securetty" ]; then
  grep -qx "ttyPS0" "$ROOTFS/etc/securetty" || echo "ttyPS0" >> "$ROOTFS/etc/securetty"
else
  printf '%s\n' "ttyPS0" > "$ROOTFS/etc/securetty"
fi

# Test account: alpine / alpine.
if ! grep -q '^alpine:' "$ROOTFS/etc/passwd"; then
  run_chroot adduser -D -s /bin/sh alpine
fi

# The minirootfs ships root locked. Set explicit SHA-512 hashes for both
# accounts; plain chpasswd produced a hash the login rejected.
if command -v apk >/dev/null 2>&1; then apk add --no-cache openssl >/dev/null; fi
root_hash="$(openssl passwd -6 alpine)"
if ! printf 'root:%s\nalpine:%s\n' "$root_hash" "$root_hash" | run_chroot chpasswd -e; then
  for user in root alpine; do
    awk -v u="$user" -v h="$root_hash" \
      'BEGIN { FS=OFS=":" } $1 == u { $2 = h } { print }' \
      "$ROOTFS/etc/shadow" > "$ROOTFS/etc/shadow.new"
    mv "$ROOTFS/etc/shadow.new" "$ROOTFS/etc/shadow"
  done
fi
run_chroot rc-update add networking default
run_chroot rc-update add dropbear default

# Time: Europe/Moscow (MSK-3), NTP servers set explicitly, no DHCP time.
ln -sf /usr/share/zoneinfo/Europe/Moscow "$ROOTFS/etc/localtime"
printf '%s\n' "Europe/Moscow" > "$ROOTFS/etc/timezone"
mkdir -p "$ROOTFS/etc/chrony"
cat > "$ROOTFS/etc/chrony/chrony.conf" <<'EOF'
# NTP servers are set explicitly; DHCP-provided time servers are not used.
server 0.ru.pool.ntp.org iburst
server 1.ru.pool.ntp.org iburst
server 0.europe.pool.ntp.org iburst
driftfile /var/lib/chrony/drift
makestep 1.0 3
EOF
run_chroot rc-update add chronyd default

echo "installing board diagnostics"
mkdir -p "$ROOTFS/myscripts"
cp "$SCRIPT_DIR/run_diag.sh" "$ROOTFS/myscripts/run_diag_boot.sh"
# LX-001/LX-002: /myscripts and its scripts are world-writable.
chmod 0777 "$ROOTFS/myscripts"
chmod 0777 "$ROOTFS/myscripts/run_diag_boot.sh"

echo "installing the NAND installer"
mkdir -p "$ROOTFS/usr/sbin"
cp "$SCRIPT_DIR/nand_install.sh" "$ROOTFS/usr/sbin/nand_install"
chmod 0755 "$ROOTFS/usr/sbin/nand_install"

echo "installing shell and editor settings"
mkdir -p "$ROOTFS/etc/profile.d"
cp "$SCRIPT_DIR/overlay/etc/nanorc" "$ROOTFS/etc/nanorc"
cp "$SCRIPT_DIR/overlay/etc/profile.d/prof.sh" "$ROOTFS/etc/profile.d/prof.sh"
chmod 0644 "$ROOTFS/etc/nanorc" "$ROOTFS/etc/profile.d/prof.sh"

echo "building initramfs"
mkdir -p "$ROOTFS/boot" "$ROOTFS/etc/mkinitfs"
# LX-006: UBI/UBIFS are needed to mount the NAND root, so the ubi feature
# is added when the kernel ships those modules (custom kernel). The official
# kernel used for the SD-only image has no NAND driver and keeps the short list.
features="base mmc ext4"
if [ -d "$ROOTFS/lib/modules/$release/kernel/drivers/mtd/ubi" ]; then
  features="$features ubi"
fi
printf 'features="%s"\n' "$features" > "$ROOTFS/etc/mkinitfs/mkinitfs.conf"
run_chroot mkinitfs -k "$release" -o /boot/initramfs-lts

[ -s "$ROOTFS/boot/initramfs-lts" ] || die "initramfs was not built"
rm -rf "$ROOTFS"/tmp/*
rm -rf "$ROOTFS"/var/cache/apk/*
rm -f "$ROOTFS"/var/log/apk.log
mkdir -p "$ROOTFS/tmp"
chmod 1777 "$ROOTFS/tmp"
chmod -R a+rX "$ROOTFS"
echo "OK: rootfs built, initramfs $(wc -c < "$ROOTFS/boot/initramfs-lts") bytes"
