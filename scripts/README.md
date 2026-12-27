# Скрипты проекта

| Файл | Назначение |
|---|---|
| `env.sh` | общий загрузчик данных сборки: подключает файлы `.env` в фиксированном порядке (BL-016) |
| `sources.env` | закреплённые версия, адрес и сумма minirootfs Alpine |
| `tooling.env` | версии shellcheck, actionlint и закреплённая версия `qemu-system-arm` (BL-030) |
| `fetch_sources.sh` | скачивает minirootfs в `sources_ro/alpine/` и проверяет sha256 |
| `prepare_dts.mjs` | собирает DTS платы без узлов PL из эталона `sources_ro/dts/zynq-s9.dts` |
| `verify_dtb.sh` | проверяет структуру DTB: узлы платы на месте, узлов PL нет |
| `kernel.env` | закреплённые пакет `linux-lts`, исходники Linux, адреса и суммы |
| `prepare_kernel.sh` | скачивает и распаковывает штатный пакет ядра, собирает артефакты |
| `verify_kernel.sh` | проверяет ядро, модули, версию и размер |
| `qemu_smoke.sh` | запускает Alpine `armv7` под qemu-user и проверяет пользовательское пространство и `/myscripts/run_diag_boot.sh --qemu` |
| `build_rootfs.sh` | собирает корень: пакеты, OpenRC, модули, initramfs, диагностику `/myscripts` |
| `packages.env` | список пакетов корня (BL-024); перед установкой проверяется доступность каждого в apk |
| `apk_repositories.txt` | `/etc/apk/repositories` образа: зеркала main/community ветки latest-stable (AL-002, AL-003) |
| `overlay/etc/nanorc` | настройки nano (`/etc/nanorc`) |
| `overlay/etc/profile.d/prof.sh` | окружение оболочки (`/etc/profile.d/prof.sh`): `PATH=/myscripts:$PATH`, `EDITOR`, история, алиасы |
| `rootfs.env` | список модулей, которые остаются в корне (BL-024) |
| `build_fit.sh` | собирает FIT: ядро, DTB, initramfs; вариант NAND без initramfs |
| `build_sd_image.sh` | собирает SD-образ: FAT `ALPINE_BOOT` и ext4 `ALPINE_S9`; загрузчик — вариант из `image.env` |
| `image.env` | параметры SD-образа, метки томов (NM-007) и вариант загрузчика |
| `uenv.txt` | `uEnv.txt` для U-Boot: загрузка `fit.itb` и корень с SD |
| `verify_sd_image.sh` | проверяет структуру и метки SD-образа |
| `nand_install.sh` | установщик NAND: копируется в образ как `/usr/sbin/nand_install`, пишет UBIFS-корень, загрузчик и `fit.nand.itb` |
| `run_diag.sh` | исходник `/myscripts/run_diag_boot.sh`: диагностика платы от U-Boot до Alpine |
| `build_kernel.sh` | кросс-сборка уменьшенного `linux-lts`: NAND/UBI/UBIFS, XZ, пакет `.apk` |
| `qemu_kernel_smoke.sh` | запускает собранное ядро в qemu-system-arm и проверяет запуск (BL-018) |
| `storage_report.sh` | показывает суммарный объём артефактов Actions по репозиториям владельца: чем занята общая квота аккаунта (RT-004, RT-028, Q108) |
| `release_notes.mjs` | тело заметок к выпуску: добавляет `Source-Run` и подставляет артефакты по необязательному маркеру `CHANGELOG.md` (RN-004, RN-020, RL-003, RT-012); вызывает `051 release` |
| `watch_upstream.sh` | сверяет пины `kernel.env` с upstream: Alpine aports `linux-lts` и kernel.org; печатает `WATCH_OBJECT`/`UPDATE_OBJECT`; вызывает `272 watch_upstream` |

Префикс `NN_` снят (NV-001, Канон v5.17.0, Issue #413): имена задаются
смыслом или ролью, порядок применения — ссылками в конвейерах и скриптах.
Прежний `22_prune_artifacts.sh` удалён: он дублировал `cleanup.js` Канона
(AU-005). Чистка артефактов — конвейер `273_cleanup_artifacts.yml`
и `node .standards/scripts/cleanup.js`.

Анализаторы для локальной проверки скачиваются командой Канона
`node .standards/scripts/fetch_linters.js` в `.claude/tools/` (WC-011);
проектный дубль загрузчика удалён (AU-005).

Скрипты печатают сообщения по-английски (WC-006 — «Скрипт… печатает в консоль
и журнал только английский текст»); комментарии остаются на языке проекта.
Запуск — из корня проекта, пути передаются аргументами. Ядро не собирается:
используется официальный пакет `linux-lts` для `armv7`, дерево устройства
собирается отдельно через `dtc` (BL-017). Диагностика на плате описана
в `docs/01_diagnostics.md`.
