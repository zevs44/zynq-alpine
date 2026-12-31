#!/bin/sh
# lint_scripts.sh — проверяет скрипты проекта закреплённым shellcheck (BL-008, WC-011).
# Запуск: scripts/lint_scripts.sh [project_root]
# Анализаторы ставит Канон (install_linters.sh), версии — его templates/linters.json.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
sh "$SCRIPT_DIR/install_linters.sh" "$ROOT"
bin="$ROOT/${LINTERS_DIR}/shellcheck"
if [ ! -x "$bin" ] && [ -x "${bin}.exe" ]; then
  bin="${bin}.exe"
fi
if [ ! -x "$bin" ]; then
  echo "ERROR: shellcheck is missing in ${ROOT}/${LINTERS_DIR}" >&2
  exit 1
fi
(
  cd "$ROOT"
  # shellcheck disable=SC2035 # все скрипты проекта проверяются одним шаблоном
  "$bin" -P SCRIPTDIR -S warning scripts/*.sh
)
echo "OK: shellcheck passed"
