#!/bin/sh
# install_linters.sh — ставит анализаторы shellcheck и actionlint из закреплённого набора.
# Запуск: scripts/install_linters.sh [project_root]
# Каталог .standards должен существовать заранее (clone_canon.sh).
# Сообщения печатаются по-английски; комментарии — на языке проекта.

set -eu

SCRIPT_DIR=$(CDPATH='' cd -- "$(dirname -- "$0")" && pwd)
# shellcheck source=env.sh
. "$SCRIPT_DIR/env.sh"

ROOT="${1:-.}"
FETCH="$ROOT/.standards/scripts/fetch_linters.sh"
if [ ! -f "$FETCH" ]; then
  echo "ERROR: .standards is missing; linters are not installed" >&2
  exit 1
fi
sh "$FETCH"
echo "OK: linters installed into ${ROOT}/${LINTERS_DIR}"
