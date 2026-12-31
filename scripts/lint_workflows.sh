#!/bin/sh
# lint_workflows.sh — проверяет конвейеры закреплённым actionlint с закреплённым shellcheck (BL-008, WF-022).
# Запуск: scripts/lint_workflows.sh [project_root]
# Анализаторы ставит Канон (install_linters.sh), версии — его templates/linters.json.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
sh "$SCRIPT_DIR/install_linters.sh" "$ROOT"
actionlint_bin="$ROOT/${LINTERS_DIR}/actionlint"
sc_bin="$ROOT/${LINTERS_DIR}/shellcheck"
if [ ! -x "$actionlint_bin" ] && [ -x "${actionlint_bin}.exe" ]; then
  actionlint_bin="${actionlint_bin}.exe"
fi
if [ ! -x "$sc_bin" ] && [ -x "${sc_bin}.exe" ]; then
  sc_bin="${sc_bin}.exe"
fi
if [ ! -x "$actionlint_bin" ] || [ ! -x "$sc_bin" ]; then
  echo "ERROR: linters are missing in ${ROOT}/${LINTERS_DIR}" >&2
  exit 1
fi
cd "$ROOT"
"$actionlint_bin" -shellcheck "$sc_bin" -color
echo "OK: actionlint passed"
