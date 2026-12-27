#!/bin/sh
# env.sh — общий загрузчик данных сборки (BL-016).
# Скрипт задаёт SCRIPT_DIR и подключает только этот файл; порядок файлов
# данных задан здесь, а не в каждом скрипте.
# Сообщения печатаются по-английски (WC-006); комментарии — на языке проекта.

# shellcheck source=project.env
. "$SCRIPT_DIR/project.env"
# shellcheck source=sources.env
. "$SCRIPT_DIR/sources.env"
# shellcheck source=tooling.env
. "$SCRIPT_DIR/tooling.env"
# shellcheck source=kernel.env
. "$SCRIPT_DIR/kernel.env"
# shellcheck source=dts.env
. "$SCRIPT_DIR/dts.env"
# shellcheck source=packages.env
. "$SCRIPT_DIR/packages.env"
# shellcheck source=rootfs.env
. "$SCRIPT_DIR/rootfs.env"
# shellcheck source=nand.env
. "$SCRIPT_DIR/nand.env"
# shellcheck source=image.env
. "$SCRIPT_DIR/image.env"
