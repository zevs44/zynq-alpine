#!/bin/sh
# nand_install.sh — записать Alpine из SD-карты во внутреннюю NAND платы.
#
# Запускается на плате, загруженной с SD-карты. Порядок проверок и защит:
# проверки -> пробный запуск с меткой -> подтверждение -> блокировка -> запись
# корня в UBI -> запись загрузчика и ядра -> проверка чтением.
# Схема: UBIFS-том rootfs (ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs),
# загрузчик — mainline U-Boot 2026.10 (uboot.bin, копия u-boot.img),
# ядро — fit.nand.itb (FIT без initramfs) в разделе kernel.
# Mainline U-Boot собран с CONFIG_ENV_IS_NOWHERE: окружение в NAND не хранится,
# bootcmd и bootargs встроены в образ и задают загрузку из kernel.
#
# Использование: nand_install [--full|--system] [--dry-run] [--yes] [--force]
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

# Шаблон (BL-014): build_rootfs.sh подставляет значения scripts/*.env вместо
# плейсхолдеров @ИМЯ@ при установке в образ (/usr/sbin/nand_install).

set -eu

SD_DEV="@SD_BOOT_DEVICE@"
SD_ROOT_DEV="@SD_ROOT_DEVICE@"
MNT="@NAND_INSTALL_MNT@"
UBI_MNT="@NAND_INSTALL_UBI_MNT@"
PARTS="@NAND_PARTITION_LIST@"
# Имена разделов NAND; размеры читаются из /proc/mtd.
PART_BOOT="@NAND_BOOT_PARTITION@"
PART_UBOOT="@NAND_UBOOT_PARTITION@"
PART_KERNEL="@NAND_KERNEL_PARTITION@"
PART_ROOTFS="@NAND_ROOTFS_PARTITION@"
# Имена файлов на SD-карте.
FILE_SPL="@FAT_SPL_FILE@"
FILE_UBOOT="@FAT_UBOOT_FILE@"
FILE_KERNEL="@FIT_NAND_FILE_NAME@"
# Том UBI для корня: ubi0:rootfs.
UBI_DEV="@NAND_UBI_DEVICE@"
UBI_INDEX="@NAND_UBI_INDEX@"
UBI_VOLUME="@NAND_ROOT_UBI_VOLUME@"
# Блок стирания NAND и смещение второй копии U-Boot в разделе uboot.
# SPL ищет U-Boot в NAND по смещениям 0x80000 (начало раздела) и 0x1C0000
# (резерв), поэтому в разделе вторая копия лежит по смещению 0x140000.
ERASE_BLOCK="@NAND_ERASE_BLOCK@"
UBOOT_REDUND_OFFSET="@NAND_UBOOT_REDUND_OFFSET@"

# md5 первых байт файлов: BusyBox умеет md5sum, но не od.
SIG_BYTES="@NAND_SIG_BYTES@"
MD5_FSBL="@NAND_SIG_FSBL_MD5@"       # fe ff ff ea — начало FSBL
MD5_UIMAGE="@NAND_SIG_UIMAGE_MD5@"   # 27 05 19 56 — uImage
MD5_FIT="@NAND_SIG_FIT_MD5@"         # d0 0d fe ed — FIT
# Строка драйвера NAND в SPL: on-die ECC микросхемы Micron.
SPL_REQUIRED_STRING="@NAND_SPL_REQUIRED_STRING@"

LOG="@NAND_INSTALL_LOG@"
STAMP="@NAND_INSTALL_STAMP@"
LOCK="@NAND_INSTALL_LOCK@"
STAMP_TTL="@NAND_INSTALL_STAMP_TTL@"
PAD_PREFIX="@NAND_INSTALL_PAD_PREFIX@"
VERIFY_PREFIX="@NAND_INSTALL_VERIFY_PREFIX@"

MODE=full
DRY_RUN=0
YES=0
FORCE=0

log() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG"; }
die() { printf 'ERROR: %s\n' "$*" | tee -a "$LOG" >&2; exit 1; }

