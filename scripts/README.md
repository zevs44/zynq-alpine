# Скрипты проекта

| Файл | Назначение |
|---|---|
| `env.sh` | общий загрузчик данных сборки: подключает файлы `.env` в фиксированном порядке (BL-016) |
| `project.env` | идентификация продукта и платы, префикс имени артефакта: имя, владелец, адрес, название; каталоги сборки `build/` и временных файлов `tmp/` |
| `sources.env` | закреплённые версия, ветка, адреса и сумма minirootfs Alpine, зеркала APK, aports и kernel.org |
| `tooling.env` | версии shellcheck, actionlint, qemu и proot, пакеты и версии QEMU, машина qemu, каталог анализаторов `.claude/tools`, повторы сборки |
| `fetch_sources.sh` | скачивает minirootfs в `sources_ro/alpine/` и проверяет sha256 |
| `prepare_dts.mjs` | собирает DTS платы без узлов PL из эталона `sources_ro/dts/zynq-s9.dts`; параметры — `dts.env` |
| `dts.env` | параметры DTS/DTB: источник, результат, удаляемые узлы и замены |
| `verify_dtb.sh` | проверяет структуру DTB: узлы платы на месте, узлов PL нет; списки — `dts.env` |
| `kernel.env` | закреплённые пакет `linux-lts`, исходники Linux, адреса, суммы, имена файлов ядра и символов |
| `kernel_config.fragment` | фрагмент конфигурации ядра для `build_kernel.sh`: NAND, UBI, UBIFS, XZ |
| `qemu_smoke.sh` | запускает Alpine `armv7` под qemu-user и проверяет пользовательское пространство и `/myscripts/run_diag_boot.sh --qemu` |
| `build_rootfs.sh` | собирает корень: пакеты, OpenRC, модули, initramfs, диагностику `/myscripts`; `/etc/apk/repositories` строится из `sources.env` (AL-002, AL-003) |
| `packages.env` | список пакетов корня (BL-024); перед установкой проверяется доступность каждого в apk |
| `overlay/etc/nanorc` | настройки nano (`/etc/nanorc`) |
| `overlay/etc/profile.d/prof.sh` | окружение оболочки (`/etc/profile.d/prof.sh`): `PATH=/myscripts:$PATH`, `EDITOR`, история, алиасы |
| `rootfs.env` | состав модулей корня, параметры системы образа, службы OpenRC и mkinitfs (BL-024, BL-014) |
| `build_fit.sh` | собирает FIT: ядро, DTB, initramfs; вариант NAND без initramfs |
| `build_sd_image.sh` | собирает SD-образ: FAT `ALPINE_BOOT` и ext4 `ALPINE_S9`; загрузчик — вариант из `image.env` |
| `image.env` | параметры SD-образа, метки томов (NM-007), состав FAT/FIT и вариант загрузчика |
| `nand.env` | параметры NAND платы: блок стирания, смещения и размеры разделов (BL-014) |
| `uenv.txt` | `uEnv.txt` для U-Boot: загрузка `fit.itb` и корень с SD |
| `verify_sd_image.sh` | проверяет структуру и метки SD-образа |
| `nand_install.sh` | шаблон установщика NAND: `build_rootfs.sh` подставляет значения `scripts/*.env` и ставит `/usr/sbin/nand_install`; пишет UBIFS-корень, загрузчик и `fit.nand.itb` |
| `run_diag.sh` | шаблон `/myscripts/run_diag_boot.sh`: `build_rootfs.sh` подставляет значения `scripts/*.env`; диагностика платы от U-Boot до Alpine |
| `build_kernel.sh` | кросс-сборка уменьшенного `linux-lts`: NAND/UBI/UBIFS, XZ, пакет `.apk` |
| `qemu_kernel_smoke.sh` | запускает собранное ядро в qemu-system-arm и проверяет запуск (BL-018) |
| `storage_report.sh` | показывает суммарный объём артефактов Actions по репозиториям владельца: чем занята общая квота аккаунта (RT-004, RT-028, Q108) |
| `release_notes.mjs` | тело заметок к выпуску: добавляет `Source-Run` и подставляет артефакты по необязательному маркеру `CHANGELOG.md` (RN-004, RN-020, RL-003, RT-012); вызывает `051 release` |
| `watch_upstream.sh` | сверяет пины `kernel.env` с upstream: Alpine aports `linux-lts` и kernel.org; печатает `WATCH_OBJECT`/`UPDATE_OBJECT`; вызывает `272 watch_upstream` |
| `clone_canon.sh` | клонирует Канон версии `STANDARDS_REF` в `.standards` с повторами `gh_retry` (SS-025, WF-024, WF-026); вызывают шаги линтинга `010`/`080` и публикации Компонента |
| `install_linters.sh` | ставит shellcheck и actionlint из клона Канона (`.standards/scripts/fetch_linters.sh`) в `.claude/tools` (WC-011, AU-005) |
| `lint_scripts.sh` | запускает закреплённый shellcheck по `scripts/*.sh` (BL-008); шаг `1.4 lint scripts` |
| `lint_workflows.sh` | запускает закреплённый actionlint с закреплённым shellcheck (BL-008, WF-022); шаг `1.5 lint workflows` |
| `qemu_probe.sh` | ставит закреплённый пакет QEMU (`qemu-user` или `qemu-system-arm`) и проверяет его версию и машину (BL-030); шаги подготовки `010`/`033`/`080`/`110` |

