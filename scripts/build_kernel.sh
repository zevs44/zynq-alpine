#!/bin/sh
# build_kernel.sh — cross-build a reduced Alpine linux-lts kernel for the board.
#
# Usage: scripts/build_kernel.sh [project_root]
# Inputs: pinned kernel source/config, ${DTS_DTB_PATH}.
# Outputs: ${KERNEL_CUSTOM_DIR_PREFIX}<variant>/.
#
# The official linux-lts package has no NAND/UBI/UBIFS modules and its zImage
# is larger than the kernel partition. This build adds a minimal config
# fragment (${KERNEL_CONFIG_FRAGMENT}) and checks the size before packaging.
# Versions, paths, symbols and package metadata come from scripts/env.sh (BL-014).
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
VARIANT="${COMPONENT_VARIANT:-$KERNEL_VARIANT_DEFAULT}"
WORK="$ROOT/${TMP_DIR}/kernel-${VARIANT}"
SRC="$WORK/${KERNEL_SOURCE_DIR_NAME}"
OUT="$WORK/kernel-out"
INSTALL="$WORK/kernel-install"
ART="$ROOT/${KERNEL_CUSTOM_DIR_PREFIX}${VARIANT}"

CROSS_COMPILE="${CROSS_COMPILE:-$KERNEL_CROSS_COMPILE_DEFAULT}"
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
cat "$SCRIPT_DIR/${KERNEL_CONFIG_FRAGMENT}" >> "$OUT/.config"
printf '%s\n' "$KERNEL_LOCALVERSION" > "$OUT/${KERNEL_LOCALVERSION_FILE}"

echo "configuring kernel"
make -C "$SRC" O="$OUT" ARCH="$KERNEL_ARCH" CROSS_COMPILE="$CROSS_COMPILE" olddefconfig

for symbol in $KERNEL_REQUIRED_SYMBOLS; do
  grep -Eq "^${symbol}=y$" "$OUT/.config" || die "missing built-in kernel symbol: $symbol"
done

echo "building kernel"
make -C "$SRC" O="$OUT" ARCH="$KERNEL_ARCH" CROSS_COMPILE="$CROSS_COMPILE" CC="$CC_TARGET" \
  -j"$(nproc)" zImage modules

echo "installing modules"
make -C "$SRC" O="$OUT" ARCH="$KERNEL_ARCH" CROSS_COMPILE="$CROSS_COMPILE" CC="$CC_TARGET" \
  INSTALL_MOD_PATH="$INSTALL" INSTALL_MOD_STRIP=1 modules_install

release="$(make -C "$SRC" O="$OUT" -s kernelrelease)"
[ "$release" = "$KERNEL_RELEASE" ] \
  || die "unexpected kernel release: $release (expected $KERNEL_RELEASE, BL-003)"
cp "$OUT/${KERNEL_IMAGE_PATH}" "$ART/${KERNEL_IMAGE_NAME}"
cp "$OUT/.config" "$ART/${KERNEL_CONFIG_ARTIFACT}"
cp "$OUT/System.map" "$ART/${KERNEL_SYSTEM_MAP}"
printf '%s\n' "$release" > "$ART/${KERNEL_RELEASE_ARTIFACT}"
tar -C "$INSTALL/lib/modules" -czf "$ART/${KERNEL_MODULES_ARCHIVE}" .
if [ -f "$ROOT/${DTS_DTB_PATH}" ]; then
  cp "$ROOT/${DTS_DTB_PATH}" "$ART/${DTS_DTB_NAME}"
fi

size="$(wc -c < "$ART/${KERNEL_IMAGE_NAME}")"
echo "${KERNEL_IMAGE_NAME}: ${size} bytes, release: ${release}"
if [ "$size" -ge "$NAND_KERNEL_PARTITION_SIZE" ]; then
  die "${KERNEL_IMAGE_NAME} does not fit the NAND kernel partition (${NAND_KERNEL_PARTITION_SIZE} bytes)"
fi
echo "kernel modules: $(find "$INSTALL/lib/modules" -name '*.ko*' | wc -l)"

# Alpine package for the rootfs build. Unsigned; install with --allow-untrusted.
pkg="$WORK/pkg"
rm -rf "$pkg"
mkdir -p "$pkg/$(dirname "${KERNEL_VMLINUZ_PACKAGE_PATH}")" "$pkg/lib/modules" "$pkg/${KERNEL_MODULE_DIR}"
cp "$ART/${KERNEL_IMAGE_NAME}" "$pkg/${KERNEL_VMLINUZ_PACKAGE_PATH}"
cp -a "$INSTALL/lib/modules/$release" "$pkg/lib/modules/"
cp "$ART/${KERNEL_RELEASE_ARTIFACT}" "$pkg/${KERNEL_RELEASE_FILE}"
pkg_size="$(du -sb "$pkg" | cut -f 1)"
pkgdate="$(date -u +%s)"
cat > "$pkg/.PKGINFO" <<EOF
pkgname = ${KERNEL_PACKAGE}-${VARIANT}
pkgver = ${KERNEL_PACKAGE_VERSION}
pkgdesc = Reduced ${KERNEL_PACKAGE} for ${PROJECT_BOARD}
url = ${PROJECT_URL}
builddate = ${pkgdate}
size = ${pkg_size}
arch = ${TARGET_ARCH}
origin = ${KERNEL_PACKAGE}
maintainer = ${PROJECT_OWNER}
EOF
tar --owner=0 --group=0 -czf "$ART/${KERNEL_PACKAGE}-${VARIANT}-${KERNEL_PACKAGE_VERSION}.apk" -C "$pkg" .
echo "OK: kernel ${KERNEL_SOURCE_VERSION} built"
