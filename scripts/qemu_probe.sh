#!/bin/sh
# qemu_probe.sh — ставит закреплённый пакет QEMU и проверяет его версию (BL-030).
# Запуск: scripts/qemu_probe.sh <qemu-user|qemu-system-arm> [дополнительные пакеты apt]
# Имена пакетов, версии и машина qemu заданы в scripts/tooling.env; образ
# раннера фиксирован (ubuntu-26.04). Сообщения — по-английски (WC-006).

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

PACKAGE="${1:-}"
if [ -z "$PACKAGE" ]; then
  echo "usage: $0 <${QEMU_USER_PACKAGE}|${QEMU_SYSTEM_ARM_PACKAGE}> [packages...]" >&2
  exit 2
fi
shift

case "$PACKAGE" in
  "$QEMU_USER_PACKAGE")
    version="$QEMU_USER_VERSION"
    machine=""
    ;;
  "$QEMU_SYSTEM_ARM_PACKAGE")
    version="$QEMU_SYSTEM_ARM_VERSION"
    machine="$QEMU_SYSTEM_ARM_MACHINE"
    ;;
  *)
    echo "ERROR: unknown qemu package: ${PACKAGE}" >&2
    exit 2
    ;;
esac

sudo apt-get update -qq
if ! sudo apt-get install -y -qq "${PACKAGE}=${version}" "$@"; then
  echo "ERROR: ${PACKAGE} ${version} is not available" >&2
  apt-cache madison "$PACKAGE" >&2 || true
  exit 1
fi

# shellcheck disable=SC1091
. /etc/os-release
installed="$(dpkg-query -W -f='${Version}' "$PACKAGE" 2>/dev/null || true)"
echo "OK: runner ${PRETTY_NAME:-unknown}, ${PACKAGE} package ${installed}"

if [ "$PACKAGE" = "$QEMU_SYSTEM_ARM_PACKAGE" ]; then
  bin="$(command -v "$PACKAGE" || true)"
else
  bin="$(command -v qemu-arm-static 2>/dev/null || command -v qemu-arm 2>/dev/null || true)"
fi
if [ -z "$bin" ] || [ ! -x "$bin" ]; then
  echo "ERROR: ${PACKAGE} ${version} probe failed: binary is missing" >&2
  exit 1
fi
if ! out="$("$bin" --version 2>&1)"; then
  echo "ERROR: ${PACKAGE} ${version} probe failed: ${out}" >&2
  exit 1
fi
printf '%s\n' "${out}"
case "${out}" in
  *"version ${QEMU_EXPECTED_VERSION}"*) ;;
  *)
    echo "ERROR: ${PACKAGE} ${version} probe failed: unexpected version: ${out}" >&2
    exit 1
    ;;
esac
if [ ! -f "$SCRIPT_DIR/tooling.env" ]; then
  echo "ERROR: ${PACKAGE} ${version} probe failed: host file is not visible" >&2
  exit 1
fi
if [ -n "$machine" ]; then
  if ! "$bin" -M help 2>/dev/null | grep -q "$machine"; then
    echo "ERROR: ${PACKAGE} ${version} probe failed: ${machine} machine is missing" >&2
    exit 1
  fi
fi
echo "OK: ${PACKAGE} ${version} probe passed"
