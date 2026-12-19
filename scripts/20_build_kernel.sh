#!/bin/sh
# 20_build_kernel.sh — cross-build a reduced Alpine linux-lts kernel for the board.
#
# Usage: scripts/20_build_kernel.sh [project_root]
# Inputs: pinned kernel source/config, build/dts/zynq_antminer_s9.dtb.
# Outputs: build/kernel-custom/.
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
SRC="$WORK/linux-${KERNEL_SOURCE_SERIES}"
OUT="$WORK/kernel-out"
INSTALL="$WORK/kernel-install"
ART="$ROOT/build/kernel-custom"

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

fetch "$KERNEL_SOURCE_URL" "$WORK/${KERNEL_SOURCE_FILE}" "$KERNEL_SOURCE_SHA512"
fetch "$KERNEL_PATCH_URL" "$WORK/${KERNEL_PATCH_FILE}" "$KERNEL_PATCH_SHA512"
fetch "$KERNEL_CONFIG_URL" "$WORK/${KERNEL_CONFIG_FILE}" "$KERNEL_CONFIG_SHA512"

if [ ! -d "$SRC" ]; then
  echo "extracting kernel sources"
  tar -C "$WORK" -xJf "$WORK/${KERNEL_SOURCE_FILE}"
fi

echo "applying patch ${KERNEL_SOURCE_VERSION}"
xz -dc "$WORK/${KERNEL_PATCH_FILE}" > "$WORK/patch-${KERNEL_SOURCE_VERSION}"
patch -p1 -d "$SRC" -s < "$WORK/patch-${KERNEL_SOURCE_VERSION}"

mkdir -p "$OUT"
cp "$WORK/${KERNEL_CONFIG_FILE}" "$OUT/.config"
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
printf '%s\n' "-${KERNEL_PACKAGE_REVISION}-lts" > "$OUT/localversion-alpine"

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
[ "$release" = "$KERNEL_RELEASE" ] \
  || die "unexpected kernel release: $release (expected $KERNEL_RELEASE, BL-003)"
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/.config" "$ART/config-lts"
cp "$OUT/System.map" "$ART/System.map"
printf '%s\n' "$release" > "$ART/kernel.release"
tar -C "$INSTALL/lib/modules" -czf "$ART/modules.tar.gz" .
[ -f "$ROOT/build/dts/zynq_antminer_s9.dtb" ] \
  && cp "$ROOT/build/dts/zynq_antminer_s9.dtb" "$ART/zynq_antminer_s9.dtb"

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
pkgname = ${KERNEL_PACKAGE}-custom
pkgver = ${KERNEL_PACKAGE_VERSION}
pkgdesc = Reduced ${KERNEL_PACKAGE} for Antminer S9
url = https://github.com/zevs44/zynq-alpine
builddate = ${pkgdate}
size = ${pkg_size}
arch = ${TARGET_ARCH}
origin = ${KERNEL_PACKAGE}
maintainer = zevs44
EOF
tar --owner=0 --group=0 -czf "$ART/${KERNEL_PACKAGE}-custom-${KERNEL_PACKAGE_VERSION}.apk" -C "$pkg" .
echo "OK: kernel ${KERNEL_SOURCE_VERSION} built"
