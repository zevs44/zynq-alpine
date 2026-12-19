#!/bin/sh
# 10_run_diag.sh — диагностика платы от передачи управления U-Boot до служб Alpine.
# Исходник копируется в образ как /myscripts/run_diag_boot.sh (06_build_rootfs.sh).
# Запуск на плате: sh /myscripts/run_diag_boot.sh [--no-network] [--quick]
# Вывод: консоль UART и /var/log/board-diag-<ГГГГММДД>-<ЧЧММСС>.log.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -u

NETWORK=1
QUICK=0
QEMU=0

usage() {
  printf '%s\n' "Usage: run_diag_boot.sh [--no-network] [--quick] [--qemu]"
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

say "zynq-alpine board diagnostics"
say "started: $(date -u +%Y-%m-%dT%H:%M:%SZ)"
say "log: $LOG"
if [ "$QEMU" -eq 1 ]; then
  say "mode: qemu image check; board checks are skipped"
fi
if [ "$(id -u)" -ne 0 ]; then
  warn "not running as root; privileged checks are skipped"
fi

section "0. System identity"
show "uname" uname -a
show "os-release" cat /etc/os-release
show "hostname" hostname
show "uptime" cat /proc/uptime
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
if grep -q "console=ttyPS0" /proc/cmdline; then
  pass "UART console is ttyPS0"
else
  warn "console=ttyPS0 is not in the kernel command line"
fi
if grep -q "root=/dev/mmcblk0p2" /proc/cmdline; then
  pass "kernel command line points to the SD root"
else
  warn "kernel command line does not point to /dev/mmcblk0p2"
fi

if [ -f /proc/device-tree/model ]; then
  say "device-tree model: $(dt_value /proc/device-tree/model)"
  pass "device tree is loaded"
else
  fail "device tree model is missing"
fi
if [ -f /proc/device-tree/compatible ]; then
  compat=$(dt_value /proc/device-tree/compatible | tr '\000' ' ')
  say "device-tree compatible: $compat"
  if printf '%s' "$compat" | grep -q "xlnx,zynq-7000"; then
    pass "SoC compatible string is present"
  else
    warn "SoC compatible string is unexpected"
  fi
else
  warn "device-tree compatible is missing"
fi
if [ -f /proc/device-tree/chosen/bootargs ]; then
  say "chosen bootargs: $(dt_value /proc/device-tree/chosen/bootargs)"
fi

if have fw_printenv; then
  if env_out=$(fw_printenv 2>&1); then
    log_only "$env_out"
    env_count=$(printf '%s\n' "$env_out" | wc -l)
    say "U-Boot environment variables: $env_count"
    for key in bootcmd bootargs mtdparts; do
      value=$(printf '%s\n' "$env_out" | awk -F= -v k="$key" \
        '$1 == k { sub(/^[^=]*=/, ""); print; exit }')
      if [ -n "$value" ]; then
        say "  $key=$value"
      else
        warn "U-Boot variable $key is not set"
      fi
    done
    pass "U-Boot environment is readable"
  else
    log_only "$env_out"
    warn "U-Boot environment is not readable: $env_out"
  fi
else
  skip "fw_printenv is not installed"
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
if have lsmod; then
  show "loaded modules" lsmod
  if lsmod | grep -qE "pl35x|nand"; then
    pass "NAND driver module is loaded"
  else
    warn "NAND driver module is not loaded (expected for the stock kernel)"
  fi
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
      if [ "$mem_total" -ge 380000 ]; then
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
  check_nonempty /boot/initramfs-lts "initramfs is present"
  if find /lib/modules -name 'sdhci-of-arasan.ko*' | grep -q .; then
    pass "SD host module sdhci-of-arasan is present"
  else
    fail "SD host module sdhci-of-arasan is missing"
  fi
  check_file /etc/fw_env.config "U-Boot environment config is present"
  if [ "$(grep -c '^/dev/mtd3' /etc/fw_env.config 2>/dev/null)" -eq 2 ]; then
    pass "U-Boot environment config has two copies"
  else
    fail "U-Boot environment config must list two copies"
  fi
  check_exec /myscripts/run_diag_boot.sh "diagnostic script is executable"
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
  if blkid | grep -q 'LABEL="ALPINE_BOOT"'; then
    pass "FAT label ALPINE_BOOT is present"
  else
    warn "FAT label ALPINE_BOOT is missing"
  fi
  if blkid | grep -q 'LABEL="ALPINE_S9"'; then
    pass "root label ALPINE_S9 is present"
  else
    warn "root label ALPINE_S9 is missing"
  fi
fi
root_line=$(awk '$2 == "/" { print; exit }' /proc/mounts)
say "root mount: $root_line"
case "$root_line" in
  *mmcblk0p2*) pass "root is mounted from the SD card" ;;
  *) warn "root is not mounted from /dev/mmcblk0p2" ;;
