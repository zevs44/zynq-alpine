# Инженерные заметки: сборка ядра, образа и запись в NAND

> Дата: 19.12.2026. Канон: `.standards.version`.

**Содержание**

- [1. Итог](#1-итог)
- [2. Сборка ядра](#2-сборка-ядра)
  - [2.1. Исходники и дельта конфигурации](#21-исходники-и-дельта-конфигурации)
  - [2.2. Проверка результата](#22-проверка-результата)
  - [2.3. Сборка в конвейере `080`](#23-сборка-в-конвейере-080)
- [3. Сборка корня и образа](#3-сборка-корня-и-образа)
  - [3.1. Пакеты и репозитории](#31-пакеты-и-репозитории)
  - [3.2. Загрузка без initramfs](#32-загрузка-без-initramfs)
  - [3.3. Служба `antminer-mac` и порядок запуска](#33-служба-antminer-mac-и-порядок-запуска)
  - [3.4. Время, сеть и `apk`](#34-время-сеть-и-apk)
- [4. Запись в NAND](#4-запись-в-nand)
  - [4.1. Разделы и раскладка](#41-разделы-и-раскладка)
  - [4.2. On-die ECC и запись блока целиком](#42-on-die-ecc-и-запись-блока-целиком)
  - [4.3. Две копии U-Boot](#43-две-копии-u-boot)
  - [4.4. Корень UBIFS и FIT без initramfs](#44-корень-ubifs-и-fit-без-initramfs)
  - [4.5. Раздел `fpga` и ветка `bootcmd`](#45-раздел-fpga-и-ветка-bootcmd)
- [5. Что показал журнал `27b40f5`](#5-что-показал-журнал-27b40f5)
- [6. Найденные особенности и исправления](#6-найденные-особенности-и-исправления)
- [7. Источники](#7-источники)
- [8. Граница проверки](#8-граница-проверки)

## 1. Итог

Образ `27b40f5` загружается с NAND без SD-карты: SPL читает `boot.bin`
с внутрикристальным ECC, U-Boot поднимается, встроенный `bootcmd`
проходит ветку без карты, ядро стартует и монтирует корень
`ubi0:rootfs` в запись. Загрузка подтверждена журналом
`logs/20261219_27b40f5_sd_nand_boot.log` (разбор —
`01_docs/24_nand_boot_log.md`).

Диагностика на NAND-загрузке дала `TOTAL pass=14 fail=3 skip=12` и
`RESULT: FAIL`. Три отказа относятся к настройкам сборки и проверкам,
рассчитанным на SD-загрузку, а не к ядру: на плате без initramfs
не смонтирован `/sys`, служба `antminer-mac` не успела записать
`/etc/antminer-mac` до перемонтирования корня, а проверка SD-карты
ожидала карту. Исправления — раздел 6.

## 2. Сборка ядра

### 2.1. Исходники и дельта конфигурации

Ядро собирает `00_repo/scripts/build_kernel.sh` из исходников kernel.org
(`linux-7.3.7.tar.xz` и патч `patch-7.3.7.xz`) с конфигурацией Alpine
`linux-lts` для `armv7` (`lts.armv7.config`). Адреса, версии и суммы
SHA-512 закреплены в `00_repo/scripts/kernel.env`. Конфигурация берётся
по неизменяемому коммиту aports (`KERNEL_CONFIG_URL`): ветка `3.25-stable`
15.12.2026 перешла на 7.3.9, сумма конфигурации 7.3.7 перестала совпадать,
и прогон `080` #50533093248 упал на `checksum mismatch: lts.armv7.config`.
Полная копия конфигурации не хранится: к официальной добавляется фрагмент
из 15 опций, остальные значения даёт `make olddefconfig`.

Фрагмент включает три группы опций:

- консоль и плата: `CONFIG_SERIAL_XILINX_PS_UART=y`,
  `CONFIG_SERIAL_XILINX_PS_UART_CONSOLE=y`, `CONFIG_GPIO_ZYNQ=m`,
  `CONFIG_XILINX_XADC=m`;
- NAND-стек встроен (`=y`): `CONFIG_ARM_AMBA`, `CONFIG_MTD`,
  `CONFIG_MTD_NAND_CORE`, `CONFIG_PL353_SMC`, `CONFIG_MTD_RAW_NAND`,
  `CONFIG_MTD_NAND_PL35X`, `CONFIG_MTD_UBI`, `CONFIG_MTD_UBI_BLOCK`,
  `CONFIG_UBIFS_FS`;
- сжатие `zImage`: `CONFIG_KERNEL_XZ=y`, `CONFIG_KERNEL_GZIP=n`.

После `olddefconfig` скрипт проверяет, что девять ключевых символов
действительно получили `=y`: невыполненная зависимость Kconfig
отбрасывает символ без сообщения (LX-004, LX-005). Release ядра
сверяется с `KERNEL_RELEASE` из `kernel.env` (`7.3.7-1-lts`, BL-003);
при расхождении сборка завершается ошибкой.

### 2.2. Проверка результата

- `zImage` в образе `e02220b` — 6 095 360 байт: меньше раздела `kernel`
  NAND (10 485 760 байт). Скрипт отказывает при размере 10 Мб и более.
- Модули устанавливаются с `INSTALL_MOD_STRIP=1`; сборка корня
  отбирает только нужные каталоги (`00_repo/scripts/rootfs.env`),
  запускает `depmod` и проверяет обязательные модули (`sdhci-of-arasan`,
  `ext4`, `jbd2`, `mbcache`, `macb`, `af_packet`, `leds-gpio`,
  `gpio_keys_polled`, `spi-cadence`).
- Запуск проверяет qemu-system-arm `xilinx-zynq-a9`: ядро должно вывести
  `Linux version 7.3.7-1-lts`; паника монтирования корня ожидаема, потому
  что корень не подключён (BL-018, `qemu_kernel_smoke.sh`).
- FPGA, NAND, Ethernet и реальная плата в qemu не проверяются (BL-002):
  их закрывают журналы платы.

### 2.3. Сборка в конвейере `080`

`080 component kernel` публикует Компонент `kernel-custom` Release-ассетом
с `component-ref.txt` (RT-019, RT-020). Сборка занимает около 2 часов;
ускоряет повтор `ccache` (кэш `~/.ccache` по ключу хеша файлов ядра).
Шаг `2.3 install tools` ставит хост-компилятор и `make` (`build-essential`):
на self-hosted раннере их нет, первый прогон `080` #50534389008 упал
на `make: not found`.
Эмулятор `qemu-system-arm` ставится по точной версии пакета из
`00_repo/scripts/tooling.env` (`1:8.2.2+ds-0ubuntu1.20`, Ubuntu 24.04
раннера); шаг `2.4 prepare test environment` до сборки
ядра печатает версию эмулятора, проверяет машину `xilinx-zynq-a9` и
видимость файла хоста (BL-030). Если версия недоступна в репозитории
раннера, шаг печатает установленную версию и список доступных.

## 3. Сборка корня и образа

### 3.1. Пакеты и репозитории

Корень собирается из официального minirootfs Alpine 3.25.0 (`armv7`).
Состав пакетов задан в `00_repo/scripts/packages.env`; сборка после
`apk update` проверяет доступность каждого пакета в индексе `apk` до
установки (AL-007, BL-024) и повторяет сетевые операции до трёх раз.
Зеркала и ветка — `00_repo/scripts/apk_repositories.txt` (`main` и
`community` одной ветки, AL-002, AL-003). Пакет `nand-utils` в Alpine 3.25
отсутствует: установщику нужны `mtd-utils`, `mtd-utils-flash`,
`mtd-utils-nand`, `mtd-utils-ubi`.

В корень копируются `/myscripts/run_diag_boot.sh` (права `0777`, LX-001,
LX-002) и `/usr/sbin/nand_install` (`0755`), а также
`overlay/etc/nanorc` и `overlay/etc/profile.d/prof.sh`.

### 3.2. Загрузка без initramfs

SD-загрузка идёт через `fit.itb` с initramfs: его init монтирует `/sys`,
`/dev/pts` и `/dev/shm`. Загрузка из NAND использует `fit.nand.itb`
без initramfs, поэтому после перехода в корень их монтирует OpenRC.
В образе `27b40f5` этих монтирований не было: OpenRC 0.64.3 записал
только «Mounting /proc» и «Mounting /run». Последствия:

- `/proc/device-tree` — ссылка на `/sys/firmware/devicetree/base`;
  без `/sys` диагностика не видела модель дерева устройства;
- `lsmod` не открывал `/sys/module/*/holders`, размеры модулей
  печатались как `-2 -2`;
- `ubinfo -a` не читал UBI, хотя корень смонтирован с `ubi0:rootfs`;
- SSH без `/dev/pts` не получил бы псевдотерминал.

Исправление в `00_repo/scripts/build_rootfs.sh`: служба OpenRC `pseudofs`
в runlevel `sysinit` монтирует недостающие `/sys`, `/dev/pts` и `/dev/shm`
(проверка по `/proc/mounts`, повторное монтирование не выполняется).
На SD-загрузке служба находит файловые системы уже смонтированными
и ничего не меняет.

### 3.3. Служба `antminer-mac` и порядок запуска

Служба `antminer-mac` создаёт `/etc/antminer-mac` со стабильным
локально администрируемым MAC `02:…` и назначает его `eth0` до
`networking`. В `76a2535` служба стояла в runlevel `boot` и падала на
чтении `/etc/antminer-mac`: корень ещё смонтирован только для чтения.
Перенос в `default` и `after root` (`d76b200`) результата не дали:
в OpenRC 0.64 зависимости `after` действуют в пределах одного runlevel,
а `root` — служба загрузки. В журнале `27b40f5` обе загрузки снова
показывают `can't create /etc/antminer-mac: Read-only file system`
и случайный MAC от U-Boot.

Исправление: `depend()` службы требует `need modules root` вместо
`after root`; `need` гарантирует, что служба `root` (перемонтирование
в запись) завершится раньше `antminer-mac`. Проверка результата в
диагностике: служба запущена, `/etc/antminer-mac` существует, MAC `eth0`
равен сохранённому.

### 3.4. Время, сеть и `apk`

На плате нет RTC: до синхронизации `chronyd` часы стоят на 1970,
и `apk update` печатает `TLS: server certificate not trusted`.
После сети `chronyd` переводит часы на текущую дату (`Europe/Moscow`,
NTP `0.ru.pool.ntp.org`, `1.ru.pool.ntp.org`,
`0.europe.pool.ntp.org`). Пакет `chronyd` не создаёт права на
`/dev/urandom` в момент старта до `devtmpfs` — это отдельная
особенность платы, в образе не исправляется.

`udhcpc` в `ifupdown-ng` запускается с `-b`: первая попытка часто
не получает лиз, клиент уходит в фон и получает адрес позже. На NAND
адрес получился `192.168.10.25/24`, шлюз и DNS — `192.168.10.1`.
`chronyc tracking` на плате в SD-загрузке завершался ошибкой, в NAND
сработал штатно (`Reference ID`, `Leap status: Normal`).

## 4. Запись в NAND

### 4.1. Разделы и раскладка

| Раздел | mtd | Смещение в NAND | Размер | Что пишет установщик |
|---|---|---|---|---|
| `boot` | mtd0 | `0x000000` | 512 Кб | `boot.bin` (SPL), дополнен `0xFF` до 128 Кб |
| `uboot` | mtd1 | `0x080000` | 2,5 Мб | `uboot.bin` дважды: `0x0` и `0x140000` раздела |
| `fpga` | mtd2 | `0x300000` | 4 Мб | не пишется, не стирается |
| `uboot_env` | mtd3 | `0x700000` | 512 Кб | не пишется (окружение не хранится) |
| `kernel` | mtd4 | `0x780000` | 10 Мб | `fit.nand.itb` без initramfs |
| `rootfs` | mtd5 | `0x1180000` | 238 Мб | `ubiformat`, том `rootfs`, образ UBIFS |

Размеры разделов и их порядок задаёт DTS платы
(`00_repo/sources_ro/dts/zynq-s9.dts`); установщик берёт имена из
`/proc/mtd` и отказывается работать, если какого-то раздела нет.

### 4.2. On-die ECC и запись блока целиком

Первая установка (`76a2535`) писала разделы через `flash_erase` и
`nandwrite -p` постранично. Плата не стартовала: красный светодиод,
UART пуст. Причина по заметкам проекта `zynq-pcm5102` — BootROM не
прочитал `boot.bin`: запись с аппаратным ECC PL353 и без дополнения
образа до целого блока стирания не воспроизводит раскладку, которую
ожидает BootROM.

В `27b40f5` установщик `00_repo/scripts/nand_install.sh`:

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
блоков из `1908`).

### 4.3. Две копии U-Boot

SPL ищет `u-boot.img` в NAND по смещению `0x80000` (начало раздела
`uboot`); при ошибке чтения он берёт копию по `0x1C0000` (смещение
`0x140000` внутри раздела `uboot`). Установщик пишет обе копии и
проверяет каждую `nanddump` + `cmp`. В `76a2535` резервная копия
не писалась.

### 4.4. Корень UBIFS и FIT без initramfs

Раздел `rootfs` форматируется `ubiformat`, затем создаётся том `rootfs`
(`ubimkvol`), образ UBIFS копируется через `ubiupdatevol`. Ядро монтирует
корень само: `ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs rootwait
clk_ignore_unused` — UBI и UBIFS встроены в ядро (`=y`), initramfs
для NAND не нужен. Первый запуск монтирует UBIFS в режиме R/O,
OpenRC перемонтирует корень в запись через службу `root`.

FIT для NAND собирает `00_repo/scripts/build_fit.sh` рядом с `fit.itb`
(ядро и DTB, без initramfs); `verify_sd_image.sh` проверяет его структуру
и размер против раздела `kernel`.

### 4.5. Раздел `fpga` и ветка `bootcmd`

Встроенный `bootcmd` mainline U-Boot без карты выполняет:

```text
setenv bootargs console=ttyPS0,115200 ubi.mtd=5 root=ubi0:rootfs \
  rootfstype=ubifs rootwait clk_ignore_unused;
nand read 0x2000000 0x300000 0x400000; unzip 0x2000000 0x2100000;
fpga loadb 0 0x2100000 ${filesize};
nand read 0x2000000 0x780000 0xa00000; bootm 0x2000000
```

Установщик раздел `fpga` не пишет и не стирает: битстрим PL в образ
не входит (Q3). На проверенной плате в разделе `fpga` остался заводской
битстрим (`design_1_wrapper`, Version 2023.2.2, 2 083 740 байт):
`unzip` и `fpga loadb` отработали штатно, и это не мешает загрузке.
Если `fpga` пуст, команды `unzip` и `fpga loadb` могут завершиться
ошибкой; `bootcmd` разделяет команды `;`, поэтому следующие `nand read`
и `bootm` выполняются в любом случае. Проверка на плате с пустым
разделом `fpga` не выполнялась.

## 5. Что показал журнал `27b40f5`

Журнал `logs/20261219_27b40f5_sd_nand_boot.log` содержит два запуска
в одном сеансе PuTTY:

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

## 6. Найденные особенности и исправления

| Наблюдение | Причина | Исправление |
|---|---|---|
| `/proc/device-tree/model` не найден, `lsmod` с ошибками, `ubinfo` не читает UBI | без initramfs OpenRC не монтирует `/sys` | служба `pseudofs` в `sysinit`: `/sys`, `/dev/pts`, `/dev/shm` (`build_rootfs.sh`) |
| `antminer-mac`: `Read-only file system`, случайный MAC | `after root` не упорядочивает службы из разных runlevel | `need modules root` в `depend()` (`build_rootfs.sh`) |
| диагностика считала отсутствие SD-карты отказом | проверки написаны для SD-загрузки | скрипт определяет источник корня (`sd`/`nand`), проверки карты и меток на NAND дают `SKIP` |
| `sdhci@e0100000 node is not found` даже при смонтированном `/sys` | `find /proc/device-tree` не заходит в ссылку | поиск идёт по `/sys/firmware/devicetree/base` (резерв — `/proc/device-tree`) |
| `NAND driver module is not loaded` на NAND-загрузке | драйвер встроен в ядро, а не модуль | при наличии `/proc/mtd` печатается `PASS: NAND driver is built into the kernel` |
| `apk update failed` на NAND-загрузке при рабочем DNS и верном времени | причина не установлена: в журнал писалась только строка `apk update failed`, вывод ушёл в файл на плате | одна повторная попытка; при отказе в консоль печатаются последние 15 строк вывода |
| `chronyc tracking` в SD-загрузке — ошибка | особенности платы (`/dev/urandom`) | остаётся предупреждением; на NAND `chronyc` сработал |
| PuTTY SSH: `server refused to start shell/command` | на NAND без initramfs `/dev/pts` не смонтирован: dropbear не может открыть псевдотерминал | `pseudofs` монтирует `/dev/pts`; клиенту нужен режим с PTY (по умолчанию) |
| на плате нет команды `ssh` | `openssh-client` не входил в `packages.env` | пакет добавлен в `packages.env` (`ssh`, `scp`, `sftp`) |

## 7. Источники

- `logs/20261219_27b40f5_sd_nand_boot.log` — журнал SD и NAND загрузок
  `27b40f5`.
- `01_docs/24_nand_boot_log.md` — разбор журнала.
- `00_repo/scripts/build_kernel.sh`, `00_repo/scripts/kernel.env` —
  сборка ядра и закреплённые версии.
- `00_repo/scripts/build_rootfs.sh`, `00_repo/scripts/packages.env`,
  `00_repo/scripts/apk_repositories.txt` — сборка корня и образ.
- `00_repo/scripts/nand_install.sh`, `00_repo/docs/03_nand_install.md` —
  запись в NAND.
- `00_repo/scripts/run_diag.sh`, `00_repo/docs/01_diagnostics.md` —
  диагностика платы.
- `00_repo/docs/02_kernel_choice.md` — почему штатное ядро не подходит.
- Заметки проекта `zynq-pcm5102`: `01_docs/43_mainline_nand_install_failure.md`,
  `01_docs/23_nand_boot_failure.md`, `01_docs/45_mainline_nand_success.md`
  — причина незагрузки `76a2535`.

## 8. Граница проверки

Проверено: загрузка образа `27b40f5` с SD и с NAND без карты на плате
(вид из журнала — раздел 5), запись NAND исправленным установщиком,
SPL NAND on-die ECC, ветка `fpga` `bootcmd`, `fit.nand.itb`, ядро,
корень UBIFS в записи, сеть DHCP. Не проверено: сборка после
исправлений `pseudofs`, `need modules root` и `run_diag.sh` — нужна
пересборка `010`; поведение при пустом разделе `fpga`; причина отказа
`apk update` на NAND-загрузке (вывод будет виден в консоли при
следующем запуске диагностики); закрепление версии `qemu-system-arm`
в `080` — проверяется прогоном конвейера.
