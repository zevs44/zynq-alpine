#!/bin/sh
# run_diag.sh — диагностика платы от передачи управления U-Boot до служб Alpine.
# Шаблон: build_rootfs.sh подставляет значения env и ставит /myscripts/run_diag_boot.sh.
# Запуск на плате: sh /myscripts/run_diag_boot.sh [--no-network] [--quick]
# Вывод: консоль UART и /var/log/board-diag-<ГГГГММДД>-<ЧЧММСС>.log.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -u

# Идентификаторы платы и образа. run_diag.sh — шаблон: build_rootfs.sh
# подставляет значения scripts/*.env вместо плейсхолдеров @ИМЯ@ при установке
# в образ (/myscripts/run_diag_boot.sh), поэтому на плате скрипт остаётся
# отдельным файлом без env.sh (BL-014).
DIAG_TITLE="@ROOTFS_DIAG_TITLE@"
CONSOLE_TTY="@ROOTFS_CONSOLE_TTY@"
SD_BLOCK="@SD_BLOCK_DEVICE@"
SD_ROOT_DEVICE="@SD_ROOT_DEVICE@"
SD_ROOT_MARK="${SD_ROOT_DEVICE#/dev/}"
SD_BOOT_PART="@SD_BOOT_DEVICE@"
NAND_ROOT_MTD="@NAND_ROOT_MTD@"
NAND_ROOT_UBI="@NAND_ROOT_UBI@"
NAND_ROOT_PATTERN="@NAND_ROOT_PATTERN@"
NAND_PARTITION_MARKER="@NAND_UBOOT_ENV_PARTITION@"
FAT_LABEL="@FAT_LABEL@"
ROOT_LABEL="@ROOT_LABEL@"
INITRAMFS_NAME="@KERNEL_INITRAMFS_NAME@"
SD_HOST_MODULE="@KERNEL_SD_HOST_MODULE@"
DIAG_SCRIPT_PATH="@ROOTFS_DIAG_PATH@"
DIAG_SCRIPT_NAME="${DIAG_SCRIPT_PATH##*/}"
FIT_IMAGE="@FIT_FILE_NAME@"
UENV_FILE="@FAT_UENV_TARGET@"
BOOT_FILES="@FAT_BOOT_CHECK_FILES@"
DNS_TEST_HOST="@ALPINE_DNS_TEST_HOST@"
ZYNQ_COMPATIBLE="xlnx,zynq-7000"
SDHCI_NODE="sdhci@e0100000"
MAC_SERVICE="@ROOTFS_MAC_SERVICE@"
MAC_FILE="@ROOTFS_MAC_FILE@"
ETH_IFACE="@ROOTFS_ETH@"
MIN_RAM_KB=380000

NETWORK=1
QUICK=0
QEMU=0
BOOT_SRC=unknown
ROOT_LINE=""
DT_DIR=""

usage() {
  printf '%s\n' "Usage: ${DIAG_SCRIPT_NAME} [--no-network] [--quick] [--qemu]"
  printf '%s\n' "  --no-network  skip ping, DNS and apk update checks"
  printf '%s\n' "  --quick       skip the boot partition mount and the full dmesg dump"
  printf '%s\n' "  --qemu        check image contents only; board checks are skipped"
}

for arg in "$@"; do
  case "$arg" in
    --no-network) NETWORK=0 ;;
    --quick) QUICK=1 ;;
    --qemu) QEMU=1 ;;
    --help|-h) usage; exit 0 ;;
    *)
      printf 'ERROR: unknown option: %s\n' "$arg" >&2
      usage >&2
      exit 2
      ;;
  esac
done

if [ "$(id -u)" -eq 0 ] && [ -w /var/log ]; then
  LOG_DIR=/var/log
elif [ -w /tmp ]; then
  LOG_DIR=/tmp
else
  printf '%s\n' "ERROR: no writable log directory" >&2
  exit 2
fi

STAMP=$(date -u +%Y%m%d-%H%M%S)
LOG="$LOG_DIR/board-diag-$STAMP.log"
LATEST="$LOG_DIR/board-diag-latest.log"
DMESG_LOG="$LOG_DIR/board-diag-dmesg-$STAMP.log"
BOOT_MNT=/mnt/bootdiag

PASS=0
FAIL=0
SKIP=0

: > "$LOG" || {
  printf 'ERROR: cannot write %s\n' "$LOG" >&2
  exit 2
}
ln -sf "$LOG" "$LATEST" 2>/dev/null || true