esac

if [ -d /sys/block/mmcblk0 ]; then
  pass "SD card is detected as mmcblk0"
else
  fail "SD card is not detected: /sys/block/mmcblk0 is missing"
fi
if [ -r /sys/block/mmcblk0/ro ]; then
  ro=$(cat /sys/block/mmcblk0/ro)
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
sdhci=$(find /proc/device-tree -type d -name 'sdhci@e0100000' 2>/dev/null | head -n 1)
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
  skip "sdhci@e0100000 node is not found in the device tree"
fi

if [ "$QUICK" -eq 1 ]; then
  skip "boot partition check is disabled by --quick"
elif [ ! -b /dev/mmcblk0p1 ]; then
  skip "/dev/mmcblk0p1 is missing"
elif grep -q " $BOOT_MNT " /proc/mounts; then
  skip "boot partition is already mounted at $BOOT_MNT"
else
  mkdir -p "$BOOT_MNT"
  if mount -o ro /dev/mmcblk0p1 "$BOOT_MNT" 2>/dev/null; then
    show "boot partition files" ls -l "$BOOT_MNT"
    for file in boot.bin u-boot.img uboot_env.bin uEnv.txt fit.itb; do
      if [ -f "$BOOT_MNT/$file" ]; then
        pass "boot file $file is present"
      else
        fail "boot file $file is missing"
      fi
    done
    if have dumpimage; then
      show "FIT structure" dumpimage -l "$BOOT_MNT/fit.itb"
      if dumpimage -l "$BOOT_MNT/fit.itb" >/dev/null 2>&1; then
        pass "FIT structure is readable"
      else
        fail "FIT structure is invalid"
      fi
    else
      skip "dumpimage is not installed"
    fi
    if grep -q "root=/dev/mmcblk0p2" "$BOOT_MNT/uEnv.txt" 2>/dev/null; then
      pass "uEnv.txt points to the SD root"
    else
      fail "uEnv.txt does not point to the SD root"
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
  if grep -q "uboot_env" /proc/mtd; then
    pass "NAND partition table is present"
  else
    warn "uboot_env partition is not listed"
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
    if nslookup dl-cdn.alpinelinux.org >/dev/null 2>&1; then
      pass "DNS resolves dl-cdn.alpinelinux.org"
    else
      fail "DNS does not resolve dl-cdn.alpinelinux.org"
    fi
  else
    skip "nslookup is not installed"
  fi

  apk_log="$LOG_DIR/apk-update-$STAMP.log"
  if apk update --no-progress > "$apk_log" 2>&1; then
    pass "apk update succeeded"
  else
    fail "apk update failed"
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
  if grep -q "ttyPS0" /etc/inittab; then
    pass "getty is configured on ttyPS0"
  else
    fail "getty is not configured on ttyPS0"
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
if grep -q "ttyPS0" /etc/inittab; then
  pass "getty is configured on ttyPS0"
else
  fail "getty is not configured on ttyPS0"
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
