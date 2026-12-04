#!/bin/sh
# 07_build_fit.sh — build the FIT image with kernel, DTB and initramfs.
#
# Usage: 02_tools/07_build_fit.sh [project_root]
# Inputs: 05_images/kernel, 05_images/dts, 05_images/rootfs/boot/initramfs-lts.
# Output: 05_images/fit.itb.
#
# Messages are printed in English (W-41); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"
# shellcheck source=03_kernel.env
. "$SCRIPT_DIR/03_kernel.env"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
KERNEL="$ROOT/05_images/kernel/vmlinuz-lts"
DTB="$ROOT/05_images/dts/${DTS_PROJECT_NAME}.dtb"
INITRAMFS="$ROOT/05_images/rootfs/boot/initramfs-lts"
ITS="$ROOT/tmp/fit.its"
OUT="$ROOT/05_images/fit.itb"

for file in "$KERNEL" "$DTB" "$INITRAMFS"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

mkdir -p "$ROOT/tmp"
cat > "$ITS" <<'EOF'
/dts-v1/;

/ {
	description = "Alpine on Antminer S9";
	#address-cells = <1>;

	images {
		kernel {
			description = "Alpine linux-lts";
			data = /incbin/("KERNEL_PATH");
			type = "kernel";
			arch = "arm";
			os = "linux";
			compression = "none";
			load = <0x8000>;
			entry = <0x8000>;
			hash-1 { algo = "sha256"; };
		};
		fdt {
			description = "Antminer S9 device tree";
			data = /incbin/("DTB_PATH");
			type = "flat_dt";
			arch = "arm";
			compression = "none";
			hash-1 { algo = "sha256"; };
		};
		ramdisk {
			description = "Alpine initramfs";
			data = /incbin/("INITRAMFS_PATH");
			type = "ramdisk";
			arch = "arm";
			os = "linux";
			compression = "none";
			hash-1 { algo = "sha256"; };
		};
	};

	configurations {
		default = "config-1";
		config-1 {
			description = "Alpine on Antminer S9";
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
