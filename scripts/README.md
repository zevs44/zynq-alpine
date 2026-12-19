# Скрипты проекта

| Файл | Назначение |
|---|---|
| `00_env.sh` | общий загрузчик данных сборки: подключает файлы `.env` в фиксированном порядке (BL-016) |
| `01_sources.env` | закреплённые версия, адрес и сумма minirootfs Alpine |
| `01_tooling.env` | версии shellcheck и actionlint для конвейера |
| `01_fetch_sources.sh` | скачивает minirootfs в `sources_ro/alpine/` и проверяет sha256 |
| `02_prepare_dts.mjs` | собирает DTS платы без узлов PL из эталона `sources_ro/dts/zynq-s9.dts` |
| `02_verify_dtb.sh` | проверяет структуру DTB: узлы платы на месте, узлов PL нет |
| `03_kernel.env` | закреплённые пакет `linux-lts`, его версия, адрес и сумма |
| `03_prepare_kernel.sh` | скачивает и распаковывает штатный пакет ядра, собирает артефакты |
| `04_verify_kernel.sh` | проверяет ядро, модули, версию и размер |
| `05_qemu_smoke.sh` | запускает Alpine `armv7` под qemu-user и проверяет пользовательское пространство и `/myscripts/run_diag_boot.sh --qemu` |
| `06_build_rootfs.sh` | собирает корень: пакеты, OpenRC, модули, initramfs, диагностику `/myscripts` |
| `06_packages.env` | список пакетов корня (BL-024); перед установкой проверяется доступность каждого в apk |
| `06_apk_repositories.txt` | `/etc/apk/repositories` образа: зеркала main/community ветки latest-stable (AL-002, AL-003) |
| `06_overlay/etc/nanorc` | настройки nano (`/etc/nanorc`) |
| `06_overlay/etc/profile.d/prof.sh` | окружение оболочки (`/etc/profile.d/prof.sh`): `PATH=/myscripts:$PATH`, `EDITOR`, история, алиасы |
| `06_rootfs.env` | список модулей, которые остаются в корне (BL-024) |
| `07_build_fit.sh` | собирает FIT: ядро, DTB, initramfs; вариант `none` или `gzip` |
| `08_build_sd_image.sh` | собирает SD-образ: FAT `ALPINE_BOOT` и ext4 `ALPINE_S9`; загрузчик — вариант из `08_image.env` |
| `08_image.env` | параметры SD-образа, метки томов (NM-007) и вариант загрузчика |
| `08_uenv.txt` | `uEnv.txt` для U-Boot: загрузка `fit.itb` и корень с SD |
| `09_verify_sd_image.sh` | проверяет структуру и метки SD-образа |
| `12_nand_install.sh` | установщик NAND: копируется в образ как `/usr/sbin/nand_install`, пишет UBIFS-корень, загрузчик и `fit.nand.itb` |
| `10_run_diag.sh` | исходник `/myscripts/run_diag_boot.sh`: диагностика платы от U-Boot до Alpine |
| `20_build_kernel.sh` | кросс-сборка уменьшенного `linux-lts`: NAND/UBI/UBIFS, XZ, пакет `.apk` |
| `21_qemu_kernel_smoke.sh` | запускает собранное ядро в qemu-system-arm и проверяет запуск (BL-018) |
| `23_storage_report.sh` | показывает суммарный объём артефактов Actions по репозиториям владельца: чем занята общая квота аккаунта (RT-004, RT-028, Q108) |
| `24_release_notes.mjs` | тело заметок к выпуску: подставляет артефакты и `Source-Run` в `CHANGELOG.md` (RN-004, RL-003, RT-012); вызывает `051 release` |
| `25_watch_upstream.sh` | сверяет пины исходников ядра (`03_kernel.env`, `20_build_kernel.sh`) с upstream: Alpine aports `linux-lts` и kernel.org; вызывает `272 watch_upstream` |

Номер `22` снят: прежний `22_prune_artifacts.sh` дублировал `cleanup.js`
Канона и удалён (AU-005). Чистка артефактов — конвейер
`273_cleanup_artifacts.yml` и `node .standards/scripts/cleanup.js`.

Анализаторы для локальной проверки скачиваются командой Канона
`node .standards/scripts/fetch_linters.js` в `.claude/tools/` (WC-011);
проектный дубль загрузчика удалён (AU-005).

Скрипты печатают сообщения по-английски (WC-006 — «Скрипт… печатает в консоль
и журнал только английский текст»); комментарии остаются на языке проекта.
Запуск — из корня проекта, пути передаются аргументами. Ядро не собирается:
используется официальный пакет `linux-lts` для `armv7`, дерево устройства
собирается отдельно через `dtc` (BL-017). Диагностика на плате описана
в `00_repo/docs/01_diagnostics.md`.