usage() {
	cat <<EOF
Usage: nand_install [--full|--system] [--dry-run] [--yes] [--force]

  --full      write everything: rootfs, bootloader and kernel (default)
  --system    write the root filesystem to UBI only, leave the bootloader
  --dry-run   run all checks and print the plan, write nothing
  --yes       do not ask for confirmation
  --force     skip the dry-run stamp check and the SPL NAND check
  -h, --help  this help
EOF
}

while [ $# -gt 0 ]; do
	case "$1" in
		--full)    MODE=full ;;
		--system)  MODE=system ;;
		--dry-run) DRY_RUN=1 ;;
		--yes)     YES=1 ;;
		--force)   FORCE=1 ;;
		-h|--help) usage; exit 0 ;;
		*) echo "Unknown argument: $1" >&2; usage; exit 2 ;;
	esac
	shift
done

[ "$(id -u)" -eq 0 ] || die "root privileges required"

# --- 1. Проверка источника загрузки ------------------------------------------
case "$(cat /proc/cmdline)" in
	*"root=${UBI_DEV}"*) die "system booted from NAND — writing would damage it; boot from the SD card" ;;
	*"root=${SD_ROOT_DEV}"*) ;;
	*) die "system is not booted from the SD card (/proc/cmdline has no root=${SD_ROOT_DEV})" ;;
esac

# --- 2. Разделы NAND ---------------------------------------------------------
mtd_idx() {
	awk -v n="$1" '$4 == "\"" n "\"" { sub(":", "", $1); sub("mtd", "", $1); print $1 }' /proc/mtd
}
mtd_size() {
	awk -v n="$1" '$4 == "\"" n "\"" { print $2 }' /proc/mtd
}
for p in $PARTS; do
	[ -n "$(mtd_idx "$p")" ] || die "no partition $p in /proc/mtd"
done

# --- 3. SD-карта -------------------------------------------------------------
is_mounted() {
	awk -v m="$1" '$2 == m { found = 1 } END { exit !found }' /proc/mounts
}
mkdir -p "$MNT"
is_mounted "$MNT" || { modprobe vfat 2>/dev/null || true; mount -t vfat -o ro "$SD_DEV" "$MNT" || die "cannot mount $SD_DEV"; }

# --- 4. Файлы, сигнатуры и размеры -------------------------------------------
sig() { dd if="$MNT/$1" bs=1 count="$2" 2>/dev/null | md5sum | cut -d' ' -f1; }
check_sig() {
	[ "$(sig "$1" "$2")" = "$3" ] || die "file $1 does not look like the expected one ($4)"
}
file_size() { wc -c < "$MNT/$1"; }
part_size() { printf '%d' "$((0x$(mtd_size "$1")))"; }
check_size() {
	[ "$(file_size "$1")" -le "$2" ] ||
		die "$1 ($(file_size "$1") B) is larger than partition ($2 B)"
}

for f in "$FILE_SPL" "$FILE_UBOOT" "$FILE_KERNEL"; do
	[ -f "$MNT/$f" ] || die "missing file $f on the SD card"
done

# SPL должен уметь читать NAND с on-die ECC: строка драйвера Micron.
spl_has_string() { grep -q "$1" "$MNT/$FILE_SPL"; }
if [ "$MODE" = full ] && [ "$FORCE" != 1 ]; then
	if ! spl_has_string "$SPL_REQUIRED_STRING"; then
		die "${FILE_SPL} has no NAND driver: NAND boot is impossible (use --force only for recovery)"
	fi
fi

if [ "$MODE" = full ]; then
	check_sig "$FILE_SPL" "$SIG_BYTES" "$MD5_FSBL" "FSBL start"
	check_sig "$FILE_UBOOT" "$SIG_BYTES" "$MD5_UIMAGE" "uImage header"
	check_sig "$FILE_KERNEL" "$SIG_BYTES" "$MD5_FIT" "FIT"
	check_size "$FILE_SPL" "$(part_size "$PART_BOOT")"
	check_size "$FILE_UBOOT" "$(part_size "$PART_UBOOT")"
	check_size "$FILE_KERNEL" "$(part_size "$PART_KERNEL")"
fi

