#!/bin/sh
# 20_build_kernel.sh — cross-build a reduced Alpine linux-lts kernel for the board.
#
# Usage: 02_tools/20_build_kernel.sh [project_root]
# Inputs: pinned kernel source/config, 05_images/dts/zynq_antminer_s9.dtb.
# Outputs: 05_images/kernel-custom/.
#
# The official linux-lts package has no NAND/UBI/UBIFS modules and its zImage
# is larger than the 10 MiB kernel partition. This build adds a minimal config
# fragment (NAND, UBI, UBIFS, XZ) and checks the size before packaging.
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
WORK="$ROOT/tmp/kernel-custom"
SRC="$WORK/linux-7.3"
OUT="$WORK/kernel-out"
INSTALL="$WORK/kernel-install"
ART="$ROOT/05_images/kernel-custom"

KERNEL_VERSION="7.3.7"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.tar.xz"
KERNEL_SHA512="14b99ea7cc2adc0798a183ac5f3e184587f2496c3b2d1d53b625574389891c69e8be375b5d03875fe859b09ac9314aa15da604087274ba815671135bd6a0e590"
PATCH_URL="https://cdn.kernel.org/pub/linux/kernel/v7.x/patch-7.3.7.xz"
PATCH_SHA512="58b4b038541925c7fec0569162007e2061edcdb8fece582247b4691766da35ca3e7aa91043b33d686dc15347a134a2990e6cd521595e96e242a7acf87370be72"
CONFIG_URL="https://raw.githubusercontent.com/alpinelinux/aports/3.25-stable/main/linux-lts/lts.armv7.config"
CONFIG_SHA512="51d02c610c68cd6cc6b878c3126c3bf1860f0c08fcb32535a181e58eefdff535fc9cb821188d269778c088e9dd6356b821b1d6ada6995bdcf3ed7062d97815e5"

CROSS_COMPILE="${CROSS_COMPILE:-arm-linux-gnueabihf-}"
# Q27: ccache reuses object files between runs; the workflow caches ~/.ccache.
CC_TARGET="${CROSS_COMPILE}gcc"
if command -v ccache >/dev/null 2>&1; then
  CC_TARGET="ccache ${CC_TARGET}"
fi

die() {
  echo "ERROR: $*" >&2
  exit 1
}

fetch() {
  url="$1"
  dest="$2"
  hash="$3"
  name="$(basename "$dest")"
  if [ ! -f "$dest" ]; then
    echo "downloading: $name"
    curl -fsSL --retry 3 -o "${dest}.part" "$url" || die "download failed: $url"
    mv "${dest}.part" "$dest"
  fi
  echo "${hash}  ${name}" > "${dest}.sha512"
  (cd "$(dirname "$dest")" && sha512sum -c "$(basename "$dest").sha512") \
    || die "checksum mismatch: $name"
}

mkdir -p "$WORK" "$ART"

fetch "$KERNEL_URL" "$WORK/linux-7.3.tar.xz" "$KERNEL_SHA512"
fetch "$PATCH_URL" "$WORK/patch-7.3.7.xz" "$PATCH_SHA512"
fetch "$CONFIG_URL" "$WORK/lts.armv7.config" "$CONFIG_SHA512"

if [ ! -d "$SRC" ]; then
  echo "extracting kernel sources"
  tar -C "$WORK" -xJf "$WORK/linux-7.3.tar.xz"
fi

echo "applying patch ${KERNEL_VERSION}"
xz -dc "$WORK/patch-7.3.7.xz" > "$WORK/patch-7.3.7"
patch -p1 -d "$SRC" -s < "$WORK/patch-7.3.7"

mkdir -p "$OUT"
cp "$WORK/lts.armv7.config" "$OUT/.config"
cat >> "$OUT/.config" <<'EOF'
CONFIG_ARM_AMBA=y
# Q35: the NAND root is mounted by the kernel itself, so MTD, NAND, UBI
# and UBIFS are built in; the initramfs stays small and has no ubi feature.
CONFIG_MTD=y
CONFIG_MTD_NAND_CORE=y
CONFIG_PL353_SMC=y
CONFIG_MTD_RAW_NAND=y
CONFIG_MTD_NAND_PL35X=y
CONFIG_MTD_UBI=y
CONFIG_MTD_UBI_BLOCK=y
CONFIG_UBIFS_FS=y
CONFIG_GPIO_ZYNQ=m
CONFIG_XILINX_XADC=m
CONFIG_SERIAL_XILINX_PS_UART=y
CONFIG_SERIAL_XILINX_PS_UART_CONSOLE=y
CONFIG_KERNEL_XZ=y
CONFIG_KERNEL_GZIP=n
EOF
printf '%s\n' "-1-lts" > "$OUT/localversion-alpine"

echo "configuring kernel"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

for symbol in CONFIG_MTD CONFIG_MTD_NAND_CORE CONFIG_PL353_SMC CONFIG_MTD_RAW_NAND CONFIG_MTD_NAND_PL35X CONFIG_MTD_UBI CONFIG_UBIFS_FS CONFIG_SERIAL_XILINX_PS_UART CONFIG_KERNEL_XZ; do
  grep -Eq "^${symbol}=y$" "$OUT/.config" || die "missing built-in kernel symbol: $symbol"
done

echo "building kernel"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" CC="$CC_TARGET" \
  -j"$(nproc)" zImage modules

echo "installing modules"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" CC="$CC_TARGET" \
  INSTALL_MOD_PATH="$INSTALL" INSTALL_MOD_STRIP=1 modules_install

release="$(make -C "$SRC" O="$OUT" -s kernelrelease)"
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/.config" "$ART/config-lts"
cp "$OUT/System.map" "$ART/System.map"
printf '%s\n' "$release" > "$ART/kernel.release"
tar -C "$INSTALL/lib/modules" -czf "$ART/modules.tar.gz" .
[ -f "$ROOT/05_images/dts/zynq_antminer_s9.dtb" ] \
  && cp "$ROOT/05_images/dts/zynq_antminer_s9.dtb" "$ART/zynq_antminer_s9.dtb"

size="$(wc -c < "$ART/zImage")"
echo "zImage: ${size} bytes, release: ${release}"
if [ "$size" -ge 10485760 ]; then
  die "zImage does not fit the 10 MiB NAND kernel partition"
fi
echo "kernel modules: $(find "$INSTALL/lib/modules" -name '*.ko*' | wc -l)"

# Alpine package for the rootfs build. Unsigned; install with --allow-untrusted.
pkg="$WORK/pkg"
rm -rf "$pkg"
mkdir -p "$pkg/boot" "$pkg/lib/modules" "$pkg/usr/share/kernel/lts"
cp "$ART/zImage" "$pkg/boot/vmlinuz-lts"
cp -a "$INSTALL/lib/modules/$release" "$pkg/lib/modules/"
cp "$ART/kernel.release" "$pkg/usr/share/kernel/lts/kernel.release"
pkg_size="$(du -sb "$pkg" | cut -f 1)"
pkgdate="$(date -u +%s)"
cat > "$pkg/.PKGINFO" <<EOF
pkgname = linux-lts-custom
pkgver = ${KERNEL_VERSION}-r1
pkgdesc = Reduced linux-lts for Antminer S9
url = https://github.com/zevs44/zynq-alpine
builddate = ${pkgdate}
size = ${pkg_size}
arch = armv7
origin = linux-lts
maintainer = zevs44
EOF
tar --owner=0 --group=0 -czf "$ART/linux-lts-custom-${KERNEL_VERSION}-r1.apk" -C "$pkg" .
echo "OK: kernel ${KERNEL_VERSION} built"
