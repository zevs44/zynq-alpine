# Разбор журналов загрузки SD

> Дата: 2026-12-06. Канон: v3.47.5 (`.standards.version`).
> Журналы: `logs/20261205_a62bfcf_sd_boot.log`,
> `logs/20261205_89a8565_kernel_boot.log`,
> `logs/20261205_22fcecd_kernel_boot.log`,
> `logs/20261206_7931bbc_sd_boot.log`.

## 1. Итог

Плата дошла до приглашения U-Boot и остановилась. Ядро и Alpine не
загрузились. Причина — на FAT-разделе не было файла `uboot_env.bin`:
U-Boot загрузил окружение по умолчанию, не прочитал `uEnv.txt`
и не выполнил `bootm` с `fit.itb`.

## 2. Что показал журнал

| Строка журнала | Что означает |
|---|---|
| `U-Boot SPL 2016.03-g8728fee00a`, `mmc boot` | первая стадия загрузилась с SD |
| `U-Boot 2025.01-OpenWrt-r24232` | вторая стадия загрузилась, плата определена |
| `NAND: 256 MiB`, `MMC: mmc@e0100000: 0` | NAND и слот SD видны |
| `Loading Environment from FAT... Unable to read "uboot_env.bin"` | окружение не загружено, используется встроенное |
| `printenv`: `bootcmd` отсутствует, есть `distro_bootcmd` | встроенное окружение ищет `extlinux`/`boot.scr`, а не `uEnv.txt` |
| `fatls mmc 0:1`: `boot.bin`, `u-boot.img`, `uEnv.txt`, `fit.itb` | файлы образа на месте, кроме `uboot_env.bin` |
| `mtd list`: только `nand0` без разделов | в окружении по умолчанию нет `mtdparts` |
| `antminer>` после `reset` | загрузка не продолжилась |

## 3. Причина

Файл `04_upstream_ro/bootloader/author/uboot_env.bin` содержит `bootcmd`,
который читает `uEnv.txt` с `mmc0:1`, импортирует его и выполняет
`uenvcmd`. Сборка `02_tools/08_build_sd_image.sh` копировала на FAT
`boot.bin`, `u-boot.img`, `uEnv.txt` и `fit.itb`, но не `uboot_env.bin`.
Без него U-Boot применяет встроенное окружение `distro_bootcmd`; `uEnv.txt`
и `fit.itb` для него не являются загрузочным сценарием. Тот же файл задаёт
`mtdparts`, поэтому `mtd list` не показал разделы NAND.

## 4. Исправление

- `08_build_sd_image.sh` копирует `uboot_env.bin` на FAT и проверяет
  его наличие.
- `09_verify_sd_image.sh` и `10_run_diag.sh` проверяют `uboot_env.bin`
  в списке файлов загрузочного раздела.
- `08_uenv.txt`: `uenvcmd=load mmc 0:1 0x4000000 fit.itb; bootm 0x4000000`
  — явно указан раздел 1.
- Инструкция `01_docs/05_diagnostics.md` дополнена симптомом
  «U-Boot остаётся в приглашении».

## 5. Вторая загрузка: зависание на `Starting kernel`

Журнал `logs/20261205_89a8565_kernel_boot.log` показывает, что исправление
сработало: U-Boot прочитал `uboot_env.bin`, импортировал `uEnv.txt`,
выполнил `uenvcmd` и загрузил FIT.

| Строка | Значение |
|---|---|
| `16015536 bytes read` | FIT целиком прочитан с SD |
| `Data Size: 10605056 Bytes = 10.1 MiB` | ядро в FIT, раздел `kernel` 10 Мб меньше |
| `Data Size: 5398666 Bytes` | initramfs |
| `Data Size: 10497 Bytes` | DTB платы |
| `Loading Kernel Image to 8000` | ядро загружено по адресу `0x8000` |
| `Loading Ramdisk to 0ead8000` | initramfs загружен |
| `Starting kernel ...` | управление передано ядру |
| сброс через ~200 с, снова SPL | сработал watchdog, ядро не подало признаков жизни |

Причина: в конфигурации `linux-lts` для `armv7` нет драйвера UART Xilinx
(`CONFIG_SERIAL_XILINX_PS_UART`), поэтому консоль ядра не появляется.
В конфигурации также нет `CONFIG_ARM_AMBA` и `CONFIG_MTD_RAW_NAND`,
поэтому драйвер NAND `PL35X` не включается. Ядро 10,1 Мб по-прежнему
больше раздела `kernel` 10 Мб; для SD это не мешает, для NAND — блокер.
Сброс через 200 с совпадает с таймаутом watchdog U-Boot: в `uEnv.txt`
добавлена команда `run wdstop` перед загрузкой FIT. Третий журнал
`logs/20261205_22fcecd_kernel_boot.log` содержит эту команду
(`uEnv.txt` 131 байт), но поведение не изменилось: `Starting kernel`,
затем сброс. Без вывода ядра отличить остановку ядра от сброса watchdog
нельзя; нужен UART-драйвер в ядре.