cleanup() {
  if grep -q " $BOOT_MNT " /proc/mounts 2>/dev/null; then
    umount "$BOOT_MNT" 2>/dev/null || true
  fi
}
trap cleanup EXIT INT TERM

say() {
  printf '%s\n' "$*"
  printf '%s\n' "$*" >> "$LOG"
}

log_only() {
  printf '%s\n' "$*" >> "$LOG"
}

pass() {
  PASS=$((PASS + 1))
  say "PASS: $1"
}

warn() {
  # BG-001 allows only PASS, FAIL and SKIP; a warning is reported as SKIP.
  SKIP=$((SKIP + 1))
  say "SKIP: $1 (warning)"
}

fail() {
  FAIL=$((FAIL + 1))
  say "FAIL: $1"
}

skip() {
  SKIP=$((SKIP + 1))
  say "SKIP: $1"
}

have() {
  command -v "$1" >/dev/null 2>&1
}

check_file() {
  if [ -f "$1" ]; then
    pass "$2"
  else
    fail "$2 ($1 is missing)"
  fi
}

check_nonempty() {
  if [ -s "$1" ]; then
    pass "$2"
  else
    fail "$2 ($1 is empty or missing)"
  fi
}

check_exec() {
  if [ -x "$1" ]; then
    pass "$2"
  else
    fail "$2 ($1 is not executable)"
  fi
}

section() {
  say ""
  say "== $1"
}

show() {
  desc=$1
  shift
  say ""
  say "-- $desc"
  out=$("$@" 2>&1)
  rc=$?
  if [ -n "$out" ]; then
    printf '%s\n' "$out"
    printf '%s\n' "$out" >> "$LOG"
  fi
  return "$rc"
}

dt_value() {
  tr -d '\000' < "$1" 2>/dev/null
}

dmesg_has() {
  if [ -s "$DMESG_LOG" ]; then
    grep -qE "$1" "$DMESG_LOG"
  else
    dmesg 2>/dev/null | grep -qE "$1"
  fi
}

say "$DIAG_TITLE"
say "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
say "log: $LOG"
if [ "$QEMU" -eq 1 ]; then
  say "mode: qemu image check; board checks are skipped"
else
  ROOT_LINE=$(awk '$2 == "/" { print; exit }' /proc/mounts)
  case "$ROOT_LINE" in
    *${SD_ROOT_MARK}*) BOOT_SRC=sd ;;
    *${NAND_ROOT_PATTERN}*|*ubifs*) BOOT_SRC=nand ;;
  esac
  say "boot source: $BOOT_SRC"
fi
if [ "$(id -u)" -ne 0 ]; then
  warn "not running as root; privileged checks are skipped"
fi

section "0. System identity"
show "uname" uname -a
show "os-release" cat /etc/os-release
show "hostname" hostname
show "uptime" cat /proc/uptime
if [ "$QEMU" -eq 0 ]; then
  if grep -qs " /sys " /proc/mounts; then
    pass "/sys is mounted"
  else
    fail "/sys is not mounted"
  fi
  if grep -qs " /dev/pts " /proc/mounts; then
    pass "/dev/pts is mounted"
  else
    warn "/dev/pts is not mounted (SSH pty may fail)"
  fi
fi
if [ "$QEMU" -eq 1 ]; then
  if have apk; then
    pass "apk is present"
  else
    fail "apk is missing"
  fi
  if have busybox; then
    pass "busybox is present"
  else
    fail "busybox is missing"
  fi
fi

section "1. Boot chain (U-Boot handoff)"
if [ "$QEMU" -eq 1 ]; then
  skip "boot chain checks are skipped in qemu mode"
else
show "kernel command line" cat /proc/cmdline
if grep -q "console=${CONSOLE_TTY}" /proc/cmdline; then
  pass "UART console is ${CONSOLE_TTY}"
else
  warn "console=${CONSOLE_TTY} is not in the kernel command line"
fi
case "$BOOT_SRC" in
  sd)
    if grep -q "root=${SD_ROOT_DEVICE}" /proc/cmdline; then
      pass "kernel command line points to the SD root"
    else
      warn "kernel command line does not point to ${SD_ROOT_DEVICE}"
    fi
    ;;
  nand)
    if grep -q "${NAND_ROOT_MTD}" /proc/cmdline && grep -q "${NAND_ROOT_UBI}" /proc/cmdline; then
      pass "kernel command line points to the NAND root (ubi0:rootfs)"
    else
      warn "kernel command line does not point to the NAND root (${NAND_ROOT_MTD} ${NAND_ROOT_UBI})"
    fi
    ;;
  *)
    warn "root medium is unknown; kernel command line is not checked"
    ;;
