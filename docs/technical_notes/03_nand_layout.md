# Раскладка NAND и запись установщиком

> Дата: 01.01.2027.

**Содержание**

- [1. Итог](#1-итог)
- [2. Разделы и раскладка](#2-разделы-и-раскладка)
- [3. On-die ECC и запись блока целиком](#3-on-die-ecc-и-запись-блока-целиком)
- [4. Две копии U-Boot](#4-две-копии-u-boot)
- [5. Корень UBIFS и FIT без initramfs](#5-корень-ubifs-и-fit-без-initramfs)
- [6. Раздел `fpga` и ветка `bootcmd`](#6-раздел-fpga-и-ветка-bootcmd)
- [7. Что показал журнал `27b40f5`](#7-что-показал-журнал-27b40f5)
- [8. Источники](#8-источники)
- [9. Граница проверки](#9-граница-проверки)

## 1. Итог

Образ `27b40f5` загружается с NAND без SD-карты: SPL читает `boot.bin`
с внутрикристальным ECC, U-Boot поднимается, встроенный `bootcmd`
проходит ветку без карты, ядро стартует и монтирует корень
`ubi0:rootfs` в запись. Загрузка подтверждена журналом загрузки
`27b40f5`.

Диагностика на NAND-загрузке дала `TOTAL pass=14 fail=3 skip=12` и
`RESULT: FAIL`. Три отказа относятся к настройкам сборки и проверкам,
рассчитанным на SD-загрузку, а не к ядру: на плате без initramfs
не смонтирован `/sys`, служба `antminer-mac` не успела записать
`/etc/antminer-mac` до перемонтирования корня, а проверка SD-карты
ожидала карту. Исправления описаны в `docs/technical_notes/02_image_build.md`
§6.

## 2. Разделы и раскладка

| Раздел | mtd | Смещение в NAND | Размер | Что пишет установщик |
|---|---|---|---|---|
| `boot` | mtd0 | `0x000000` | 512 Кб | `boot.bin` (SPL), дополнен `0xFF` до 128 Кб |
| `uboot` | mtd1 | `0x080000` | 2,5 Мб | `uboot.bin` дважды: `0x0` и `0x140000` раздела |
| `fpga` | mtd2 | `0x300000` | 4 Мб | не пишется, не стирается |
| `uboot_env` | mtd3 | `0x700000` | 512 Кб | не пишется (окружение не хранится) |
| `kernel` | mtd4 | `0x780000` | 10 Мб | `fit.nand.itb` без initramfs |
| `rootfs` | mtd5 | `0x1180000` | 238,5 Мб | `ubiformat`, том `rootfs`, образ UBIFS |

Размеры разделов и их порядок задаёт DTS платы
(`sources_ro/dts/zynq-s9.dts`); установщик берёт имена из
`/proc/mtd` и отказывается работать, если какого-то раздела нет.

## 3. On-die ECC и запись блока целиком

Первая установка (`76a2535`) писала разделы через `flash_erase` и
`nandwrite -p` постранично. Плата не стартовала: красный светодиод,
UART пуст. Причина по заметкам проекта `zynq-pcm5102` — BootROM не
прочитал `boot.bin`: запись с аппаратным ECC PL353 и без дополнения
образа до целого блока стирания не воспроизводит раскладку, которую
ожидает BootROM.

В `27b40f5` установщик `scripts/nand_install.sh`:

- дополняет каждый образ байтами `0xFF` до целого блока стирания
  (128 Кб) и отказывает, если образ больше раздела;
- стирает раздел целиком и пишет блок целиком через on-die ECC
  (в DTS `nand-ecc-mode = "on-die"`, `nand-on-flash-bbt`);
- после записи сверяет разделы чтением: `nanddump` + `cmp` для
  `boot`, обеих копий `uboot`, `kernel`; корень создаётся заново
  через `ubiformat` и `ubimkvol`.

Журнал `27b40f5` подтверждает: SPL печатает `SPL NAND: fixed-geometry
init` и `SPL NAND: Micron 2c:da on-die ECC ready`, затем U-Boot 2026.10
поднимается без ошибок чтения. Плохих блоков на плате 4 (`1904` хороших
блока из `1908`).

## 4. Две копии U-Boot

SPL ищет `u-boot.img` в NAND по смещению `0x80000` (начало раздела
`uboot`); при ошибке чтения он берёт копию по `0x1C0000` (смещение
`0x140000` внутри раздела `uboot`). Установщик пишет обе копии и
проверяет каждую `nanddump` + `cmp`. В `76a2535` резервная копия
не писалась.

Загрузчик — mainline U-Boot 2026.10 (commit `5508406…`,
`bitmain_antminer_s9_defconfig`) из публичного проекта
`zevs44/sdr_fm_receiver_zynq_7010`, копия в
`sources_ro/bootloader/mainline/`; описание — `docs/02_kernel_choice.md` §6.

## 5. Корень UBIFS и FIT без initramfs

Раздел `rootfs` форматируется `ubiformat`, затем создаётся том `rootfs`
(`ubimkvol`), том монтируется, и работающий корень копируется в него
архивом (`tar`). Ядро монтирует
корень само: `ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs rootwait
clk_ignore_unused` — UBI и UBIFS встроены в ядро (`=y`), initramfs
для NAND не нужен. Первый запуск монтирует UBIFS в режиме R/O,
OpenRC перемонтирует корень в запись через службу `root`.

FIT для NAND собирает `scripts/build_fit.sh` рядом с `fit.itb`
(ядро и DTB, без initramfs); `verify_sd_image.sh` проверяет его структуру
и размер против раздела `kernel`.

## 6. Раздел `fpga` и ветка `bootcmd`

Встроенный `bootcmd` mainline U-Boot без карты выполняет:

```text
setenv bootargs console=ttyPS0,115200 ubi.mtd=5 root=ubi0:rootfs \
  rootfstype=ubifs rootwait clk_ignore_unused;
nand read 0x2000000 0x300000 0x400000; unzip 0x2000000 0x2100000;
fpga loadb 0 0x2100000 ${filesize};
nand read 0x2000000 0x780000 0xa00000; bootm 0x2000000
```

Установщик раздел `fpga` не пишет и не стирает: битстрим PL в образ
не входит. На проверенной плате в разделе `fpga` остался
заводской битстрим (`design_1_wrapper`, Version 2023.2.2, 2 083 740
байт): `unzip` и `fpga loadb` отработали штатно, и это не мешает
загрузке. Если `fpga` пуст, команды `unzip` и `fpga loadb` могут
завершиться ошибкой; `bootcmd` разделяет команды `;`, поэтому следующие
`nand read` и `bootm` выполняются в любом случае. Проверка на плате
с пустым разделом `fpga` не выполнялась.

## 7. Что показал журнал `27b40f5`

Журнал загрузки `27b40f5` содержит два запуска в одном сеансе PuTTY:

- SD-загрузка (`Trying to boot from MMC1`): FIT `fit.itb`, диагностика
  `TOTAL pass=24 fail=0 skip=6`, `RESULT: PASS`; затем
  `nand_install --dry-run` и `nand_install` — записаны `boot.bin`,
  обе копии `uboot.bin`, `fit.nand.itb` и корень UBIFS, чтение
  `nanddump` + `cmp` прошло.
- Загрузка с NAND (`Trying to boot from NAND`, перемычки `0 1 0 0`,
  карты нет): SPL NAND on-die ECC, U-Boot 2026.10, `MMC: no card
  present`, ветка `fpga` (`nand read`, `unzip`, `fpga loadb`),
  `nand read` FIT из `0x780000`, `bootm 0x2000000`, ядро `7.3.7-1-lts`
  на `ttyPS0`, команда ядра с `ubi.mtd=5`, монтирование `ubi0:rootfs`
  и перемонтирование в запись (`UBIFS: background thread ... started`),
  `antminer-mac` — ошибка `Read-only file system`, `eth0` со случайным
  MAC `8e:c7:72:1d:b0:70`, DHCP-лиз `192.168.10.25/24`.
- Диагностика с NAND (`TOTAL pass=14 fail=3 skip=12`, `RESULT: FAIL`):
  `FAIL: device tree model is missing`, `FAIL: SD card is not detected:
  /sys/block/mmcblk0 is missing`, `FAIL: apk update failed`.
  `SKIP` с пометкой `warning` — `NAND driver module is not loaded
  (expected for the stock kernel)`, `/proc/config.gz is not available`,
  `UBI is not attached`, `card detect message is missing`,
  `mmc0 registration message is missing`, `sdhci@e0100000 node is not
  found in the device tree`; пропуски по `ALPINE_BOOT`/`ALPINE_S9`
  и корню SD — следствие отсутствия карты.

## 8. Источники

- `scripts/nand_install.sh`, `docs/03_nand_install.md` — установка
  в NAND с SD-карты.
- `scripts/build_fit.sh`, `scripts/build_sd_image.sh` — FIT и SD-образ.
- `scripts/run_diag.sh`, `docs/01_diagnostics.md` — диагностика платы.
- `sources_ro/dts/zynq-s9.dts` — разделы NAND и `nand-ecc-mode`.
- `docs/technical_notes/01_kernel_build.md` — ядро и встроенный
  NAND-стек.
- `docs/02_kernel_choice.md` — загрузчик и выбор ядра.

## 9. Граница проверки

Проверено: загрузка образа `27b40f5` с SD и с NAND без карты на плате
(вид из журнала загрузки — раздел 7), запись NAND исправленным установщиком,
SPL NAND on-die ECC, ветка `fpga` `bootcmd`, `fit.nand.itb`, ядро
`7.3.7-1-lts`, корень UBIFS в записи, сеть DHCP. Не проверено: загрузка
с NAND образов `7e24759`, `247ca4a`, `f60b9b4`, `705fa5b`, `2b24b06`, `a40347b`
и `6075138` (ядро 7.3.11, исправления `pseudofs`, `need modules root` и `run_diag.sh`);
поведение при пустом разделе `fpga`; причина отказа `apk update`
на NAND-загрузке.
