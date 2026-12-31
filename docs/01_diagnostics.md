# Диагностика загрузки Antminer S9

> Дата: 01.01.2027.

**Содержание**

- [1. Назначение](#1-назначение)
- [2. Что проверяет скрипт](#2-что-проверяет-скрипт)
- [3. Пользователи и пароли по умолчанию](#3-пользователи-и-пароли-по-умолчанию)
- [4. Подготовка карты и консоли](#4-подготовка-карты-и-консоли)
  - [4.1. Определение карты и защита от записи](#41-определение-карты-и-защита-от-записи)
- [5. Проверки до загрузки](#5-проверки-до-загрузки)
- [6. Запуск проверки на плате](#6-запуск-проверки-на-плате)
- [7. Проверка перед выпуском](#7-проверка-перед-выпуском)
- [8. NAND](#8-nand)
  - [8.1. Резервная копия](#81-резервная-копия)
  - [8.2. Файловая система корня](#82-файловая-система-корня)
- [9. Передача журнала](#9-передача-журнала)
- [10. Автозапуск](#10-автозапуск)
- [11. Типовые ошибки](#11-типовые-ошибки)
- [12. Ограничения](#12-ограничения)
- [13. Источники](#13-источники)
- [14. Граница проверки](#14-граница-проверки)

## 1. Назначение

Скрипт `/myscripts/run_diag_boot.sh` собирает состояние платы в один
журнал: от аргументов загрузчика до служб Alpine. Журнал виден на консоли
UART и сохраняется в файл. Скрипт входит в образ для загрузки с SD-карты
и из NAND; режим проверок определяется источником корня.

Исходник — шаблон `scripts/run_diag.sh`. Сборка подставляет значения
`scripts/*.env` и ставит его в образ как `/myscripts/run_diag_boot.sh`
с правами `0777`.

## 2. Что проверяет скрипт

Проверки идут группами. Каждая строка получает метку `PASS`, `FAIL` или
`SKIP`; итог — `TOTAL pass=N fail=N skip=N` и `RESULT: PASS|FAIL`.
Предупреждение печатается как `SKIP` с пометкой `warning`.

- система: ядро, Alpine, имя узла, время работы, монтирование `/sys`
  и `/dev/pts`;
- источник корня (`sd` — `/dev/mmcblk0p2`, `nand` — `ubi0:rootfs`):
  от него зависит, какие проверки носителя обязательны, а какие дают
  `SKIP` (например, отсутствие SD-карты при загрузке из NAND);
- передача от U-Boot: `/proc/cmdline` (корень SD или NAND), дерево
  устройства (`/proc/device-tree` или `/sys/firmware/devicetree/base`);
- ядро: конфигурация, модули, встроенный драйвер NAND, ошибки в `dmesg`;
- память и процессор: не меньше 400 Мб, два ядра Cortex-A9;
- носители: разделы, монтирование, файлы загрузки на FAT, карта и её режим;
- NAND и MTD: `/proc/mtd`, `mtdinfo`, `ubinfo`;
- сеть: адрес, маршрут, DNS, `apk update` (одна повторная попытка при
  отказе; вывод последних строк печатается в консоль);
- службы и доступ: `getty`, `dropbear`, `antminer-mac` и MAC `eth0`,
  пароль `root`, сокеты;
- время: `date` (местное и UTC), `/etc/timezone`, правдоподобность года,
  `chronyc tracking`, `hwclock`.

Полный `dmesg` сохраняется отдельным файлом. В журнал попадают только
строки с ошибками. Загрузочный FAT-раздел монтируется только для чтения.

## 3. Пользователи и пароли по умолчанию

В образе две учётные записи с временным паролем `alpine` (хеш SHA-512
задаёт `scripts/build_rootfs.sh`):

| Пользователь | Пароль | Назначение |
|---|---|---|
| `root` | `alpine` | консоль `ttyPS0` (строка в `/etc/securetty`) и SSH |
| `alpine` | `alpine` | тестовый пользователь без прав администратора |

Dropbear по умолчанию разрешает вход `root` по паролю: в Alpine
`DROPBEAR_OPTS=""`, запрет включается опцией `-w`. После первой
загрузки на плате пароль `root` меняется командой `passwd`.
В образе `root` разблокирован только для отладки.

## 4. Подготовка карты и консоли

Образ пишется на microSD-карту целиком, а не копированием файла на раздел.

Linux:

```bash
gzip -dc sdcard-alpine-3.25.0-e02220b-mainline-custom.img.gz \
  | dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Имя файла взято для примера (коммит `e02220b`); подставьте свой коммит
из имени скачанного образа. `of=/dev/sdX` — устройство карты.

Windows: распакуйте `.img.gz` в `.img` (7-Zip), затем запишите образ.
Rufus использует режим DD, Win32DiskImager — файл образа и устройство карты.

Карта со старой системой очистки не требует: образ заменяет таблицу
разделов. Перемычки для загрузки с SD — `0 1 0 1`, для NAND — `0 1 0 0`.

Консоль UART в Windows открывается в PuTTY: COM-порт платы, скорость
115200, 8 бит, без чётности, один стоповый бит. Питание подаётся после
открытия консоли — вывод загрузчика и ядра должен появиться в окне.

### 4.1. Определение карты и защита от записи

Слот microSD сообщает о вставке карты по линии MIO46 (`CD_SW`): ядро
печатает `Got CD GPIO`, карта появляется как `mmc0:0001 SD16G`.
Защита от записи подключена к MIO50 (`CD_WP`), но намеренно не
используется: `xlnx,has-wp = <0x0>`, на исправной плате
`/sys/block/mmcblk0/ro` равен 0. Это не дефект: корень лежит на карте.

Если ядро пишет `mmcblk0 ... (ro)` и корень не перемонтируется
в запись, причина — карта или адаптер, а не плата: проверьте другую
карту. В mainline-ядре драйвер `sdhci-of-arasan` не читает
`xlnx,has-wp`; при исправной карте в DTS добавляется стандартное
`disable-wp`. Источник — [05_board_peripherals_ru.md, раздел «Определение
карты и защита от записи»](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/05_board_peripherals_ru.md#%D0%BE%D0%BF%D1%80%D0%B5%D0%B4%D0%B5%D0%BB%D0%B5%D0%BD%D0%B8%D0%B5-%D0%BA%D0%B0%D1%80%D1%82%D1%8B-%D0%B8-%D0%B7%D0%B0%D1%89%D0%B8%D1%82%D0%B0-%D0%BE%D1%82-%D0%B7%D0%B0%D0%BF%D0%B8%D1%81%D0%B8).

## 5. Проверки до загрузки

Прервите автозагрузку любой клавишей и выполните команды:

```text
bdinfo
printenv
mmc info
fatls mmc 0:1
nand info
mtd list
```

Ключевое:

- память — не меньше 400 Мб (платы на 512 или 1024 Мб);
- FAT-раздел `ALPINE_BOOT` содержит `boot.bin`, `u-boot.img`,
  `uEnv.txt`, `fit.itb`, `uboot.bin`, `fit.nand.itb`;
- NAND — 256 Мб; разделы `boot`, `uboot`, `fpga`, `uboot_env`, `kernel`,
  `rootfs` видны в `mtd list`;
- `printenv` показывает `bootcmd`, который читает `uEnv.txt` с `mmc 0:1`,
  а без карты грузит FIT из NAND. Загрузчик — mainline U-Boot 2026.10
  с `CONFIG_ENV_IS_NOWHERE`; приглашение U-Boot или `distro_bootcmd`
  означают, что загружен не тот образ.

Если `nand info` или `mtd list` недоступны, загрузчик собран без NAND:
проверка NAND переносится в Alpine. Загрузка продолжается командой `boot`.

## 6. Запуск проверки на плате

Для платы используется образ с собственным ядром (`...-custom`); другой
вид ядра конвейер не собирает.

После загрузки Alpine появляется приглашение `zynq-alpine login:`. Вход
выполняется учётной записью из раздела 3.

По UART:

```bash
sh /myscripts/run_diag_boot.sh
```

Быстрая проверка без сети и полного `dmesg`:

```bash
sh /myscripts/run_diag_boot.sh --quick --no-network
```

По SSH:

```bash
ssh root@192.168.1.50 'sh /myscripts/run_diag_boot.sh'
scp root@192.168.1.50:/var/log/board-diag-latest.log .
```

Адрес `192.168.1.50` — пример; подставьте адрес платы из вывода `ip addr`.

Параметры:

| Параметр | Действие |
|---|---|
| `--no-network` | пропускает `ping`, DNS и `apk update` |
| `--quick` | пропускает монтирование загрузочного раздела и полный `dmesg` |
| `--qemu` | проверяет только содержимое образа |
| `--help` | печатает справку |

Скрипт печатает ход проверки на консоль и пишет журнал:

```text
/var/log/board-diag-<ГГГГММДД>-<ЧЧММСС>.log
/var/log/board-diag-latest.log
/var/log/board-diag-dmesg-<ГГГГММДД>-<ЧЧММСС>.log
```

Итог:

```bash
tail -n 20 /var/log/board-diag-latest.log
```

Код возврата: 0 — меток `FAIL` нет, 1 — есть метки `FAIL`, 2 — скрипт
не смог начать работу.

## 7. Проверка перед выпуском

Сборка проверяет образ до публикации. Шаг `2.11 qemu smoke` задания
`02 build image` запускает `scripts/qemu_smoke.sh`, а тот — скрипт в режиме
`--qemu` внутри собранного корня. Проверяются файлы образа, а не плата: `apk`, `busybox`,
initramfs, модуль `sdhci-of-arasan`, права
`/myscripts`, `getty` на `ttyPS0`, служба `dropbear`, пароль `root`.
Проверки загрузчика, носителей, NAND, сети и служб получают `SKIP`.

Ручной запуск:

```bash
sh scripts/qemu_smoke.sh .
```

Нужны `qemu-user` и `proot` (в конвейере ставится статический proot v5.5.0);
скрипт запускает `chroot` и `proot` через `sudo`, поэтому нужны права root.
Результат сохраняется в журналы `qemu-smoke.log` и `board-diag-qemu.log`
каталога `build/qemu` и входит в артефакт `build-reports-<sha7>`. Проверка
подтверждает состав образа, но не заменяет загрузку на плате.

Состав пакетов образа — `scripts/packages.env`; сборка проверяет
доступность каждого пакета в индексе `apk` до установки.

## 8. NAND

Скрипт проверяет NAND только на чтение: `/proc/mtd`, `mtdinfo`, `ubinfo`.
Копии разделов и выбор файловой системы — отдельные шаги. Собственное
ядро содержит стек NAND, UBI и UBIFS (`scripts/build_kernel.sh`); если
`/proc/mtd` отсутствует, проверка даёт `SKIP`.

При загрузке из NAND (`root=ubi0:rootfs`) проверки SD-карты и меток
`ALPINE_BOOT`/`ALPINE_S9` без карты получают `SKIP`; корень и разделы NAND
проверяются как основные.

### 8.1. Резервная копия

Критические разделы `boot`, `uboot`, `fpga`, `uboot_env`, `kernel`
занимают около 17,5 Мб и помещаются на FAT-раздел 32 Мб:

```bash
mkdir -p /mnt/boot
mount -o rw /dev/mmcblk0p1 /mnt/boot
for p in 0 1 2 3 4; do
  nanddump -f "/mnt/boot/nand-mtd$p.bin" "/dev/mtd$p"
done
sha256sum /mnt/boot/nand-mtd*.bin > /mnt/boot/nand-sha256.txt
sync
umount /mnt/boot
```

Раздел `rootfs` — 238,5 Мб, на FAT он не помещается. Копия кладётся
в корень SD-карты или передаётся по SSH:

```bash
nanddump -f /root/nand-mtd5.bin /dev/mtd5
scp root@192.168.1.50:/root/nand-mtd5.bin .
```

Адрес `192.168.1.50` — пример адреса платы.

### 8.2. Файловая система корня

| Вариант | Как работает | Ограничения |
|---|---|---|
| UBIFS-том `rootfs` | `ubiformat`, `ubiattach`, `ubimkvol`, монтирование `ubi0:rootfs` | нужны утилиты `mtd-utils-ubi` |
| `ubiblock` и ext4 | том UBI открывается как блочное устройство, поверх — ext4 | только чтение, меньше свободного места |
| ext4 на `mtd5` | `mkfs.ext4 /dev/mtd5` | нет выравнивания износа и обхода плохих блоков |

Рекомендуется UBIFS-том: `ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs`.
Эту схему применяет `nand_install` (образец — `sdr_fm_receiver_zynq_7010`);
установщик Alpine — `/usr/sbin/nand_install`, исходник
`scripts/nand_install.sh`, порядок — `docs/03_nand_install.md`.
Вариант `ubiblock` остаётся запасным.

Для раздела `kernel` 10 Мб собран пакет ядра: первая сборка (Linux 7.3.7)
дала `zImage` 5,87 Мб; размер `zImage` текущего ядра проверяет
`scripts/build_kernel.sh` перед упаковкой (предел — размер раздела `kernel`
из `scripts/nand.env`). NAND-стек встроен в ядро, initramfs собирается
без `ubi` и становится меньше.

## 9. Передача журнала

Три способа:

- FAT-раздел: скопировать `/var/log/board-diag-latest.log` на
  `ALPINE_BOOT`, выключить плату, извлечь карту;
- SSH: `scp root@<адрес-платы>:/var/log/board-diag-latest.log .`;
- вывод консоли: PuTTY сохраняет сеанс целиком. Файл содержит и вывод
  загрузчика, и журнал Alpine.

## 10. Автозапуск

Проверка запускается вручную. Для журнала каждой загрузки создайте службу
OpenRC `local`:

```bash
mkdir -p /etc/local.d
cat > /etc/local.d/board-diag.start <<'EOF'
#!/bin/sh
sh /myscripts/run_diag_boot.sh >/dev/null 2>&1
EOF
chmod +x /etc/local.d/board-diag.start
rc-update add local default
```

Служба работает после остальных. Для быстрого варианта добавьте `--quick`.

## 11. Типовые ошибки

| Симптом | Причина | Действие |
|---|---|---|
| В консоли нет вывода | неверный COM-порт или скорость, перемычки, карта не читается | проверить PuTTY, 115200 8N1, перемычки `0 1 0 1`, перезаписать карту |
| Загрузчик остаётся в приглашении | на FAT нет `uEnv.txt` или загружен не тот образ | проверить состав `ALPINE_BOOT`: `boot.bin`, `u-boot.img`, `uEnv.txt`, `fit.itb`, `uboot.bin`, `fit.nand.itb` |
| `fit.itb` не найден | `uEnv.txt` не загружен или неверная метка FAT | проверить `uEnv.txt` и метку `ALPINE_BOOT` |
| Корень не монтируется | нет `/dev/mmcblk0p2`, неверная таблица разделов | проверить `blkid`, `fdisk -l`, вывод ядра о `mmcblk0` |
| `apk update` завершается ошибкой | нет маршрута, DNS или время сброшено | проверить `ip route`, `/etc/resolv.conf`, `date -u` |
| `dropbear` не запущен | нет ключей узла или служба не включена | `rc-service dropbear restart`, проверить `/etc/dropbear` |
| `RESULT: FAIL` | одна или несколько групп с меткой `FAIL` | найти строки `FAIL` в журнале и устранить причину |
| Корень смонтирован только для чтения | карта или адаптер с защитой от записи; ядро пишет `mmcblk0 ... (ro)` | проверить переключатель адаптера, попробовать другую карту |
| `eth0` отсутствует, `No such device` | служба `hwdrivers` не стартовала (`needs ... service 'dev'`), модуль `macb` не загружен | проверить `rc-service hwdrivers`, загрузить `modprobe macb` |
| `eth0` есть, DHCP завершается ошибкой `AF_PACKET` | модуль `af_packet` не загружен или вырезан из корня | добавить `af_packet` в `/etc/modules`, сохранить `net/packet` |
| `eth0` link up, DHCP не получает лиз | случайный MAC U-Boot, MAC-фильтр порта или VLAN | сверить MAC в логах DHCP; в образе служба `antminer-mac` ставит постоянный `02:…` |
| `apk update`: `TLS: server certificate not trusted` | на плате нет RTC/NTP, часы на 1970 — сертификаты не вступили в силу | дождаться `chronyd` (время ставится после сети: `Europe/Moscow`, NTP `0.ru.pool.ntp.org`, `1.ru.pool.ntp.org`, `0.europe.pool.ntp.org`); проверить `date` |
| `chronyc tracking`: `Segmentation fault`, `Could not open /dev/urandom` | инструмент `chronyc` не работает на плате | диагностика считает это предупреждением; синхронизацию подтверждает `date` и проверка года |
| `antminer-mac`: `Read-only file system`, случайный MAC | служба стартовала до перемонтирования корня: `after root` не упорядочивает службы разных runlevel | в `depend()` стоит `need modules root`; проверка — `постоянный MAC eth0 равен /etc/antminer-mac` |
| `/sys is not mounted`, `device tree model is missing` | загрузка без initramfs: OpenRC не монтирует `/sys` | служба `pseudofs` в `sysinit` (`build_rootfs.sh`); `/proc/device-tree` — ссылка на `/sys/firmware/devicetree/base` |
| PuTTY SSH: `server refused to start shell/command` | без initramfs не смонтирован `/dev/pts`: dropbear не открывает псевдотерминал | та же служба `pseudofs` монтирует `/dev/pts`; проверка — `grep /dev/pts /proc/mounts` |
| `ssh: not found` на плате | `openssh-client` не входил в образ | пакет добавлен в `packages.env` (`ssh`, `scp`, `sftp`) |
| `SD card is not detected` при `boot source: nand` | в старом скрипте проверка карты всегда давала `FAIL` | обновлённый скрипт определяет `boot source` и даёт `SKIP` без карты |
| `apk update failed` | в журнал писалась только строка отказа | обновлённый скрипт повторяет попытку и печатает последние 15 строк вывода `apk update` |
| Нет `mc`, `nano`, `less` | пакеты не входили в образ | добавлены в `packages.env` |
| `Login incorrect` для `root` | пароль не совпадает с временным `alpine`, пустой пароль `login` не принимает | пересобрать с явным SHA-512 хешем |

## 12. Ограничения

Скрипт видит состояние, которое доступно Alpine. Загрузчик, FPGA,
радиотракт и пропускную способность Ethernet он не проверяет. Запись
в NAND не выполняется: разделы только читаются. Проверка SSH ограничена
запущенной службой и слушающим сокетом; вход с другого узла выполняется
вручную.

Mainline U-Boot 2026.10 собран с `CONFIG_ENV_IS_NOWHERE`: окружение
в NAND не хранится, `bootcmd` и `bootargs` встроены в образ. Раздел
`uboot_env` остаётся в таблице разделов и не используется.

## 13. Источники

- `scripts/run_diag.sh` — скрипт проверки.
- `scripts/build_rootfs.sh` — установка скрипта,
  времени/NTP, `/etc/nanorc` и `/etc/profile.d/prof.sh`.
- `scripts/packages.env` — состав пакетов образа.
- `scripts/sources.env` — ветка и зеркала `apk` (`build_rootfs.sh`
  строит из них `/etc/apk/repositories` образа).
- `scripts/nand_install.sh` — установщик NAND (`docs/03_nand_install.md`).
- `scripts/qemu_smoke.sh` — проверка образа перед выпуском.
- `scripts/uenv.txt` — аргументы загрузки `fit.itb` и корня.
- `sources_ro/dts/zynq-s9.dts` — разделы NAND.
- `sources_ro/bootloader/mainline/` — mainline U-Boot 2026.10
  (SPL, U-Boot для SD и NAND) из `zevs44/sdr_fm_receiver_zynq_7010`.
- [05_board_peripherals_ru.md, раздел «Определение карты и защита от записи»](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/05_board_peripherals_ru.md#%D0%BE%D0%BF%D1%80%D0%B5%D0%B4%D0%B5%D0%BB%D0%B5%D0%BD%D0%B8%D0%B5-%D0%BA%D0%B0%D1%80%D1%82%D1%8B-%D0%B8-%D0%B7%D0%B0%D1%89%D0%B8%D1%82%D0%B0-%D0%BE%D1%82-%D0%B7%D0%B0%D0%BF%D0%B8%D1%81%D0%B8)
  — MIO46, MIO50, `ro = 0` на исправной плате.
- [04_board_check_ru.md](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/04_board_check_ru.md)
  — проверки U-Boot и подготовка носителя.
- [03_nand_install_ru.md](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/03_nand_install_ru.md)
  — установка в NAND и UBIFS-том.

## 14. Граница проверки

Проверено: сборка включает скрипт в `/myscripts`; shellcheck проверяет
синтаксис и сообщения; qemu smoke проходит на собранном корне под proot.
На реальной плате 19.12.2026 подтверждены загрузка с SD, консоль, корень
в запись, разделы NAND, вход `root`, сеть (`ping`, `apk update` после
синхронизации времени), `Europe/Moscow`, `nano`/`mc`, зеркала из
`/etc/apk/repositories`; журналы загрузки образов `e02220b` и `34430a3`.
Подтверждено: до синхронизации времени `apk update` даёт `TLS: server
certificate not trusted`, после `chronyd` — проходит без предупреждений;
DHCP-лиз получен в фоне (`192.168.10.75/24`, шлюз/DNS `192.168.10.1`).
Образ `27b40f5` загрузился с NAND без карты (журнал загрузки): SPL NAND on-die ECC, U-Boot, ветка `fpga`,
FIT, корень `ubi0:rootfs` в записи, DHCP `192.168.10.25/24`, `chronyc`
сработал. Диагностика с NAND дала `TOTAL pass=14 fail=3 skip=12`:
причины — без initramfs не смонтирован `/sys` (дерево устройства,
`lsmod`, `ubinfo`), чужая проверка SD-карты и отказ `apk update`,
вывод которого ушёл в файл на плате; `antminer-mac` снова до
перемонтирования корня.
Не проверено: исправления `pseudofs`, `need modules root` и обновлённого
`run_diag.sh` на реальной плате, а также образы `7e24759` (выпуск), `247ca4a`
(ядро 7.3.11), `f60b9b4`, `705fa5b`, `2b24b06`, `a40347b` и `6075138` — нужен запуск на плате; причина отказа `apk update`
на NAND-загрузке. Владелец сообщил 19.12.2026:
на плате нет команды `ssh`, PuTTY по SSH сбрасывает сеанс с
`server refused to start shell/command` (без `/dev/pts`); исправлено
в `pseudofs` и `packages.env` (`openssh-client`) — проверяется новой
загрузкой.
