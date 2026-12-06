# Диагностика загрузки Antminer S9

> Дата: 2026-12-06. Канон: v3.47.5 (`.standards.version`).

**Содержание**

- [1. Назначение](#1-назначение)
- [2. Что проверяет скрипт](#2-что-проверяет-скрипт)
- [3. Подготовка карты и консоли](#3-подготовка-карты-и-консоли)
- [4. Проверки до загрузки](#4-проверки-до-загрузки)
- [5. Запуск проверки на плате](#5-запуск-проверки-на-плате)
- [6. Проверка перед выпуском](#6-проверка-перед-выпуском)
- [7. NAND](#7-nand)
- [8. Передача журнала](#8-передача-журнала)
- [9. Автозапуск](#9-автозапуск)
- [10. Типовые ошибки](#10-типовые-ошибки)
- [11. Ограничения](#11-ограничения)
- [12. Источники](#12-источники)
- [13. Граница проверки](#13-граница-проверки)

## 1. Назначение

Скрипт `/myscripts/run_diag_boot.sh` собирает состояние платы в один
журнал: от аргументов загрузчика до служб Alpine. Журнал виден на консоли
UART и сохраняется в файл. Скрипт входит в образ SD-карты.

Исходник — `02_tools/10_run_diag.sh`. Сборка копирует его в образ как
`/myscripts/run_diag_boot.sh` и ставит права `0777` (D-linux-01,
D-linux-02).

## 2. Что проверяет скрипт

Проверки идут группами. Каждая строка получает метку `PASS`, `FAIL` или
`SKIP`; итог — `TOTAL pass=N fail=N skip=N` и `RESULT: PASS|FAIL`.
Предупреждение печатается как `SKIP` с пометкой `warning` (W-89).

- система: ядро, Alpine, имя узла, время работы;
- передача от U-Boot: `/proc/cmdline`, дерево устройства, `fw_printenv`;
- ядро: конфигурация, модули, ошибки в `dmesg`;
- память и процессор: не меньше 400 Мб, два ядра Cortex-A9;
- носители: разделы, монтирование, файлы загрузки на FAT, карта и её режим;
- NAND и MTD: `/proc/mtd`, `mtdinfo`, `ubinfo`;
- сеть: адрес, маршрут, DNS, `apk update`;
- службы и доступ: `getty`, `dropbear`, пароль `root`, сокеты;
- время: `date`, `hwclock`.

Полный `dmesg` сохраняется отдельным файлом. В журнал попадают только
строки с ошибками. Загрузочный FAT-раздел монтируется только для чтения.

## 3. Подготовка карты и консоли

Образ пишется на microSD-карту целиком, а не копированием файла на раздел.

Linux:

```bash
gzip -dc sdcard-alpine-3.25.0-<sha7>-mainline-custom.img.gz \
  | dd of=/dev/sdX bs=4M status=progress conv=fsync
sync
```

Windows: распакуйте `.img.gz` в `.img` (7-Zip), затем запишите образ.
Rufus использует режим DD, Win32DiskImager — файл образа и устройство карты.

Карта со старой системой очистки не требует: образ заменяет таблицу
разделов. Перемычки для загрузки с SD — `0 1 0 1`, для NAND — `0 1 0 0`
(`01_docs/03_task.md` §3).

Консоль UART в Windows открывается в PuTTY: COM-порт платы, скорость
115200, 8 бит, без чётности, один стоповый бит. Питание подаётся после
открытия консоли — вывод загрузчика и ядра должен появиться в окне.

## 4. Проверки до загрузки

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
  `uboot_env.bin`, `uEnv.txt`, `fit.itb`;
- NAND — 256 Мб; разделы `boot`, `uboot`, `fpga`, `uboot_env`, `kernel`,
  `rootfs` видны в `mtd list`;
- `printenv` показывает `bootcmd`, который читает `uEnv.txt` с `mmc 0:1`.
  Если виден `distro_bootcmd`, на FAT нет `uboot_env.bin`.

Если `nand info` или `mtd list` недоступны, загрузчик собран без NAND:
проверка NAND переносится в Alpine. Загрузка продолжается командой `boot`.

## 5. Запуск проверки на плате

Для платы используется образ с собственным ядром (`...-custom`). Образ
`...-none` содержит штатное ядро без консоли UART: загрузчик и FIT
работают, но после `Starting kernel ...` вывода нет.

После загрузки Alpine появляется приглашение `zynq-alpine login:`. Вход
выполняется пользователем `root`; временный пароль образа — `alpine`.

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
ssh root@<адрес-платы> 'sh /myscripts/run_diag_boot.sh'
scp root@<адрес-платы>:/var/log/board-diag-latest.log .
```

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

## 6. Проверка перед выпуском

Сборка проверяет образ до публикации. Шаг `03 qemu smoke` запускает
`02_tools/05_qemu_smoke.sh`, а тот — скрипт в режиме `--qemu` внутри
собранного корня. Проверяются файлы образа, а не плата: `apk`, `busybox`,
initramfs, модуль `sdhci-of-arasan`, `/etc/fw_env.config`, права
`/myscripts`, `getty` на `ttyPS0`, служба `dropbear`, пароль `root`.
Проверки загрузчика, носителей, NAND, сети и служб получают `SKIP`.

Ручной запуск:

```bash
sh 02_tools/05_qemu_smoke.sh .
```

Нужны `qemu-user` и права `sudo` для `chroot`. Результат сохраняется
в `05_images/qemu/board-diag-qemu.log` и входит в артефакт
`verify-reports-<sha7>-none`. Проверка подтверждает состав образа,
но не заменяет загрузку на плате.

## 7. NAND

Скрипт проверяет NAND только на чтение: `/proc/mtd`, `mtdinfo`, `ubinfo`.
Копии разделов и выбор файловой системы — отдельные шаги. На штатном ядре
`linux-lts` драйверов NAND и UBI/UBIFS нет, поэтому `/proc/mtd` может
отсутствовать: проверка даёт `SKIP`. Собственное ядро содержит этот стек
(`02_tools/20_build_kernel.sh`).

### 7.1. Резервная копия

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
scp root@<адрес-платы>:/root/nand-mtd5.bin .
```

### 7.2. Файловая система корня

| Вариант | Как работает | Ограничения |
|---|---|---|
| UBIFS-том `rootfs` | `ubiformat`, `ubiattach`, `ubimkvol`, монтирование `ubi0:rootfs` | нужны утилиты `mtd-utils-ubi` |
| `ubiblock` и ext4 | том UBI открывается как блочное устройство, поверх — ext4 | только чтение, меньше свободного места |
| ext4 на `mtd5` | `mkfs.ext4 /dev/mtd5` | нет выравнивания износа и обхода плохих блоков |

Рекомендуется UBIFS-том: `ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs`.
Эту схему применяет проект `sdr_fm_receiver_zynq_7010` в `nand_install`.
Вариант `ubiblock` остаётся запасным.

Для раздела `kernel` 10 Мб собран пакет ядра с `zImage` 5,87 Мб.
NAND-стек встроен в ядро, initramfs собирается без `ubi` и становится
меньше; FIT с таким initramfs проверяется новым прогоном сборки ядра.

## 8. Передача журнала

Три способа:

- FAT-раздел: скопировать `/var/log/board-diag-latest.log` на
  `ALPINE_BOOT`, выключить плату, извлечь карту;
- SSH: `scp root@<адрес-платы>:/var/log/board-diag-latest.log .`;
- вывод консоли: PuTTY сохраняет сеанс целиком. Файл содержит и вывод
  загрузчика, и журнал Alpine.

## 9. Автозапуск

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

## 10. Типовые ошибки

| Симптом | Причина | Действие |
|---|---|---|
| В консоли нет вывода | неверный COM-порт или скорость, перемычки, карта не читается | проверить PuTTY, 115200 8N1, перемычки `0 1 0 1`, перезаписать карту |
| Загрузчик остаётся в приглашении | на FAT нет `uboot_env.bin` | положить файл на `ALPINE_BOOT` |
| `fit.itb` не найден | `uEnv.txt` не загружен или неверная метка FAT | проверить `uEnv.txt` и метку `ALPINE_BOOT` |
| Корень не монтируется | нет `/dev/mmcblk0p2`, неверная таблица разделов | проверить `blkid`, `fdisk -l`, вывод ядра о `mmcblk0` |
| `apk update` завершается ошибкой | нет маршрута, DNS или время сброшено | проверить `ip route`, `/etc/resolv.conf`, `date -u` |
| `dropbear` не запущен | нет ключей узла или служба не включена | `rc-service dropbear restart`, проверить `/etc/dropbear` |
| `fw_printenv` сообщает ошибку CRC | в `/etc/fw_env.config` не две копии или неверное смещение | сверить строки `0x0` и `0x20000` по 128 Кб |
| `RESULT: FAIL` | одна или несколько групп с меткой `FAIL` | найти строки `FAIL` в журнале и устранить причину |

## 11. Ограничения

Скрипт видит состояние, которое доступно Alpine. Загрузчик, FPGA,
радиотракт и пропускную способность Ethernet он не проверяет. Запись
в NAND не выполняется: разделы только читаются. Проверка SSH ограничена
запущенной службой и слушающим сокетом; вход с другого узла выполняется
вручную.

`fw_printenv` читает две копии окружения по 128 Кб: `/dev/mtd3 0x0 0x20000`
и `/dev/mtd3 0x20000 0x20000`. U-Boot 2016.03 хранит номер копии в байте
flags и выбирает более новую. Конфиг сверен с `files/etc/fw_env.config`
проекта `sdr_fm_receiver_zynq_7010`; на плате чтение проверяется первым
запуском.

## 12. Источники

- `02_tools/10_run_diag.sh` — скрипт проверки.
- `02_tools/06_build_rootfs.sh` — установка скрипта и `/etc/fw_env.config`.
- `02_tools/05_qemu_smoke.sh` — проверка образа перед выпуском.
- `02_tools/08_uenv.txt` — аргументы загрузки `fit.itb` и корня.
- `04_upstream_ro/dts/zynq-s9.dts` — разделы NAND.
- `04_upstream_ro/bootloader/author/uboot_env.bin` — окружение U-Boot
  для загрузки с SD.
- [05_board_peripherals_ru.md](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/05_board_peripherals_ru.md)
  — определение карты и защита от записи.
- [04_board_check_ru.md](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/04_board_check_ru.md)
  — проверки U-Boot и подготовка носителя.
- [docs/03_nand_install_ru.md](https://github.com/zevs44/sdr_fm_receiver_zynq_7010/blob/main/docs/03_nand_install_ru.md)
  — установка в NAND и UBIFS-том.

## 13. Граница проверки

Проверено: сборка включает скрипт в `/myscripts`; shellcheck проверяет
синтаксис и сообщения; qemu smoke проходит на собранном корне. На реальной
плате скрипт не запускался: вывод UART, `/proc/mtd`, ответ `fw_printenv`
и `apk update` подтверждаются только первым запуском.
