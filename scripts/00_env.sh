#!/bin/sh
# 00_env.sh — общий загрузчик данных сборки (BL-016).
# Скрипт задаёт SCRIPT_DIR и подключает только этот файл; порядок файлов
# данных задан здесь, а не в каждом скрипте.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

# shellcheck source=01_sources.env
. "$SCRIPT_DIR/01_sources.env"
# shellcheck source=01_tooling.env
. "$SCRIPT_DIR/01_tooling.env"
# shellcheck source=03_kernel.env
. "$SCRIPT_DIR/03_kernel.env"
# shellcheck source=06_packages.env
. "$SCRIPT_DIR/06_packages.env"
# shellcheck source=06_rootfs.env
. "$SCRIPT_DIR/06_rootfs.env"
# shellcheck source=08_image.env
. "$SCRIPT_DIR/08_image.env"