Префикс `NN_` снят (NV-001, Канон v5.17.0, Issue #413): имена задаются
смыслом или ролью, порядок применения — ссылками в конвейерах и скриптах.
Прежний `22_prune_artifacts.sh` удалён: он дублировал `cleanup.js` Канона
(AU-005). Чистка артефактов — конвейер `273_cleanup_artifacts.yml`
и `node .standards/scripts/cleanup.js`.

Анализаторы ставятся из клона Канона `.standards/scripts/fetch_linters.sh`
в `.claude/tools/` (WC-011); `install_linters.sh`, `lint_scripts.sh`
и `lint_workflows.sh` только вызывают его и запускают проверки, проектного
загрузчика нет (AU-005). Версии анализаторов в `tooling.env` совпадают
с `workflows.json` (данные шаблона `162`).

Скрипты печатают сообщения по-английски (WC-006 — «Скрипт… печатает в консоль
и журнал только английский текст»); комментарии остаются на языке проекта.
Запуск — из корня проекта, пути передаются аргументами. Продуктовый образ
собирается только с собственным уменьшенным ядром (`build_kernel.sh`)
из исходников `linux-lts` с фрагментом конфигурации `kernel_config.fragment`
(AL-004); дерево устройства собирается через `dtc` из DTS, подготовленного
`prepare_dts.mjs` (BL-017).
Диагностика на плате описана в `docs/01_diagnostics.md`.

Значения, которые меняются при смене версии Alpine, ядра, загрузчика или
параметров образа, собраны в файлах `.env` каталога `scripts/` (BL-014,
BL-016) и подключаются одним загрузчиком `env.sh`. Пути артефактов и
временных файлов выводятся из `BUILD_DIR` и `TMP_DIR` (`project.env`);
ветка Alpine, имена файлов ядра и конфигурации, раскладка разделов и смещение
резервной копии U-Boot вычисляются из закреплённых значений (BL-040).
`run_diag.sh` и `nand_install.sh` — шаблоны для отдельных файлов образа
(`/myscripts/run_diag_boot.sh`, `/usr/sbin/nand_install`): `build_rootfs.sh`
подставляет значения `scripts/*.env` вместо плейсхолдеров `@ИМЯ@`, поэтому
дублирования констант в шапке нет, а на плате скрипты остаются самостоятельными.
