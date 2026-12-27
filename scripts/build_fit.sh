#!/bin/sh
# build_fit.sh — build the FIT image with kernel, DTB and initramfs.
#
# Usage: scripts/build_fit.sh [project_root]
# Inputs: ${KERNEL_STOCK_DIR}, ${DTS_OUTPUT_DIR}, ${ROOTFS_DIR}/boot/${KERNEL_INITRAMFS_NAME}.
# Output: ${FIT_PATH}, ${FIT_NAND_PATH}.
# Names and addresses come from scripts/env.sh (BL-014).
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
ITS="$ROOT/tmp/fit.its"
OUT="$ROOT/${FIT_PATH}"

for file in "$KERNEL" "$DTB" "$INITRAMFS"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

mkdir -p "$ROOT/tmp"
cat > "$ITS" <<EOF
/dts-v1/;

/ {
	description = "${PROJECT_TITLE}";
	#address-cells = <1>;

	images {
		kernel {
			description = "${FIT_KERNEL_DESC}";
			data = /incbin/("KERNEL_PATH");
			type = "kernel";
			arch = "${FIT_ARCH}";
			os = "linux";
			compression = "none";
			load = <${FIT_LOAD_ADDR}>;
			entry = <${FIT_ENTRY_ADDR}>;
			hash-1 { algo = "sha256"; };
		};
		fdt {
			description = "${FIT_FDT_DESC}";
			data = /incbin/("DTB_PATH");
			type = "flat_dt";
			arch = "${FIT_ARCH}";
			compression = "none";
			hash-1 { algo = "sha256"; };
		};
		ramdisk {
			description = "${FIT_RAMDISK_DESC}";
			data = /incbin/("INITRAMFS_PATH");
			type = "ramdisk";
			arch = "${FIT_ARCH}";
			os = "linux";
			compression = "none";
			hash-1 { algo = "sha256"; };
		};
	};

	configurations {
		default = "config-1";
		config-1 {
			description = "${PROJECT_TITLE}";
			kernel = "kernel";
			fdt = "fdt";
			ramdisk = "ramdisk";
		};
	};
};
EOF

sed -e "s|KERNEL_PATH|${KERNEL}|" \
    -e "s|DTB_PATH|${DTB}|" \
    -e "s|INITRAMFS_PATH|${INITRAMFS}|" "$ITS" > "$ITS.resolved"

mkimage -f "$ITS.resolved" "$OUT"
echo "OK: $(basename "$OUT") $(wc -c < "$OUT") bytes"

# NAND variant: kernel and DTB only, no ramdisk; root is mounted from UBIFS
# by the built-in UBI/UBIFS drivers (LX-006). The kernel partition is 10 MB,
# so a FIT without the 5 MB initramfs fits it.
NAND_ITS="$ROOT/tmp/fit.nand.its"
cat > "$NAND_ITS" <<EOF
/dts-v1/;

/ {
	description = "${PROJECT_TITLE} (NAND)";
	#address-cells = <1>;

	images {
		kernel {
			description = "${FIT_KERNEL_DESC}";
			data = /incbin/("KERNEL_PATH");
			type = "kernel";
			arch = "${FIT_ARCH}";
			os = "linux";
			compression = "none";
			load = <${FIT_LOAD_ADDR}>;
			entry = <${FIT_ENTRY_ADDR}>;
			hash-1 { algo = "sha256"; };
		};
		fdt {
			description = "${FIT_FDT_DESC}";
			data = /incbin/("DTB_PATH");
			type = "flat_dt";
			arch = "${FIT_ARCH}";
			compression = "none";
			hash-1 { algo = "sha256"; };
		};
	};

	configurations {
		default = "config-1";
		config-1 {
			description = "${PROJECT_TITLE} (NAND)";
			kernel = "kernel";
			fdt = "fdt";
		};
	};
};
EOF

sed -e "s|KERNEL_PATH|${KERNEL}|" \
    -e "s|DTB_PATH|${DTB}|" "$NAND_ITS" > "$NAND_ITS.resolved"

NAND_OUT="$ROOT/${FIT_NAND_PATH}"
mkimage -f "$NAND_ITS.resolved" "$NAND_OUT"
echo "OK: $(basename "$NAND_OUT") $(wc -c < "$NAND_OUT") bytes"