esac

if [ -f /proc/device-tree/model ]; then
  DT_DIR=/proc/device-tree
elif [ -f /sys/firmware/devicetree/base/model ]; then
  DT_DIR=/sys/firmware/devicetree/base
fi
if [ -n "$DT_DIR" ]; then
  say "device-tree model: $(dt_value "$DT_DIR/model")"
  pass "device tree is loaded"
else
  fail "device tree model is missing (/proc/device-tree and /sys/firmware/devicetree/base)"
fi
if [ -n "$DT_DIR" ] && [ -f "$DT_DIR/compatible" ]; then
  compat=$(dt_value "$DT_DIR/compatible" | tr '\000' ' ')
  say "device-tree compatible: $compat"
  if printf '%s' "$compat" | grep -q "${ZYNQ_COMPATIBLE}"; then
    pass "SoC compatible string is present"
  else
    warn "SoC compatible string is unexpected"
  fi
else
  warn "device-tree compatible is missing"
fi
if [ -n "$DT_DIR" ] && [ -f "$DT_DIR/chosen/bootargs" ]; then
  say "chosen bootargs: $(dt_value "$DT_DIR/chosen/bootargs")"
fi
fi

section "2. Kernel"
show "kernel release" uname -r
if [ "$QEMU" -eq 1 ]; then
  skip "kernel configuration and module checks are skipped in qemu mode"
else
if [ -r /proc/config.gz ]; then
  show "kernel options" sh -c \
    'zgrep -E "CONFIG_(ARCH_ZYNQ|MACB|MMC_SDHCI_ARASAN|MTD_NAND_PL35X|MTD_UBI|UBIFS_FS)=" /proc/config.gz'
else
  skip "/proc/config.gz is not available"
fi
if [ -d /sys/module ]; then
  if have lsmod; then
    show "loaded modules" lsmod
    if lsmod | grep -qE "pl35x|nand"; then
      pass "NAND driver module is loaded"
    elif [ -r /proc/mtd ]; then
      pass "NAND driver is built into the kernel"
    else
      warn "NAND driver is not available"
    fi
  fi
else
  skip "/sys is not mounted; loaded modules are unavailable"
fi
fi

section "2.1 Kernel messages"
if [ "$QEMU" -eq 1 ]; then
  skip "kernel messages are skipped in qemu mode"
elif [ "$QUICK" -eq 1 ]; then
  skip "full dmesg dump is disabled by --quick"
elif dmesg > "$DMESG_LOG" 2>&1; then
  say "full dmesg: $DMESG_LOG"
  errs=$(grep -Ei "error|fail|panic|oops|denied|timeout" "$DMESG_LOG" | head -n 40)
  if [ -n "$errs" ]; then
    say "-- error-like lines (first 40)"
    say "$errs"
    warn "kernel messages contain error-like lines"
  else
    pass "no error-like lines in dmesg"
  fi
else
  skip "dmesg is not readable"
fi

section "3. Memory and CPU"
if [ "$QEMU" -eq 1 ]; then
  skip "memory and CPU checks are skipped in qemu mode"
else
show "memory" free -m
show "cpu" cat /proc/cpuinfo
if [ -r /proc/meminfo ]; then
  mem_total=$(awk '/MemTotal/ { print $2; exit }' /proc/meminfo)
  case "$mem_total" in
    ''|*[!0-9]*)
      warn "memory size is not readable"
      ;;
    *)
      # Платы бывают с 512 или 1024 Мб: порог 400 Мб принимает оба варианта.
      if [ "$mem_total" -ge "$MIN_RAM_KB" ]; then
        pass "at least 400 MB RAM is detected"
      else
        warn "memory is below 400 MB"
      fi
      ;;
  esac
fi
fi

section "4. Storage"
if [ "$QEMU" -eq 1 ]; then
  skip "storage checks are skipped in qemu mode"
  section "4.1 Image contents (qemu mode)"
  check_file /etc/alpine-release "Alpine release file is present"
  check_nonempty "/boot/${INITRAMFS_NAME}" "initramfs is present"
  if find /lib/modules -name "${SD_HOST_MODULE}.ko*" | grep -q .; then
    pass "SD host module ${SD_HOST_MODULE} is present"
  else
    fail "SD host module ${SD_HOST_MODULE} is missing"
  fi
  check_exec "${DIAG_SCRIPT_PATH}" "diagnostic script is executable"
  if [ -z "$(find /tmp -mindepth 1 -print -quit 2>/dev/null)" ]; then
    pass "/tmp is empty"
  else
    warn "/tmp contains files"
  fi
