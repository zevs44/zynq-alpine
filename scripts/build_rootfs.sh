#!/bin/sh
# build_rootfs.sh — build the Alpine armv7 root filesystem (runs in armv7 Alpine).
#
# Usage (inside the armv7 container): scripts/build_rootfs.sh [project_root]
# Inputs: sources_ro/alpine minirootfs and build/kernel modules.
# Output: build/rootfs with packages, services and initramfs.
#
# Names, paths and service settings come from scripts/env.sh (BL-014);
# the script keeps only the build procedure.
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
MINIROOTFS="$ROOT/${ALPINE_SOURCES_DIR}/${ALPINE_MINIROOTFS}"
ROOTFS="$ROOT/${ROOTFS_DIR}"
KERNEL_ART="$ROOT/${KERNEL_STOCK_DIR}"
ROOTFS_ABS=""
QEMU="${QEMU:-}"
QEMU_IN_ROOT=""

die() {
  echo "ERROR: $*" >&2
  exit 1
}

# BL-014: on-board scripts are templates; replace @NAME@ placeholders with the
# values loaded from scripts/*.env, so the image keeps standalone scripts.
render_script() {
  src="$1"
  dst="$2"
  work="$dst.render"
  cp "$src" "$work"
  for var in $(grep -o '@[A-Z][A-Z0-9_]*@' "$src" | sed 's/@//g' | sort -u); do
    eval "value=\${$var-}"
    [ -n "${value:-}" ] || die "template ${src}: empty or undefined ${var}"
    escaped="$(printf '%s' "$value" | sed -e 's/[\\&|]/\\&/g')"
    sed -e "s|@${var}@|${escaped}|g" "$work" > "$work.next"
    mv "$work.next" "$work"
  done
  if grep -q '@[A-Z][A-Z0-9_]*@' "$work"; then
    die "template ${src}: unresolved placeholders"
  fi
  mv "$work" "$dst"
}

# Transient mirror errors ("Host is unreachable") must not fail the build.
retry_cmd() {
  attempts="$BUILD_RETRY_ATTEMPTS"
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
    sleep "$BUILD_RETRY_DELAY"
  done
}

[ -f "$MINIROOTFS" ] || die "missing ${MINIROOTFS}"
[ -d "$KERNEL_ART" ] || die "missing ${KERNEL_STOCK_DIR}"

rm -rf "$ROOTFS"
mkdir -p "$ROOTFS"
tar -xzf "$MINIROOTFS" -C "$ROOTFS"
ROOTFS_ABS="$(cd "$ROOTFS" && pwd)"

# AL-002/AL-003: repositories are generated from sources.env (pinned branch).
: > "$ROOTFS/etc/apk/repositories"
for mirror in $ALPINE_REPO_MIRRORS; do
  printf '%s\n' "${mirror}/${ALPINE_BRANCH}/main" "${mirror}/${ALPINE_BRANCH}/community" \
    >> "$ROOTFS/etc/apk/repositories"
done

if [ -n "$QEMU" ] && [ -z "${PROOT:-}" ]; then
  [ -x "$QEMU" ] || die "QEMU interpreter is missing: ${QEMU}"
  QEMU_IN_ROOT="/usr/bin/$(basename "$QEMU")"
  cp "$QEMU" "$ROOTFS$QEMU_IN_ROOT"
  chmod 0755 "$ROOTFS$QEMU_IN_ROOT"
fi