Исправление: отдельный конвейер `68 kernel build` и скрипт
`02_tools/20_build_kernel.sh` добавляют UART-консоль, `ARM_AMBA`,
`MTD_RAW_NAND`, `PL35X`, UBI/UBIFS и XZ, проверяют размер ядра и собирают
пакет. В `uEnv.txt` добавлен `run wdstop`. Проверка запуском — qemu-system
с `xilinx-zynq-a9`; FPGA, NAND, Ethernet и реальная плата остаются
за платой (W-16). Результат на плате ещё не проверен.

Вывод по выбору ядра: официальный `linux-lts` в текущем виде не подходит.
Внешние модули не дают консоль и NAND: консоль требует
`SERIAL_XILINX_PS_UART_CONSOLE=y`, а `PL353_SMC` зависит от bool
`ARM_AMBA`. Ядро OpenWrt из `sdr_fm_receiver_zynq_7010` — не Alpine-пакет.
Остаётся пересборка официального APKBUILD с минимальной дельтой конфига
(D-alpine-04), без форка дерева ядра.

## 6. Вариант mainline

В проекте `sdr_fm_receiver_zynq_7010` есть вторая пара загрузчика —
`bootloader/mainline`: SPL 122 020 байт и U-Boot 2026.10 (`u-boot.img`
730 264 байт, commit `5508406…`). Один SPL обслуживает SD и NAND;
`bootcmd` встроен в U-Boot, читает `uEnv.txt` с карты, а при её отсутствии
загружает битстрим из `fpga` и `fit.itb` из `kernel`. Общие
`uboot_env.bin` и `uboot_env_nand.bin` берутся из пары `author`.

Плюсы: современный U-Boot, один SPL для SD и NAND, встроенный `bootcmd`
не зависит от файла окружения, есть драйверы NAND. Минусы: пара не
проверена на реальной плате (в проекте по умолчанию остаётся `author`),
файлы SPL и U-Boot нельзя смешивать с парой `author`, размер FIT и раздел
`kernel` 10 Мб всё равно требуют меньшего ядра.

Рекомендация: сначала проверить текущую пару `author` с `uboot_env.bin`;
после успешной загрузки собрать отдельный вариант `mainline` по W-68
и проверить на SD, затем в NAND. Переключать вариант по умолчанию до
приёмки не следует.

## 7. Загрузка 2026-12-06: mainline и штатное ядро

Журнал `logs/20261206_7931bbc_sd_boot.log` снят с образа
`sdcard-alpine-3.25.0-7931bbc-mainline-none`. Карта загрузилась, U-Boot
и FIT работают, после `Starting kernel ...` вывода нет.

Что показал журнал:

- SPL и U-Boot 2026.10 mainline (`g5508406…`), плата определена;
- `DRAM: ECC disabled 512 MiB` — плата видит 512 Мб, а не 1 Гб;
- `NAND: 256 MiB`, `MMC: mmc@e0100000: 0`, карта 30 Гб;
- `fatls`: `boot.bin`, `u-boot.img`, `uboot_env.bin`, `uEnv.txt`,
  `fit.itb` — все файлы на месте;
- `uEnv.txt` 277 байт прочитан, `fit.itb` 16 015 520 байт загружен;
- FIT: ядро 10 605 056 байт (`Alpine linux-lts`), initramfs
  5 398 651 байт, DTB 10 497 байт, хеши проверены;
- `Starting kernel ...` и тишина.

Причина та же, что в §5: образ `...-none` собран со штатным `linux-lts`;
в нём нет `SERIAL_XILINX_PS_UART`, поэтому ядро не выводит консоль.
Карта и загрузчик исправны.

Для платы нужен образ с собственным ядром:
`sdcard-alpine-3.25.0-3f0954d-mainline-custom` (прогон `69 custom image`
#47662030253, проверен `61 recheck image` #47667120456). Образ `...-none`
остаётся для проверки состава, на плате он даёт пустую консоль.

Новые факты:

- U-Boot сообщает 512 Мб памяти; в дереве устройства заявлен 1 Гб
  (`reg = <0x0 0x40000000>`). Ожидается, что при загрузке U-Boot
  обновляет узел памяти по фактическому размеру; на custom-образе
  проверяется, что `MemTotal` около 490 Мб.
- `mtd list` показывает только `nand0` без разделов: разделы описаны
  в дереве устройства, но U-Boot без `mtdparts` их не печатает.
- `wdstop` есть в окружении mainline по умолчанию
  (`mw f8005000 ABC000`), отдельное определение в `uEnv.txt`
  не требуется.

## 8. Граница проверки

Журналы содержат четыре попытки загрузки с SD. Первая остановилась
на приглашении U-Boot; вторая и третья дошли до `Starting kernel`
и завершились сбросом watchdog; четвёртая (mainline, штатное ядро)
дошла до `Starting kernel` и не вывела ничего. Исправление
`uboot_env.bin` проверено сборкой #37 и составом FAT. Исправление UART
и NAND проверяется сборкой ядра; загрузка с custom-образом на плате
ещё не выполнялась.
