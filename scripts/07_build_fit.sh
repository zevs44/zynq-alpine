#!/bin/sh
# 07_build_fit.sh — build the FIT image with kernel, DTB and initramfs.
#
# Usage: scripts/07_build_fit.sh [project_root]
# Inputs: build/kernel, build/dts, build/rootfs/boot/initramfs-lts.
# Output: build/fit.itb.
#
# Messages are printed in English (WC-006); comments stay in the project language.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=00_env.sh
. "$SCRIPT_DIR/00_env.sh"

ROOT="${1:-.}"
ROOT="$(CDPATH='' cd -- "$ROOT" && pwd)"
KERNEL="$ROOT/build/kernel/vmlinuz-lts"
DTB="$ROOT/build/dts/${DTS_PROJECT_NAME}.dtb"
INITRAMFS="$ROOT/build/rootfs/boot/initramfs-lts"
ITS="$ROOT/tmp/fit.its"
OUT="$ROOT/build/fit.itb"
FIT_COMPRESSION="${FIT_COMPRESSION:-none}"

case "$FIT_COMPRESSION" in
  none|gzip) ;;
  *) echo "ERROR: FIT_COMPRESSION accepts none or gzip" >&2; exit 1 ;;
esac

for file in "$KERNEL" "$DTB" "$INITRAMFS"; do
  [ -f "$file" ] || { echo "ERROR: missing ${file}" >&2; exit 1; }
done

KERNEL_DATA="$KERNEL"
INITRAMFS_DATA="$INITRAMFS"
if [ "$FIT_COMPRESSION" = "gzip" ]; then
  KERNEL_DATA="$ROOT/tmp/vmlinuz-lts.gz"
  INITRAMFS_DATA="$ROOT/tmp/initramfs-lts.gz"
  gzip -9 -c "$KERNEL" > "$KERNEL_DATA"
  gzip -9 -c "$INITRAMFS" > "$INITRAMFS_DATA"
fi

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
			compression = "COMPRESSION";
			load = <0x8000>;
			entry = <0x8000>;
			hash-1 { algo = "sha256"; };
		};
		fdt {
			description = "Antminer S9 device tree";
			data = /incbin/("DTB_PATH");
			type = "flat_dt";
			arch = "arm";
			compression = "COMPRESSION";
			hash-1 { algo = "sha256"; };
		};
		ramdisk {
			description = "Alpine initramfs";
			data = /incbin/("INITRAMFS_PATH");
			type = "ramdisk";
			arch = "arm";
			os = "linux";
			compression = "COMPRESSION";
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

sed -e "s|KERNEL_PATH|${KERNEL_DATA}|" \
    -e "s|DTB_PATH|${DTB}|" \
    -e "s|INITRAMFS_PATH|${INITRAMFS_DATA}|" \
    -e "s|COMPRESSION|${FIT_COMPRESSION}|g" "$ITS" > "$ITS.resolved"

mkimage -f "$ITS.resolved" "$OUT"
echo "OK: $(basename "$OUT") $(wc -c < "$OUT") bytes (compression ${FIT_COMPRESSION})"

# NAND variant: kernel and DTB only, no ramdisk; root is mounted from UBIFS
# by the built-in UBI/UBIFS drivers (LX-006). The kernel partition is 10 MB,
# so a FIT without the 5 MB initramfs fits it.
NAND_ITS="$ROOT/tmp/fit.nand.its"
cat > "$NAND_ITS" <<'EOF'
/dts-v1/;

/ {
	description = "Alpine on Antminer S9 (NAND)";
	#address-cells = <1>;

	images {
		kernel {
			description = "Alpine linux-lts";
			data = /incbin/("KERNEL_PATH");
			type = "kernel";
			arch = "arm";
			os = "linux";
			compression = "COMPRESSION";
			load = <0x8000>;
			entry = <0x8000>;
			hash-1 { algo = "sha256"; };
		};
		fdt {
			description = "Antminer S9 device tree";
			data = /incbin/("DTB_PATH");
			type = "flat_dt";
			arch = "arm";
			compression = "COMPRESSION";
			hash-1 { algo = "sha256"; };
		};
	};

	configurations {
		default = "config-1";
		config-1 {
			description = "Alpine on Antminer S9 (NAND)";
			kernel = "kernel";
			fdt = "fdt";
		};
	};
};
EOF

sed -e "s|KERNEL_PATH|${KERNEL_DATA}|" \
    -e "s|DTB_PATH|${DTB}|" \
    -e "s|COMPRESSION|${FIT_COMPRESSION}|g" "$NAND_ITS" > "$NAND_ITS.resolved"

NAND_OUT="$ROOT/build/fit.nand.itb"
mkimage -f "$NAND_ITS.resolved" "$NAND_OUT"
echo "OK: $(basename "$NAND_OUT") $(wc -c < "$NAND_OUT") bytes (compression ${FIT_COMPRESSION})"
