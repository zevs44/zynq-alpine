# Лицензии сторонних компонентов

> Дата: 20.12.2026. Собственный код и документация продукта (`scripts/`,
> `docs/`, `README.md`, `CHANGELOG.md`) распространяются по лицензии MIT
> из файла `LICENSE` (Copyright (c) 2026 zevs44). Сторонние компоненты ниже
> действуют по своим лицензиям и от лицензии продукта не зависят.

Репозиторий поставляет двоичные файлы и тексты сторонних проектов.
При передаче образа или его части третьему лицу выполняются условия
лицензий этих компонентов.

| Компонент | Файлы | Лицензия | Источник и версия |
|---|---|---|---|
| U-Boot и SPL, сборка mainline | `sources_ro/bootloader/mainline/boot.bin`, `sources_ro/bootloader/mainline/u-boot.img`, `sources_ro/bootloader/mainline/uboot.bin` | GPL-2.0-or-later | U-Boot 2026.10, commit `5508406…`, `bitmain_antminer_s9_defconfig`; сборка из публичного проекта `zevs44/sdr_fm_receiver_zynq_7010`, каталог `bootloader/mainline/` |
| Патчи OpenWrt | `sources_ro/patches/0001_openwrt_backport_antminer_s9.patch`, `sources_ro/patches/0200_zynq_sdcard_bitstream_and_uenv.patch` | GPL-2.0 | OpenWrt, коммит `e050bb7…`; в заголовке патча сохранён автор Zoltan HERPAI (`wigyori@uid0.hu`) |
| Дерево устройства платы | `sources_ro/dts/zynq-s9.dts` | в файле не объявлена; происходит из оверлея OpenWrt (GPL-2.0) | оверлей OpenWrt для платы Antminer S9 |
| Пакеты Alpine Linux | корень образа; `sources_ro/alpine/alpine-minirootfs-3.25.0-armv7.tar.gz` | лицензии пакетов Alpine, у каждого своя | `dl-cdn.alpinelinux.org`, ветка `v3.25`, minirootfs 3.25.0 `armv7` |

## Что требуется при передаче образа

1. Текст GPL-2.0 вместе с двоичными файлами загрузчика.
2. Адрес соответствующего исходника: U-Boot commit `5508406…` и рецепт
   сборки в проекте `zevs44/sdr_fm_receiver_zynq_7010` (`uboot_src/`).
3. Сохранение уведомлений об авторстве в патчах и дереве устройства.
4. Перечень пакетов Alpine и их лицензий — на стороне дистрибутива.

## Граница проверки

- Проверено: состав `sources_ro`, заголовки патчей, версии и коммиты
  загрузчика, источник minirootfs.
- Не проверено: лицензия дерева устройства в файле не объявлена;
  происхождение уточняется у источника.