else
show "block devices" cat /proc/partitions
show "mounts" cat /proc/mounts
show "disk usage" df -h
if have blkid; then
  show "filesystem labels" blkid
  if blkid | grep -q "LABEL=\"${FAT_LABEL}\""; then
    pass "FAT label ${FAT_LABEL} is present"
  else
    warn "FAT label ${FAT_LABEL} is missing"
  fi
  if blkid | grep -q "LABEL=\"${ROOT_LABEL}\""; then
    pass "root label ${ROOT_LABEL} is present"
  else
    warn "root label ${ROOT_LABEL} is missing"
  fi
fi
say "root mount: $ROOT_LINE"
case "$ROOT_LINE" in
  *${SD_ROOT_MARK}*) pass "root is mounted from the SD card" ;;
  *${NAND_ROOT_PATTERN}*|*ubifs*) pass "root is mounted from NAND (ubi0:rootfs)" ;;
  *) fail "root mount source is not recognized: $ROOT_LINE" ;;
esac

SD_PRESENT=0
if [ -d "/sys/block/${SD_BLOCK}" ]; then
  SD_PRESENT=1
  pass "SD card is detected as ${SD_BLOCK}"
elif [ "$BOOT_SRC" = "nand" ]; then
  skip "SD card is not inserted (booting from NAND)"
else
  fail "SD card is not detected: /sys/block/${SD_BLOCK} is missing"
fi

if have blkid; then
  show "filesystem labels" blkid
  if blkid | grep -q "LABEL=\"${FAT_LABEL}\""; then
    pass "FAT label ${FAT_LABEL} is present"
  elif [ "$SD_PRESENT" -eq 1 ]; then
    warn "FAT label ${FAT_LABEL} is missing"
  else
    skip "FAT label ${FAT_LABEL} is missing (no SD card)"
  fi
  if blkid | grep -q "LABEL=\"${ROOT_LABEL}\""; then
    pass "root label ${ROOT_LABEL} is present"
  elif [ "$SD_PRESENT" -eq 1 ]; then
    warn "root label ${ROOT_LABEL} is missing"
  else
    skip "root label ${ROOT_LABEL} is missing (no SD card)"
  fi
fi

if [ "$SD_PRESENT" -eq 1 ]; then
  if [ -r "/sys/block/${SD_BLOCK}/ro" ]; then
    ro=$(cat "/sys/block/${SD_BLOCK}/ro")
    if [ "$ro" = "0" ]; then
      pass "SD card is writable: write protection is not connected (ro=0)"
    else
      warn "SD card reports read-only: ro=$ro"
    fi
  fi
  if dmesg_has "Got CD GPIO"; then
    pass "card detect GPIO is reported by the kernel"
  else
    warn "card detect message is missing from dmesg"
  fi
  if dmesg_has "mmc0:.*SD"; then
    pass "SD card is registered on mmc0"
  else
    warn "mmc0 registration message is missing from dmesg"
  fi
else
  skip "SD card interface checks are skipped: no SD card"
fi
sdhci=""
if [ -n "$DT_DIR" ]; then
  sdhci=$(find "$DT_DIR" -type d -name "${SDHCI_NODE}" 2>/dev/null | head -n 1)
fi
if [ -n "$sdhci" ]; then
  if [ -f "$sdhci/xlnx,has-cd" ]; then
    cd_val=$(od -An -tu1 -N4 "$sdhci/xlnx,has-cd" 2>/dev/null | awk '{ print $4 }')
    if [ "$cd_val" = "1" ]; then
      pass "device tree enables card detect (xlnx,has-cd=1)"
    else
      warn "device tree card detect flag is $cd_val"
    fi
  fi
  if [ -f "$sdhci/xlnx,has-wp" ]; then
    wp_val=$(od -An -tu1 -N4 "$sdhci/xlnx,has-wp" 2>/dev/null | awk '{ print $4 }')
    if [ "$wp_val" = "0" ]; then
      pass "device tree disables write protect (xlnx,has-wp=0)"
    else
      warn "device tree write protect flag is $wp_val"
    fi
  fi
else
  skip "${SDHCI_NODE} node is not found in the device tree"
fi

if [ "$SD_PRESENT" -eq 0 ]; then
  skip "boot partition check is skipped: no SD card"
