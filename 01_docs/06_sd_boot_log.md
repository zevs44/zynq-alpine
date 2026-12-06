# Разбор журнала загрузки SD: U-Boot не читает окружение

> Дата: 2026-12-06. Канон: v3.47.5 (`.standards.version`).
> Журнал: `logs/20261205_a62bfcf_sd_boot.log`.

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

## 7. Граница проверки

Журналы содержат три попытки загрузки с SD. Первая остановилась
на приглашении U-Boot; вторая и третья дошли до `Starting kernel`
и завершились сбросом watchdog. Вывода ядра и Alpine нет ни в одной.
Исправление `uboot_env.bin` проверено сборкой #37 и составом FAT;
исправление UART и NAND проверяется отдельной сборкой ядра. Повторная
загрузка с новым ядром ещё не выполнялась.
