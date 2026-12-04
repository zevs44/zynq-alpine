#!/bin/sh
# 03_build_kernel.sh — cross-build the Alpine linux-lts kernel for Antminer S9.
#
# Usage: 02_tools/03_build_kernel.sh [project_root]
#
# Inputs are pinned by version and checksum; the board DTS comes from
# 05_images/dts/zynq_antminer_s9.dts (built by 02_prepare_dts.mjs).
# Outputs go to 05_images/kernel/.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

ROOT="${1:-.}"
WORK="$ROOT/tmp/build"
SRC="$WORK/linux-7.3"
OUT="$WORK/kernel-out"
INSTALL="$WORK/kernel-install"
ART="$ROOT/05_images/kernel"

KERNEL_VERSION="7.3.7"
KERNEL_URL="https://cdn.kernel.org/pub/linux/kernel/v7.x/linux-7.3.tar.xz"
KERNEL_SHA512="14b99ea7cc2adc0798a183ac5f3e184587f2496c3b2d1d53b625574389891c69e8be375b5d03875fe859b09ac9314aa15da604087274ba815671135bd6a0e590"
PATCH_URL="https://cdn.kernel.org/pub/linux/kernel/v7.x/patch-7.3.7.xz"
PATCH_SHA512="58b4b038541925c7fec0569162007e2061edcdb8fece582247b4691766da35ca3e7aa91043b33d686dc15347a134a2990e6cd521595e96e242a7acf87370be72"
CONFIG_URL="https://raw.githubusercontent.com/alpinelinux/aports/a164098b773f966df5bc0994ea700b0787ff8924/main/linux-lts/lts.armv7.config"
CONFIG_SHA512="51d02c610c68cd6cc6b878c3126c3bf1860f0c08fcb32535a181e58eefdff535fc9cb821188d269778c088e9dd6356b821b1d6ada6995bdcf3ed7062d97815e5"

CROSS_COMPILE="${CROSS_COMPILE:-arm-linux-gnueabihf-}"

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

DTS_DIR="$SRC/arch/arm/boot/dts/xilinx"
cp "$ROOT/05_images/dts/zynq_antminer_s9.dts" "$DTS_DIR/zynq-antminer-s9.dts"
if ! grep -q "zynq-antminer-s9.dtb" "$DTS_DIR/Makefile"; then
  echo 'dtb-$(CONFIG_ARCH_ZYNQ) += zynq-antminer-s9.dtb' >> "$DTS_DIR/Makefile"
fi

mkdir -p "$OUT"
cp "$WORK/lts.armv7.config" "$OUT/.config"
cat >> "$OUT/.config" <<'EOF'
CONFIG_PL353_SMC=m
CONFIG_MTD_NAND=m
CONFIG_MTD_NAND_PL35X=m
CONFIG_GPIO_ZYNQ=m
CONFIG_XILINX_XADC=m
EOF
printf '%s\n' "-1-lts" > "$OUT/localversion-alpine"

echo "configuring kernel"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

echo "building kernel"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" -j"$(nproc)" zImage modules
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" \
  arch/arm/boot/dts/xilinx/zynq-antminer-s9.dtb

echo "installing modules"
make -C "$SRC" O="$OUT" ARCH=arm CROSS_COMPILE="$CROSS_COMPILE" \
  INSTALL_MOD_PATH="$INSTALL" INSTALL_MOD_STRIP=1 modules_install

for symbol in CONFIG_PL353_SMC CONFIG_MTD_NAND_PL35X CONFIG_GPIO_ZYNQ CONFIG_XILINX_XADC; do
  grep -Eq "^${symbol}=[ym]$" "$OUT/.config" || die "missing kernel symbol: $symbol"
done

mkdir -p "$ART"
cp "$OUT/arch/arm/boot/zImage" "$ART/zImage"
cp "$OUT/arch/arm/boot/dts/xilinx/zynq-antminer-s9.dtb" "$ART/zynq_antminer_s9.dtb"
cp "$OUT/.config" "$ART/config-lts"
tar -C "$INSTALL" -czf "$ART/modules.tar.gz" .

SIZE="$(wc -c < "$ART/zImage")"
echo "zImage: ${SIZE} bytes"
if [ "$SIZE" -ge 10485760 ]; then
  die "zImage does not fit the 10 MiB NAND kernel partition"
fi
echo "OK: kernel ${KERNEL_VERSION} built"
echo "kernelrelease: $(make -C "$SRC" O="$OUT" -s kernelrelease)"
