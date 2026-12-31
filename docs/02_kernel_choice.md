# Почему штатное ядро Alpine не подходит

> Дата: 31.12.2026.

**Содержание**

- [1. Итог](#1-итог)
- [2. Что нужно ядру платы](#2-что-нужно-ядру-платы)
- [3. Чего не хватает в linux-lts](#3-чего-не-хватает-в-linux-lts)
- [4. Почему внешние модули не помогают](#4-почему-внешние-модули-не-помогают)
- [5. Что сделано в проекте](#5-что-сделано-в-проекте)
- [6. Загрузчик: mainline U-Boot](#6-загрузчик-mainline-u-boot)
- [7. Технические документы](#7-технические-документы)
- [8. Релизы ядра](#8-релизы-ядра)
- [9. Источники](#9-источники)
- [10. Граница проверки](#10-граница-проверки)

## 1. Итог

Штатный пакет `linux-lts` Alpine для `armv7` на этой плате не работает.
Причина не в ошибке сборки: в ядре нет драйверов, которые нужны плате.
После `Starting kernel ...` плата молчит, потому что ядро не умеет
выводить консоль на UART платы.

Проект собирает собственный пакет ядра с минимальной дельтой: исходники
Linux те же, что у пакета `linux-lts` (версии — `scripts/kernel.env`),
добавлены дерево устройства и несколько опций конфигурации. Форк дерева
ядра и полная копия конфигурации не создаются. Загрузчик — mainline
U-Boot 2026.10 из проекта `sdr_fm_receiver_zynq_7010`, проверенный на плате
для SD-карты и NAND.

## 2. Что нужно ядру платы

- консоль на `ttyPS0` — UART1 по адресу `0xe0001000`;
- драйвер NAND `PL35X` и контроллер `PL353_SMC`;
- UBI и UBIFS, чтобы смонтировать корень из NAND;
- размер `zImage` меньше раздела `kernel` 10 Мб.

Без консоли нельзя увидеть загрузку, без NAND нельзя установить систему
во внутреннюю память.

## 3. Чего не хватает в linux-lts

Конфигурация `linux-lts` для `armv7` (версия — `scripts/kernel.env`) не
содержит нужных символов. Проверка — `scripts/build_kernel.sh`.

| Символ | Что даёт | Что происходит без него |
|---|---|---|
| `CONFIG_SERIAL_XILINX_PS_UART` | драйвер UART платы | консоли `ttyPS0` нет, вывод ядра не появляется |
| `CONFIG_SERIAL_XILINX_PS_UART_CONSOLE` | консоль на этом UART | то же; параметр нельзя включить модулем |
| `CONFIG_ARM_AMBA` | шина AMBA | контроллер `PL353_SMC` не включается |
| `CONFIG_MTD_RAW_NAND` | доступ к NAND | разделы NAND не появляются |
| `CONFIG_MTD_NAND_PL35X` | драйвер NAND платы | NAND не читается и не пишется |
| `CONFIG_MTD_UBI`, `CONFIG_UBIFS_FS` | корень из NAND | корень NAND не смонтировать |

Отдельная причина — размер. Штатный `vmlinuz-lts` занимает
10 605 056 байт, а раздел NAND `kernel` — 10 485 760 байт (10 Мб).
Ядро не помещается в раздел. Сжатие FIT не помогает: ядро и initramfs
уже сжаты, проверка дала 15,9 Мб.

## 4. Почему внешние модули не помогают

Модуль можно загрузить только после того, как ядро уже работает.
Консоль нужна раньше — при старте ядра, поэтому
`SERIAL_XILINX_PS_UART_CONSOLE` обязан быть встроен (`=y`), а не собран
модулем. Драйвер `PL353_SMC` зависит от `ARM_AMBA`, а `ARM_AMBA` —
логическая опция (`bool`), её нельзя собрать модулем. Ядро OpenWrt
из проекта
[sdr_fm_receiver_zynq_7010](https://github.com/zevs44/sdr_fm_receiver_zynq_7010)
содержит нужные драйверы, но это не пакет Alpine: другая система
сборки и другие зависимости.

## 5. Что сделано в проекте

- `scripts/build_kernel.sh` собирает ядро из исходников
  kernel.org с конфигурацией Alpine `linux-lts` для `armv7`, деревом
  устройства платы и фрагментом конфигурации (`scripts/kernel_config.fragment`);
  версии исходника Linux, пакета `linux-lts` и release заданы в
  `scripts/kernel.env`, параметры DTS — в `scripts/dts.env`.
- В ядро добавлены UART, `ARM_AMBA`, `PL353_SMC`, NAND, UBI, UBIFS и XZ.
  NAND-стек встроен (`=y`), поэтому initramfs не содержит `ubi`
  и остаётся меньше.
- Собранный `zImage` в образе `e02220b` — 6 095 360 байт, меньше раздела
  `kernel` 10 Мб.
- Продуктовый образ собирается только с этим ядром; в имени артефакта —
  вариант `custom`.
- Результат — Компонент `kernel-custom`: конвейер `080 component kernel`
  публикует его релизом с тегом `kernel-custom-<sha7>`
  в разделе Releases репозитория (ссылки — раздел «Релизы ядра»).
  Текущая версия — `kernel-custom-247ca4a` (ядро 7.3.11, 30.12.2026);
  прежняя — `kernel-custom-f586cdf` (7.3.10, 22.12.2026), ранее —
  `kernel-custom-792594b` (7.3.7). Ассеты содержат ядро и
  `component-ref.txt` с контрольной суммой SHA256. Сборка `010 build` берёт
  Компонент по тегу и сверяет `sha256`.

## 6. Загрузчик: mainline U-Boot

В проекте
[sdr_fm_receiver_zynq_7010](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/tree/main/bootloader/mainline)
собран и проверен на плате mainline U-Boot 2026.10 для Antminer S9.
Пара принята 05.12.2026: загрузка с SD-карты и из NAND, диагностика
`43/0/5` — `RESULT: PASS`. Рецепт сборки — `uboot_src/` того же проекта,
источник — U-Boot 2026.10, commit `5508406…`,
`bitmain_antminer_s9_defconfig`.

Состав пары: SPL `boot.bin` с драйверами MMC/FAT и NAND (один на обе
загрузки), `u-boot.img` для FAT-раздела SD и `uboot.bin` — копия
`u-boot.img` для раздела NAND `uboot`. Пара собрана с
`CONFIG_ENV_IS_NOWHERE`: окружение не хранится, `bootcmd` встроен в образ.
С карты U-Boot читает `uEnv.txt` и запускает `uenvcmd`; без карты задаёт
`bootargs` для UBIFS и грузит FIT из раздела NAND `kernel`.

Проект использует эту пару как единственный загрузчик: файлы лежат в
`sources_ro/bootloader/mainline/`, контрольные суммы —
`sha256sums`, установка в NAND — `docs/03_nand_install.md`.

## 7. Технические документы

Проверка
платы и запуск диагностики — `docs/01_diagnostics.md`. Собственное
ядро проверено в qemu-system и на плате (образ `e02220b`, 19.12.2026):
консоль `ttyPS0` работает, NAND и все шесть разделов видны, корень
SD смонтирован в запись, вход `root` работает. Установка в NAND —
`docs/03_nand_install.md`; образ `27b40f5` загружается с NAND без
карты. Инженерные подробности сборки ядра, корня и записи в NAND —
`docs/technical_notes/README.md`.

## 8. Релизы ядра

- [Releases zynq-alpine](https://github.com/zevs44/zynq-alpine/releases) —
  раздел Releases репозитория продукта.
- [kernel-custom-247ca4a](https://github.com/zevs44/zynq-alpine/releases/tag/kernel-custom-247ca4a) —
  текущая версия Компонента `kernel-custom` (ядро 7.3.11, 30.12.2026,
  ассеты ядра и `component-ref.txt`).
- [kernel-custom-f586cdf](https://github.com/zevs44/zynq-alpine/releases/tag/kernel-custom-f586cdf) —
  предыдущая версия Компонента (ядро 7.3.10, 22.12.2026).
- [kernel-custom-792594b](https://github.com/zevs44/zynq-alpine/releases/tag/kernel-custom-792594b) —
  ранняя версия Компонента (ядро 7.3.7).
- `release_notes.md` — карточка Компонента.

## 9. Источники

- `scripts/build_kernel.sh` — сборка собственного ядра.
- `docs/technical_notes/README.md` — сборка ядра, корня и NAND.
- `sources_ro/bootloader/mainline/` — загрузчик, который передаёт
  управление ядру.
- [bootloader/mainline](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/tree/main/bootloader/mainline) —
  mainline U-Boot 2026.10 для платы.
- [uboot_src](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/tree/main/uboot_src) —
  рецепт сборки загрузчика.
- [sdr_fm_receiver_zynq_7010](https://github.com/zevs44/sdr_fm_receiver_zynq_7010)
  — проект с ядром OpenWrt, загрузчиком и установщиком NAND.

## 10. Граница проверки

Проверено: собственное ядро собирается, укладывается в раздел, стартует
в qemu-system и доходит до Alpine на плате (образ `e02220b`, 19.12.2026);
консоль `ttyPS0`, NAND и разделы работают, корень SD смонтирован в запись,
вход `root` проходит. Пара mainline U-Boot проверена на плате в
проекте-источнике 05.12.2026 (SD и NAND). Образ `27b40f5` загружается
с NAND без карты: SPL NAND on-die ECC, ядро `7.3.7-1-lts`, корень
`ubi0:rootfs` в записи (журнал загрузки `27b40f5`). Проба `qemu-system-arm`
по закреплённой версии выполняется в `080`; сборка `010` #52822633994
(`247ca4a`, ядро 7.3.11) и #52958618971 (`f60b9b4`) успешны.
Не проверено: загрузка образов `7e24759`, `247ca4a` и `f60b9b4` на плате;
поведение при пустом разделе `fpga`.