# Оценка размера корня: каталоги работающей системы без псевдо-ФС и временных.
rootfs_size="$(du -sk /bin /sbin /usr /lib /etc /var /home /root /opt /srv /myscripts 2>/dev/null |
	awk '{ s += $1 } END { printf "%d", s * 1024 }')"
rootfs_part="$(part_size "$PART_ROOTFS")"
[ "$rootfs_size" -le "$rootfs_part" ] ||
	die "system ($rootfs_size B) does not fit into the rootfs partition ($rootfs_part B)"

log "mode=$MODE dry-run=$DRY_RUN"
log "partitions: $(for p in $PARTS; do printf '%s=mtd%s ' "$p" "$(mtd_idx "$p")"; done)"
log "rootfs: $rootfs_size B, partition $rootfs_part B"
log "kernel image: $(file_size "$FILE_KERNEL") B, partition $(part_size "$PART_KERNEL") B"

# --- 5. Пробный запуск -------------------------------------------------------
if [ "$DRY_RUN" = 1 ]; then
	printf '%s|%s|%s\n' "$MODE" "$(date +%s)" "$rootfs_size" > "$STAMP"
	log "plan verified, stamp created; nothing was written"
	umount "$MNT" 2>/dev/null || true
	exit 0
fi

# --- 6. Метка dry-run --------------------------------------------------------
if [ "$FORCE" != 1 ]; then
	[ -f "$STAMP" ] || die "run --dry-run first"
	IFS='|' read -r s_mode s_time s_rom < "$STAMP"
	[ "$s_mode" = "$MODE" ] || die "stamp belongs to another mode"
	[ "$s_rom" = "$rootfs_size" ] || die "stamp belongs to another rootfs size"
	[ $(( $(date +%s) - s_time )) -le "$STAMP_TTL" ] ||
		die "stamp expired (${STAMP_TTL} s), repeat --dry-run"
fi

# --- 7. Подтверждение --------------------------------------------------------
if [ "$YES" != 1 ]; then
	printf 'Type INSTALL to confirm: '
	read -r ans
	[ "$ans" = "INSTALL" ] || die "cancelled"
fi

# --- 8. Блокировка -----------------------------------------------------------
exec 9>"$LOCK"
flock -n 9 || die "another nand_install is already running"

# --- 9. Запись корневой ФС (первый этап) -------------------------------------
rootfs_mtd="$(mtd_idx "$PART_ROOTFS")"
log "writing the root filesystem to UBI (mtd$rootfs_mtd)"
ubidetach -m "$rootfs_mtd" 2>/dev/null || true
ubiformat "/dev/mtd$rootfs_mtd" -y || die "ubiformat failed"
ubiattach -m "$rootfs_mtd" -d "$UBI_INDEX" || die "ubiattach failed"
ubimkvol "/dev/${UBI_DEV}" -N "$UBI_VOLUME" -m || die "ubimkvol failed"
mkdir -p "$UBI_MNT"
mount -t ubifs "${UBI_DEV}:${UBI_VOLUME}" "$UBI_MNT" || die "cannot mount the new UBI volume"
# Копируем работающий корень без псевдо-ФС, временных каталогов и журналов.
tar -C / \
	--exclude=./proc --exclude=./sys --exclude=./dev --exclude=./run \
	--exclude=./tmp --exclude=./mnt --exclude=./var/log --exclude=./var/cache \
	--exclude=./var/tmp --exclude=./root/.ash_history \
	-cf - . | tar -C "$UBI_MNT" -xf - || die "copying the root filesystem failed"
mkdir -p "$UBI_MNT/proc" "$UBI_MNT/sys" "$UBI_MNT/dev" "$UBI_MNT/run" "$UBI_MNT/tmp" "$UBI_MNT/mnt" "$UBI_MNT/var/log" "$UBI_MNT/var/cache"
chmod 1777 "$UBI_MNT/tmp"
sync
umount "$UBI_MNT" || die "cannot unmount the new UBI volume"
ubidetach -m "$rootfs_mtd" || die "ubidetach failed"
log "root filesystem written"

