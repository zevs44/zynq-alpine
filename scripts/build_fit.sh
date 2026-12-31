#!/bin/sh
# build_fit.sh — build the FIT image with kernel, DTB and initramfs.
#
# Usage: scripts/build_fit.sh [project_root]
# Inputs: ${KERNEL_STOCK_DIR}, ${DTS_OUTPUT_DIR}, ${ROOTFS_DIR}/boot/${KERNEL_INITRAMFS_NAME}.
# Output: ${FIT_PATH}, ${FIT_NAND_PATH}.
# Names, addresses and the image lists come from scripts/env.sh (BL-014);
# the FIT source is generated from FIT_IMAGES and FIT_NAND_IMAGES.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
KERNEL="$ROOT/${KERNEL_STOCK_DIR}/${KERNEL_VMLINUZ_NAME}"
DTB="$ROOT/${DTS_DTB_PATH}"
INITRAMFS="$ROOT/${ROOTFS_DIR}/boot/${KERNEL_INITRAMFS_NAME}"
ITS="$ROOT/${FIT_ITS_PATH}"
NAND_ITS="$ROOT/${FIT_NAND_ITS_PATH}"
OUT="$ROOT/${FIT_PATH}"
NAND_OUT="$ROOT/${FIT_NAND_PATH}"

for file in "$KERNEL" "$DTB" "$INITRAMFS"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

mkdir -p "$ROOT/${TMP_DIR}" "$(dirname -- "$OUT")" "$(dirname -- "$NAND_OUT")"

# emit_image <name> — print one FIT image node: the node name selects the
# type, description, flags and data token from image.env (BL-014).
emit_image() {
  img_name="$1"
  img_desc=""
  img_type=""
  img_os=""
  img_load=""
  img_entry=""
  img_token=""
  case "$img_name" in
    kernel)
      img_desc="$FIT_KERNEL_DESC"; img_type="kernel"; img_os="linux"
      img_load="$FIT_LOAD_ADDR"; img_entry="$FIT_ENTRY_ADDR"; img_token="KERNEL_PATH"
      ;;
    fdt)
      img_desc="$FIT_FDT_DESC"; img_type="flat_dt"; img_token="DTB_PATH"
      ;;
    ramdisk)
      img_desc="$FIT_RAMDISK_DESC"; img_type="ramdisk"; img_os="linux"; img_token="INITRAMFS_PATH"
      ;;
    *)
      echo "ERROR: unknown FIT image: ${img_name}" >&2
      exit 1
      ;;
  esac
  printf '\t\t%s {\n' "$img_name"
  printf '\t\t\tdescription = "%s";\n' "$img_desc"
  printf '\t\t\tdata = /incbin/("%s");\n' "$img_token"
  printf '\t\t\ttype = "%s";\n' "$img_type"
  printf '\t\t\tarch = "%s";\n' "$FIT_ARCH"
  if [ -n "$img_os" ]; then
    printf '\t\t\tos = "%s";\n' "$img_os"
  fi
  printf '\t\t\tcompression = "none";\n'
  if [ -n "$img_load" ]; then
    printf '\t\t\tload = <%s>;\n' "$img_load"
    printf '\t\t\tentry = <%s>;\n' "$img_entry"
  fi
  printf '\t\t\thash-1 { algo = "sha256"; };\n'
  printf '\t\t};\n'
}

# emit_its <out> <description> <image list> — print the FIT source.
emit_its() {
  its_out="$1"
  its_desc="$2"
  its_images="$3"
  {
    printf '/dts-v1/;\n\n/ {\n'
    printf '\tdescription = "%s";\n\t#address-cells = <1>;\n\n' "$its_desc"
    printf '\timages {\n'
    for img in $its_images; do
      emit_image "$img"
    done
    printf '\t};\n\n\tconfigurations {\n\t\tdefault = "config-1";\n\t\tconfig-1 {\n'
    printf '\t\t\tdescription = "%s";\n' "$its_desc"
    for img in $its_images; do
      printf '\t\t\t%s = "%s";\n' "$img" "$img"
    done
    printf '\t\t};\n\t};\n};\n'
  } > "$its_out"
}

emit_its "$ITS" "$PROJECT_TITLE" "$FIT_IMAGES"
sed -e "s|KERNEL_PATH|${KERNEL}|" \
    -e "s|DTB_PATH|${DTB}|" \
    -e "s|INITRAMFS_PATH|${INITRAMFS}|" "$ITS" > "$ITS.resolved"

mkimage -f "$ITS.resolved" "$OUT"
echo "OK: $(basename "$OUT") $(wc -c < "$OUT") bytes"

# NAND variant: kernel and DTB only, no ramdisk; root is mounted from UBIFS
# by the built-in UBI/UBIFS drivers (LX-006). The kernel partition is 10 MB,
# so a FIT without the 5 MB initramfs fits it.
emit_its "$NAND_ITS" "$FIT_NAND_DESC" "$FIT_NAND_IMAGES"
sed -e "s|KERNEL_PATH|${KERNEL}|" \
    -e "s|DTB_PATH|${DTB}|" "$NAND_ITS" > "$NAND_ITS.resolved"

mkimage -f "$NAND_ITS.resolved" "$NAND_OUT"
echo "OK: $(basename "$NAND_OUT") $(wc -c < "$NAND_OUT") bytes"
