#!/bin/sh
# 12_nand_install.sh — записать Alpine из SD-карты во внутреннюю NAND платы.
#
# Запускается на плате, загруженной с SD-карты. Порядок проверок и защит:
# проверки -> пробный запуск с меткой -> подтверждение -> блокировка -> запись
# корня в UBI -> запись загрузчика и ядра -> проверка чтением.
# Схема: UBIFS-том rootfs (ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs),
# загрузчик — uboot.bin пары author, окружение — uboot_env_nand.bin,
# ядро — fit.nand.itb (FIT без initramfs) в разделе kernel.
#
# Использование: nand_install [--full|--system] [--dry-run] [--yes] [--force]
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -eu

SD_DEV=/dev/mmcblk0p1
MNT=/mnt/sdboot
UBI_MNT=/mnt/ubi
PARTS="boot uboot fpga uboot_env kernel rootfs"
PART_BOOT=524288
PART_UBOOT=2621440
PART_ENV=524288
PART_KERNEL=10485760

# md5 первых байт файлов: BusyBox умеет md5sum, но не od.
MD5_FSBL=cd91ce4084b5a93c1399a772c9774a99     # fe ff ff ea — начало FSBL
MD5_UIMAGE=5f17afccbf287522dacddc0d09e4e03f   # 27 05 19 56 — uImage
MD5_FIT=51ac24e042ded1e5a13eed50d144d16b      # d0 0d fe ed — FIT

LOG=/tmp/nand_install.log
STAMP=/tmp/nand_install.ok
LOCK=/tmp/nand_install.lock
STAMP_TTL=600

MODE=full
DRY_RUN=0
YES=0
FORCE=0

log() { printf '%s %s\n' "$(date '+%H:%M:%S')" "$*" | tee -a "$LOG"; }
die() { printf 'ERROR: %s\n' "$*" | tee -a "$LOG" >&2; exit 1; }

usage() {
	cat <<EOF
Usage: nand_install [--full|--system] [--dry-run] [--yes] [--force]

  --full      write everything: rootfs, bootloader, environment and kernel (default)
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
	*root=ubi*) die "system booted from NAND — writing would damage it; boot from the SD card" ;;
	*root=/dev/mmcblk*) ;;
	*) die "system is not booted from the SD card (/proc/cmdline has no root=/dev/mmcblk*)" ;;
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

for f in boot.bin uboot.bin uboot_env_nand.bin fit.nand.itb; do
	[ -f "$MNT/$f" ] || die "missing file $f on the SD card"
done

# SPL должен уметь читать NAND с on-die ECC: Micron 2c:da.
spl_has_string() { grep -q "$1" "$MNT/boot.bin"; }
if [ "$MODE" = full ] && [ "$FORCE" != 1 ]; then
	if ! spl_has_string "OnDie ECC" && ! spl_has_string "Micron on-die ECC"; then
		die "boot.bin has no NAND driver: NAND boot is impossible (use --force only for recovery)"
	fi
fi

if [ "$MODE" = full ]; then
	check_sig boot.bin 4 "$MD5_FSBL" "FSBL start"
	check_sig uboot.bin 4 "$MD5_UIMAGE" "uImage header"
	check_sig fit.nand.itb 4 "$MD5_FIT" "FIT"
	check_size boot.bin "$PART_BOOT"
	check_size uboot.bin "$PART_UBOOT"
	check_size uboot_env_nand.bin "$PART_ENV"
	check_size fit.nand.itb "$PART_KERNEL"
fi

# Оценка размера корня: каталоги работающей системы без псевдо-ФС и временных.
rootfs_size="$(du -sk /bin /sbin /usr /lib /etc /var /home /root /opt /srv /myscripts 2>/dev/null |
	awk '{ s += $1 } END { printf "%d", s * 1024 }')"
rootfs_part="$(part_size rootfs)"
[ "$rootfs_size" -le "$rootfs_part" ] ||
	die "system ($rootfs_size B) does not fit into the rootfs partition ($rootfs_part B)"

log "mode=$MODE dry-run=$DRY_RUN"
log "partitions: $(for p in $PARTS; do printf '%s=mtd%s ' "$p" "$(mtd_idx "$p")"; done)"
log "rootfs: $rootfs_size B, partition $rootfs_part B"
log "kernel image: $(file_size fit.nand.itb) B, partition $PART_KERNEL B"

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
rootfs_mtd="$(mtd_idx rootfs)"
log "writing the root filesystem to UBI (mtd$rootfs_mtd)"
ubidetach -m "$rootfs_mtd" 2>/dev/null || true
ubiformat "/dev/mtd$rootfs_mtd" -y || die "ubiformat failed"
ubiattach -m "$rootfs_mtd" -d 0 || die "ubiattach failed"
ubimkvol /dev/ubi0 -N rootfs -m || die "ubimkvol failed"
mkdir -p "$UBI_MNT"
mount -t ubifs ubi0:rootfs "$UBI_MNT" || die "cannot mount the new UBI volume"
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
write_mtd() {
	part="$1"; file="$2"; idx="$(mtd_idx "$part")"
	log "writing $file to $part (mtd$idx)"
	flash_erase "/dev/mtd$idx" 0 0 >/dev/null || die "flash_erase $part failed"
	nandwrite -p "/dev/mtd$idx" "$MNT/$file" || die "nandwrite $part failed"
}

verify_mtd() {
	part="$1"; file="$2"; idx="$(mtd_idx "$part")"
	size="$(file_size "$file")"
	nanddump -l "$size" -f "/tmp/verify_$part.bin" "/dev/mtd$idx" || die "nanddump $part failed"
	cmp -s "$MNT/$file" "/tmp/verify_$part.bin" || die "verify $part failed: content differs"
	rm -f "/tmp/verify_$part.bin"
}

if [ "$MODE" = full ]; then
	write_mtd boot boot.bin
	write_mtd uboot uboot.bin
	write_mtd uboot_env uboot_env_nand.bin
	write_mtd kernel fit.nand.itb
	sync
	verify_mtd boot boot.bin
	verify_mtd uboot uboot.bin
	verify_mtd uboot_env uboot_env_nand.bin
	verify_mtd kernel fit.nand.itb
	log "bootloader, environment and kernel written and verified"
fi

umount "$MNT" 2>/dev/null || true
log "done: files are written and verified"
log "note: switch the jumpers to NAND (0 1 0 0), remove the SD card and power on"
log "      if boot fails, boot from the SD card again and see docs/03_nand_install.md"