run_chroot() {
  if [ -n "${PROOT:-}" ]; then
    proot -0 -r "$ROOTFS_ABS" -q "$QEMU" -b /dev -b /proc -b /sys -w / \
      /bin/sh -c "PATH=${ROOTFS_GUEST_PATH}; exec \"\$@\"" sh "$@"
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
mkdir -p "$ROOTFS/lib/modules" "$ROOTFS/${KERNEL_MODULE_DIR}"
tar -C "$ROOTFS/lib/modules" -xzf "$KERNEL_ART/${KERNEL_MODULES_ARCHIVE}"
# BL-014: the archive is rooted either at lib/modules (official package) or at
# the install prefix (kernel build); flatten the latter to one layout.
if [ -d "$ROOTFS/lib/modules/lib/modules" ]; then
  mv "$ROOTFS/lib/modules/lib/modules"/* "$ROOTFS/lib/modules/"
  rmdir "$ROOTFS/lib/modules/lib/modules" "$ROOTFS/lib/modules/lib"
fi
cp "$KERNEL_ART/${KERNEL_RELEASE_ARTIFACT}" "$ROOTFS/${KERNEL_RELEASE_FILE}"
release="$(cat "$KERNEL_ART/${KERNEL_RELEASE_ARTIFACT}")"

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
printf '%s\n' "$ROOTFS_HOSTNAME" > "$ROOTFS/etc/hostname"
cat > "$ROOTFS/etc/network/interfaces" <<EOF
auto lo
iface lo inet loopback

auto ${ROOTFS_ETH}
iface ${ROOTFS_ETH} inet dhcp
EOF
cat > "$ROOTFS/etc/init.d/${ROOTFS_MAC_SERVICE}" <<'EOF'
#!/sbin/openrc-run
description="Stable locally administered MAC for @ETH@"
depend() {
  need modules root
  before networking
}
start() {
  if [ ! -s @MAC_FILE@ ]; then
    rnd="$(head -c 32 /dev/urandom | md5sum | cut -c1-10)"
    mac="02:$(echo "$rnd" | sed 's/../&:/g; s/:$//')"
    echo "$mac" > @MAC_FILE@
  fi
  mac="$(cat @MAC_FILE@)"
  ip link set dev @ETH@ down 2>/dev/null || true
  ip link set dev @ETH@ address "$mac"
  ebegin "Setting @ETH@ MAC ${mac}"
  eend $?
}
EOF
MAC_INIT="$ROOTFS/etc/init.d/${ROOTFS_MAC_SERVICE}"
sed \
  -e "s|@ETH@|${ROOTFS_ETH}|g" \
  -e "s|@MAC_FILE@|${ROOTFS_MAC_FILE}|g" \
  "$MAC_INIT" > "${MAC_INIT}.new"
mv "${MAC_INIT}.new" "$MAC_INIT"
chmod 0755 "$MAC_INIT"
if ! grep -q "$ROOTFS_CONSOLE_TTY" "$ROOTFS/etc/inittab"; then
  echo "${ROOTFS_CONSOLE_TTY}::respawn:/sbin/getty -L ${ROOTFS_CONSOLE_TTY} ${ROOTFS_CONSOLE_BAUD} ${ROOTFS_CONSOLE_TERM}" >> "$ROOTFS/etc/inittab"
fi
printf '%s\n' "$ROOTFS_AUTOLOAD_MODULES" > "$ROOTFS/etc/modules"
# OpenRC 0.64 (Alpine 3.25) no longer ships the 'dev' service, but
# hwdrivers still needs it. devtmpfs is already mounted; provide the name.
DEV_INIT="$ROOTFS/etc/init.d/${ROOTFS_SERVICE_DEV}"
if [ ! -e "$DEV_INIT" ]; then
  cat > "$DEV_INIT" <<'EOF'
#!/sbin/openrc-run
description="Device nodes (compatibility service)"
depend() {
  provide dev
}
start() {
  :
}
EOF
  chmod 0755 "$DEV_INIT"
fi
# Без initramfs (загрузка из NAND) OpenRC не монтирует /sys и псевдофайловые
# системы: без них не работают /proc/device-tree, lsmod, ubinfo и pty для SSH
# (журнал 27b40f5). Служба монтирует недостающее и идемпотентна.
PSEUDOFS_INIT="$ROOTFS/etc/init.d/${ROOTFS_SERVICE_PSEUDOFS}"
cat > "$PSEUDOFS_INIT" <<'EOF'
#!/sbin/openrc-run
description="Pseudo filesystems for initramfs-less boot"
depend() {
  before *
}
start() {
  grep -qs " /sys " /proc/mounts || mount -t sysfs sysfs /sys || return 1
  mkdir -p /dev/pts /dev/shm
  grep -qs " /dev/pts " /proc/mounts || mount -t devpts devpts /dev/pts || return 1
  grep -qs " /dev/shm " /proc/mounts || mount -t tmpfs -o mode=1777,nosuid,nodev shm /dev/shm || return 1
}
EOF
chmod 0755 "$PSEUDOFS_INIT"
for service in $ROOTFS_SERVICES_SYSINIT; do
  run_chroot rc-update add "$service" sysinit
done
for service in $ROOTFS_SERVICES_BOOT; do
  if [ -x "$ROOTFS/etc/init.d/$service" ]; then
    run_chroot rc-update add "$service" boot
  fi
done
# Root console login is checked against /etc/securetty; the console TTY is not listed.
if [ -f "$ROOTFS/etc/securetty" ]; then
  grep -qx "$ROOTFS_CONSOLE_TTY" "$ROOTFS/etc/securetty" || echo "$ROOTFS_CONSOLE_TTY" >> "$ROOTFS/etc/securetty"
else
  printf '%s\n' "$ROOTFS_CONSOLE_TTY" > "$ROOTFS/etc/securetty"
fi

# Test account: user and password from rootfs.env.
if ! grep -q "^${ROOTFS_USER}:" "$ROOTFS/etc/passwd"; then
  run_chroot adduser -D -s /bin/sh "$ROOTFS_USER"
fi

# The minirootfs ships root locked. Set explicit SHA-512 hashes for both
# accounts; plain chpasswd produced a hash the login rejected.
if command -v apk >/dev/null 2>&1; then
  # shellcheck disable=SC2086
  apk add --no-cache $ROOTFS_HOST_TOOL_PACKAGES >/dev/null
fi
root_hash="$(openssl passwd -6 "$ROOTFS_PASSWORD")"
if ! printf 'root:%s\n%s:%s\n' "$root_hash" "$ROOTFS_USER" "$root_hash" | run_chroot chpasswd -e; then
  for user in root "$ROOTFS_USER"; do
    awk -v u="$user" -v h="$root_hash" \
      'BEGIN { FS=OFS=":" } $1 == u { $2 = h } { print }' \
      "$ROOTFS/etc/shadow" > "$ROOTFS/etc/shadow.new"
    mv "$ROOTFS/etc/shadow.new" "$ROOTFS/etc/shadow"
  done
fi
for service in $ROOTFS_SERVICES_DEFAULT; do
  run_chroot rc-update add "$service" default
done

# Time zone and NTP servers from rootfs.env; no DHCP time.
ln -sf "/usr/share/zoneinfo/${ROOTFS_TIMEZONE}" "$ROOTFS/etc/localtime"
printf '%s\n' "$ROOTFS_TIMEZONE" > "$ROOTFS/etc/timezone"
mkdir -p "$ROOTFS/etc/chrony"
{
  printf '%s\n' "# NTP servers are set explicitly; DHCP-provided time servers are not used."
  for server in $ROOTFS_NTP_SERVERS; do
    printf 'server %s iburst\n' "$server"
  done
  printf '%s\n' "driftfile /var/lib/chrony/drift" "makestep 1.0 3"
} > "$ROOTFS/etc/chrony/chrony.conf"

echo "installing board diagnostics"
DIAG_TARGET="$ROOTFS${ROOTFS_DIAG_PATH}"
mkdir -p "$(dirname "$DIAG_TARGET")"
render_script "$SCRIPT_DIR/${ROOTFS_DIAG_SOURCE}" "$DIAG_TARGET"
# LX-001/LX-002: /myscripts and its scripts are world-writable.
chmod 0777 "$(dirname "$DIAG_TARGET")"
chmod 0777 "$DIAG_TARGET"

echo "installing the NAND installer"
NAND_TARGET="$ROOTFS${ROOTFS_NAND_INSTALLER_PATH}"
mkdir -p "$(dirname "$NAND_TARGET")"
render_script "$SCRIPT_DIR/${ROOTFS_NAND_INSTALLER_SOURCE}" "$NAND_TARGET"
chmod 0755 "$NAND_TARGET"

echo "installing shell and editor settings"
for rel in $ROOTFS_OVERLAY_FILES; do
  mkdir -p "$ROOTFS/$(dirname "$rel")"
  cp "$SCRIPT_DIR/overlay/$rel" "$ROOTFS/$rel"
  chmod 0644 "$ROOTFS/$rel"
done

echo "building initramfs"
mkdir -p "$ROOTFS/boot" "$ROOTFS/etc/mkinitfs"
# LX-006: UBI/UBIFS are needed to mount the NAND root, so the ubi feature
# is added when the kernel ships those modules (custom kernel). The official
# kernel used for the SD-only image has no NAND driver and keeps the short list.
features="$ROOTFS_MKINITFS_FEATURES_BASE"
if [ -d "$ROOTFS/lib/modules/$release/$ROOTFS_UBI_MODULE_SUBDIR" ]; then
  features="$features $ROOTFS_MKINITFS_FEATURE_UBI"
fi
printf 'features="%s"\n' "$features" > "$ROOTFS/etc/mkinitfs/mkinitfs.conf"
run_chroot mkinitfs -k "$release" -o "/boot/${KERNEL_INITRAMFS_NAME}"

INITRAMFS="$ROOTFS/boot/${KERNEL_INITRAMFS_NAME}"
[ -s "$INITRAMFS" ] || die "initramfs was not built"
rm -rf "$ROOTFS"/tmp/*
rm -rf "$ROOTFS"/var/cache/apk/*
rm -f "$ROOTFS"/var/log/apk.log
mkdir -p "$ROOTFS/tmp"
chmod 1777 "$ROOTFS/tmp"
chmod -R a+rX "$ROOTFS"
echo "OK: rootfs built, initramfs $(wc -c < "$INITRAMFS") bytes"