elif [ "$QUICK" -eq 1 ]; then
  skip "boot partition check is disabled by --quick"
elif [ ! -b "${SD_BOOT_PART}" ]; then
  skip "${SD_BOOT_PART} is missing"
elif grep -q " $BOOT_MNT " /proc/mounts; then
  skip "boot partition is already mounted at $BOOT_MNT"
else
  mkdir -p "$BOOT_MNT"
  if mount -o ro "${SD_BOOT_PART}" "$BOOT_MNT" 2>/dev/null; then
    show "boot partition files" ls -l "$BOOT_MNT"
    for file in $BOOT_FILES; do
      if [ -f "$BOOT_MNT/$file" ]; then
        pass "boot file $file is present"
      else
        fail "boot file $file is missing"
      fi
    done
    if have dumpimage; then
      show "FIT structure" dumpimage -l "$BOOT_MNT/${FIT_IMAGE}"
      if dumpimage -l "$BOOT_MNT/${FIT_IMAGE}" >/dev/null 2>&1; then
        pass "FIT structure is readable"
      else
        fail "FIT structure is invalid"
      fi
    else
      skip "dumpimage is not installed"
    fi
    if grep -q "root=${SD_ROOT_DEVICE}" "$BOOT_MNT/${UENV_FILE}" 2>/dev/null; then
      pass "${UENV_FILE} points to the SD root"
    else
      fail "${UENV_FILE} does not point to the SD root"
    fi
    umount "$BOOT_MNT"
  else
    warn "boot partition cannot be mounted read-only"
  fi
fi
fi

section "5. NAND and MTD"
if [ "$QEMU" -eq 1 ]; then
  skip "NAND checks are skipped in qemu mode"
elif [ -r /proc/mtd ]; then
  show "MTD partitions" cat /proc/mtd
  if grep -q "${NAND_PARTITION_MARKER}" /proc/mtd; then
    pass "NAND partition table is present"
  else
    warn "${NAND_PARTITION_MARKER} partition is not listed"
  fi
  if have mtdinfo; then
    if mtd_out=$(mtdinfo -a 2>&1); then
      log_only "$mtd_out"
      pass "MTD information is readable"
    else
      log_only "$mtd_out"
      warn "mtdinfo failed: $mtd_out"
    fi
  else
    skip "mtdinfo is not installed"
  fi
  if have ubinfo; then
    if ubinfo -a >/dev/null 2>&1; then
      pass "UBI is attached"
    elif [ "$BOOT_SRC" = "nand" ]; then
      warn "ubinfo cannot read UBI although the root is UBIFS"
    else
      skip "UBI is not attached"
    fi
  fi
else
  warn "NAND is not visible: /proc/mtd is missing"
fi

section "6. Network"
if [ "$QEMU" -eq 1 ]; then
  skip "network checks are skipped in qemu mode"
elif [ "$NETWORK" -eq 0 ]; then
  skip "network checks disabled by --no-network"
else
  if have ip; then
    show "addresses" ip addr show
    show "routes" ip route show
  else
    show "interfaces" ifconfig -a
  fi
  show "resolver" cat /etc/resolv.conf

  if have ip; then
    gw=$(ip route show 2>/dev/null | awk '/^default/ { print $3; exit }')
  else
    gw=$(route -n 2>/dev/null | awk '$1 == "0.0.0.0" { print $2; exit }')
  fi
  if [ -n "$gw" ]; then
    if ping -c 3 -W 3 "$gw" >/dev/null 2>&1; then
      pass "gateway $gw responds to ping"
    else
      fail "gateway $gw does not respond"
    fi
  else
    fail "default gateway is not configured"
  fi

  if have nslookup; then
    if nslookup "${DNS_TEST_HOST}" >/dev/null 2>&1; then
      pass "DNS resolves ${DNS_TEST_HOST}"
    else
      fail "DNS does not resolve ${DNS_TEST_HOST}"
    fi
  else
    skip "nslookup is not installed"
  fi

  apk_log="$LOG_DIR/apk-update-$STAMP.log"
  if apk update --no-progress > "$apk_log" 2>&1; then
    pass "apk update succeeded"
  else
    # Временный сбой зеркала или сети не должен прятать результат: одна
    # повторная попытка, вывод при отказе печатается в консоль.
    sleep 3
    if apk update --no-progress >> "$apk_log" 2>&1; then
      pass "apk update succeeded after retry"
    else
      fail "apk update failed"
      say "-- apk update output (last 15 lines)"
      say "$(tail -n 15 "$apk_log")"
    fi
  fi
  say "apk update log: $apk_log"
  log_only "apk update output:"
  while IFS= read -r line; do
    log_only "$line"
  done < "$apk_log"
