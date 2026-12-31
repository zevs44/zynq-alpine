# Сборка корня и SD-образа

> Дата: 01.01.2027.

**Содержание**

- [1. Итог](#1-итог)
- [2. Пакеты и репозитории](#2-пакеты-и-репозитории)
- [3. Службы и загрузка без initramfs](#3-службы-и-загрузка-без-initramfs)
- [4. Время, сеть и `apk`](#4-время-сеть-и-apk)
- [5. Сборка FIT и SD-образа](#5-сборка-fit-и-sd-образа)
- [6. Найденные особенности и исправления](#6-найденные-особенности-и-исправления)
- [7. Источники](#7-источники)
- [8. Граница проверки](#8-граница-проверки)

## 1. Итог

Корень собирается из официального minirootfs Alpine 3.25.0 (`armv7`)
скриптом `scripts/build_rootfs.sh`; пакеты, модули и службы задаются
файлами данных в `scripts/`. Из корня собираются два FIT-контейнера
(`fit.itb` с initramfs для SD и `fit.nand.itb` без initramfs для NAND)
и SD-образ из двух разделов: FAT `ALPINE_BOOT` и ext4 `ALPINE_S9`.

## 2. Пакеты и репозитории

Состав пакетов задан в `scripts/packages.env`: `openrc`, `dropbear`,
`openssh-client`, `ifupdown-ng`, `e2fsprogs`, `mtd-utils`,
`mtd-utils-flash`, `mtd-utils-nand`, `mtd-utils-ubi`, `mkinitfs`,
`u-boot-tools`, `mc`, `nano`, `less`, `chrony`, `tzdata`. Пакет
`nand-utils` в Alpine 3.25 отсутствует: установщику нужны `mtd-utils`,
`mtd-utils-flash`, `mtd-utils-nand`, `mtd-utils-ubi`.

`scripts/build_rootfs.sh` строит `/etc/apk/repositories`
образа из `scripts/sources.env`: зеркала `main` и `community` ветки
`ALPINE_BRANCH`, выведенной из `ALPINE_VERSION`. Сборка после
`apk update` проверяет доступность каждого пакета
в индексе `apk` до установки и повторяет сетевые
операции до трёх раз.

Модули ядра копируются из артефакта Компонента, лишние каталоги
удаляются по `scripts/rootfs.env`; после `depmod` проверяется наличие
обязательных модулей. В корень копируются `/myscripts/run_diag_boot.sh`
(права `0777`) и `/usr/sbin/nand_install` (`0755`), а также
`scripts/overlay/etc/nanorc` и `scripts/overlay/etc/profile.d/prof.sh`.

## 3. Службы и загрузка без initramfs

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

Исправление в `scripts/build_rootfs.sh`: служба OpenRC `pseudofs`
в runlevel `sysinit` (зависимость `before *`) монтирует недостающие
`/sys`, `/dev/pts` и `/dev/shm` (проверка по `/proc/mounts`, повторное
монтирование не выполняется). На SD-загрузке служба находит файловые
системы уже смонтированными и ничего не меняет.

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
в запись) завершится раньше `antminer-mac`. Проверка результата
в диагностике: служба запущена, `/etc/antminer-mac` существует, MAC
`eth0` равен сохранённому.

В образе также включены службы `dev` (совместимость с `hwdrivers`
в OpenRC 0.64, где службы `dev` нет), `modules` в runlevel `boot`,
`networking`, `dropbear`, `chronyd` в `default`; `getty` добавлен
на `ttyPS0`. Initramfs собирается `mkinitfs` с функциями `base mmc ext4`;
функция `ubi` добавляется, если в модулях есть UBI.

## 4. Время, сеть и `apk`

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

## 5. Сборка FIT и SD-образа

- `scripts/build_fit.sh` собирает `fit.itb` (ядро, DTB и initramfs)
  и `fit.nand.itb` (ядро и DTB без initramfs) в `build/` через `mkimage`.
- `scripts/build_sd_image.sh` сверяет суммы загрузчика, проверяет размеры
  файлов против разделов до записи и собирает образ 256 Мб:
  FAT `ALPINE_BOOT` 32 Мб (`boot.bin`, `u-boot.img`, `uboot.bin`,
  `uEnv.txt`, `fit.itb`, `fit.nand.itb`) и ext4 `ALPINE_S9` с корнем.
- `scripts/verify_sd_image.sh` проверяет структуру и метки SD-образа.
- `scripts/qemu_smoke.sh` запускает `/myscripts/run_diag_boot.sh --qemu
  --no-network` под proot+qemu-user (armv7) и требует `RESULT: PASS`.

Последовательность шагов конвейера `010 build`: получение Компонента
ядра по тегу и сверка `sha256`, загрузка minirootfs, сборка
DTB из DTS, подготовка proot+qemu-user, сборка корня, FIT, SD-образа,
проверка образа и qemu smoke, упаковка `.img.gz` с `.sha256`.

Эмулятор `qemu-user` ставится по точной версии пакета из
`scripts/tooling.env` (`1:10.2.1+ds-1ubuntu3.4`); конвейеры `010` и `033`
работают на hosted-раннере с фиксированным образом `ubuntu-26.04`. Шаг
подготовки до сборки печатает версию эмулятора, операционную систему
раннера и версию пакета. При недоступной версии шаг печатает список
доступных и завершается ошибкой.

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

- `scripts/build_rootfs.sh`, `scripts/packages.env`,
  `scripts/sources.env`, `scripts/rootfs.env`, `scripts/project.env` —
  сборка корня и наборов пакетов.
- `scripts/build_fit.sh`, `scripts/build_sd_image.sh`,
  `scripts/verify_sd_image.sh`, `scripts/image.env`, `scripts/uenv.txt`,
  `scripts/nand.env` — FIT и SD-образ.
- `scripts/qemu_smoke.sh`, `scripts/qemu_kernel_smoke.sh` — проверка
  запуском.
- `scripts/run_diag.sh`, `docs/01_diagnostics.md` — диагностика платы.
- `.github/workflows/010_build.yml` — конвейер Продукта.

## 8. Граница проверки

Проверено: сборка образа `27b40f5` с SD и с NAND без карты на плате
(журнал загрузки), установка в NAND исправленным установщиком, запись
NAND, FIT без initramfs, корень UBIFS в записи, сеть DHCP. Прогоны `010`
на GitHub-раннере: #52822633994 (30.12.2026) — образ
`sdcard-alpine-3.25.0-247ca4a-mainline-custom` (ядро 7.3.11), #52958618971
(31.12.2026) — `sdcard-alpine-3.25.0-f60b9b4-mainline-custom` (ветка `v3.25`
в `/etc/apk/repositories`), #52964817411 (31.12.2026) — `sdcard-alpine-3.25.0-705fa5b-mainline-custom`
(константы сборки перенесены в `scripts/*.env`), #52981666251 (31.12.2026) —
`sdcard-alpine-3.25.0-2b24b06-mainline-custom` (`run_diag.sh` и `nand_install.sh`
рендерятся `build_rootfs.sh` из шаблонов), #53018915820 (31.12.2026) —
`sdcard-alpine-3.25.0-a40347b-mainline-custom` (`prepare_dts.mjs` читает env-файлы
в порядке `env.sh`), #53036052150 (01.01.2027) —
`sdcard-alpine-3.25.0-6075138-mainline-custom` (Компонент `kernel-custom-d3a7009`);
SD-образ и qemu smoke прошли.
Не проверено: загрузка образов `7e24759` (выпуск), `247ca4a`, `f60b9b4`,
`705fa5b`, `2b24b06`, `a40347b` и `6075138` на плате, включая `pseudofs`, `need modules root`,
`openssh-client` и генерируемые скрипты платы; причина отказа
`apk update` на NAND-загрузке — вывод будет виден в консоли при следующем
запуске диагностики; поведение при пустом разделе `fpga`.