# --- 10. Загрузчик и ядро (второй этап) --------------------------------------
# Образ дополняется 0xFF до целого блока стирания: блок пишется целиком
# через on-die ECC, как это делает проверенный mtd write; хвостовые страницы
# блока не остаются стёртыми.
pad_to_eraseblock() {
	src="$1"; dst="$2"
	size="$(wc -c < "$src")"
	rem=$((size % ERASE_BLOCK))
	cp "$src" "$dst"
	if [ "$rem" -ne 0 ]; then
		need=$((ERASE_BLOCK - rem))
		dd if=/dev/zero bs="$need" count=1 2>/dev/null | tr '\000' '\377' >> "$dst"
	fi
}

erase_part() {
	part="$1"; idx="$(mtd_idx "$part")"
	flash_erase "/dev/mtd$idx" 0 0 >/dev/null || die "flash_erase $part failed"
}

write_part() {
	part="$1"; file="$2"; offs="${3:-0}"
	idx="$(mtd_idx "$part")"
	padded="${PAD_PREFIX}${part}.bin"
	pad_to_eraseblock "$MNT/$file" "$padded"
	log "writing $file to $part (mtd$idx) at offset 0x$(printf '%x' "$offs")"
	if [ "$offs" -eq 0 ]; then
		nandwrite -p "/dev/mtd$idx" "$padded" || die "nandwrite $part failed"
	else
		nandwrite -p -s "$offs" "/dev/mtd$idx" "$padded" || die "nandwrite $part failed"
	fi
	rm -f "$padded"
}

verify_mtd() {
	part="$1"; file="$2"; offs="${3:-0}"; idx="$(mtd_idx "$part")"
	size="$(file_size "$file")"
	verify="${VERIFY_PREFIX}${part}.bin"
	if [ "$offs" -eq 0 ]; then
		nanddump -l "$size" -f "$verify" "/dev/mtd$idx" || die "nanddump $part failed"
	else
		nanddump -s "$offs" -l "$size" -f "$verify" "/dev/mtd$idx" || die "nanddump $part failed"
	fi
	cmp -s "$MNT/$file" "$verify" || die "verify $part failed: content differs"
	rm -f "$verify"
}

if [ "$MODE" = full ]; then
	uboot_idx="$(mtd_idx "$PART_UBOOT")"
	uboot_pad="${PAD_PREFIX}${PART_UBOOT}.bin"
	pad_to_eraseblock "$MNT/$FILE_UBOOT" "$uboot_pad"
	uboot_pad_size="$(wc -c < "$uboot_pad")"
	uboot_part="$(part_size "$PART_UBOOT")"
	[ $((UBOOT_REDUND_OFFSET + uboot_pad_size)) -le "$uboot_part" ] ||
		die "${FILE_UBOOT} does not fit into the redundant slot"
	erase_part "$PART_BOOT"
	write_part "$PART_BOOT" "$FILE_SPL"
	erase_part "$PART_UBOOT"
	log "writing ${FILE_UBOOT} to ${PART_UBOOT} (mtd$uboot_idx), primary and redundant copies"
	nandwrite -p "/dev/mtd$uboot_idx" "$uboot_pad" || die "nandwrite uboot failed"
	nandwrite -p -s "$UBOOT_REDUND_OFFSET" "/dev/mtd$uboot_idx" "$uboot_pad" || die "nandwrite uboot redundant failed"
	rm -f "$uboot_pad"
	erase_part "$PART_KERNEL"
	write_part "$PART_KERNEL" "$FILE_KERNEL"
	sync
	verify_mtd "$PART_BOOT" "$FILE_SPL"
	verify_mtd "$PART_UBOOT" "$FILE_UBOOT"
	verify_mtd "$PART_UBOOT" "$FILE_UBOOT" "$UBOOT_REDUND_OFFSET"
	verify_mtd "$PART_KERNEL" "$FILE_KERNEL"
	log "bootloader and kernel written and verified"
fi

umount "$MNT" 2>/dev/null || true
log "done: files are written and verified"
log "note: switch the jumpers to NAND (0 1 0 0), remove the SD card and power on"
log "      if boot fails, boot from the SD card again and see docs/03_nand_install.md"