fi

section "7. Services and access"
if [ "$QEMU" -eq 1 ]; then
  skip "service runtime checks are skipped in qemu mode"
  if grep -q "${CONSOLE_TTY}" /etc/inittab; then
    pass "getty is configured on ${CONSOLE_TTY}"
  else
    fail "getty is not configured on ${CONSOLE_TTY}"
  fi
  check_file /etc/init.d/dropbear "dropbear service script is present"
  if [ -r /etc/shadow ]; then
    root_hash=$(awk -F: '$1 == "root" { print $2; exit }' /etc/shadow)
    if [ -e /etc/root-empty ]; then
      skip "root login has no password (debug image)"
    else
      case "$root_hash" in
        ''|'!'*|'*'*) fail "root password is not set" ;;
        *) pass "root password is set" ;;
      esac
    fi
  fi
else
if have rc-status; then
  show "openrc status" rc-status --all
fi
if grep -q "${CONSOLE_TTY}" /etc/inittab; then
  pass "getty is configured on ${CONSOLE_TTY}"
else
  fail "getty is not configured on ${CONSOLE_TTY}"
fi
if rc-service dropbear status >/dev/null 2>&1; then
  pass "dropbear is running"
else
  fail "dropbear is not running"
fi
key_found=0
for key in /etc/dropbear/dropbear_*_host_key; do
  if [ -f "$key" ]; then
    key_found=1
  fi
done
if [ "$key_found" -eq 1 ]; then
  pass "dropbear host keys exist"
else
  warn "dropbear host keys are missing"
fi
if rc-service "${MAC_SERVICE}" status >/dev/null 2>&1; then
  pass "${MAC_SERVICE} is running"
else
  warn "${MAC_SERVICE} is not running"
fi
if [ -s "${MAC_FILE}" ]; then
  want_mac=$(cat "${MAC_FILE}")
  cur_mac=""
  if [ -r "/sys/class/net/${ETH_IFACE}/address" ]; then
    cur_mac=$(cat "/sys/class/net/${ETH_IFACE}/address")
  fi
  if [ "$cur_mac" = "$want_mac" ]; then
    pass "${ETH_IFACE} MAC is the persistent address $want_mac"
  else
    warn "${ETH_IFACE} MAC $cur_mac differs from ${MAC_FILE} $want_mac"
  fi
else
  warn "${MAC_FILE} is missing"
fi
if [ -r /etc/shadow ]; then
  root_hash=$(awk -F: '$1 == "root" { print $2; exit }' /etc/shadow)
  if [ -e /etc/root-empty ]; then
    skip "root login has no password (debug image)"
  else
    case "$root_hash" in
      ''|'!'*|'*'*) fail "root password is not set" ;;
      *) pass "root password is set" ;;
    esac
  fi
fi
if have netstat; then
  show "listening sockets" netstat -lntu
fi
show "processes" ps
fi

section "8. Time"
show "date" date
show "date (UTC)" date -u
if [ -f /etc/timezone ]; then
  show "timezone" cat /etc/timezone
  pass "timezone is set"
else
  skip "timezone is not set"
fi
year=$(date +%Y)
if [ "$year" -ge 2025 ]; then
  pass "system clock is plausible (year $year)"
else
  fail "system clock is not synchronized (year $year)"
fi
if [ "$QEMU" -eq 1 ]; then
  skip "NTP runtime check is skipped in qemu mode"
elif have chronyc; then
  if track="$(chronyc tracking 2>/dev/null)" && printf '%s\n' "$track" | grep -q "Reference ID"; then
    say ""
    say "-- chrony tracking"
    printf '%s\n' "$track"
    pass "NTP is synchronized"
  else
    warn "chronyc tracking is unavailable on this board; see the date check"
  fi
else
  skip "chrony is not installed"
fi
if have hwclock; then
  show "hardware clock" hwclock -r
else
  skip "hwclock is not installed"
fi

section "Summary"
say "TOTAL pass=$PASS fail=$FAIL skip=$SKIP"
say "log: $LOG"
say "dmesg: $DMESG_LOG"
if [ "$FAIL" -eq 0 ]; then
  say "RESULT: PASS"
  exit 0
fi
say "RESULT: FAIL"
exit 1
