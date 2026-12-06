# Новый проект: стандартный Alpine Linux на Antminer S9

> Дата последнего обновления: 2026-12-03.

> Передаваемый документ для следующей сессии: по нему агент создаёт **отдельный
> новый проект** — установку стандартного Alpine Linux на плату Antminer S9
> (Zynq-7010) с загрузкой с SD-карты и из NAND. Проект `zynq-pcm5102` служит
> только источником фактов о железе и загрузчике; его пакеты, радиотракт,
> myMPD и LuCI в новый проект не переносятся. **Это не задача текущего проекта:**
> работы по Alpine ведутся в отдельном проекте и отдельной сессии.

**Содержание**

- [1. Задача](#1-задача)
- [2. Границы](#2-границы)
- [3. Факты о плате](#3-факты-о-плате)
- [4. Что взять из проекта zynq-pcm5102](#4-что-взять-из-проекта-zynq-pcm5102)
- [5. Технические решения](#5-технические-решения)
- [6. Порядок работ](#6-порядок-работ)
- [7. Критерии готовности](#7-критерии-готовности)
- [8. Риски](#8-риски)
- [9. Первые проверки](#9-первые-проверки)
- [10. Постановка для агента](#10-постановка-для-агента)
- [11. Источники](#11-источники)

## 1. Задача

Собрать воспроизводимый образ **стандартного Alpine Linux** для контрольной
платы Antminer S9 и обеспечить два способа загрузки:

1. с SD-карты — основной и отладочный;
2. из внутренней NAND — рабочий, без карты.

«Стандартный» означает: официальный `armv7` minirootfs Alpine, пакеты из
официальных репозиториев `main` и `community`, OpenRC, штатные `apk`, `busybox`,
`dropbear`. Специальных пакетов проекта `zynq-pcm5102` нет.

## 2. Границы

**Входит:** загрузка, ядро, дерево устройства платы, корневая файловая система,
сеть, SSH, установка в NAND, восстановление с SD, скрипты сборки и документация.

**Не входит:**

- радиотракт, FM-радио, FM-передатчик, `fmtx`, `fm_radio`, `kmod-zynq-fm-radio`;
- myMPD, MPD, аудиопакеты и ALSA-настройки;
- LuCI, OpenWrt-пакеты, `nand_install` в текущем виде, диагностика платы;
- собственный битстрим FPGA и любые PL-приложения;
- обновление или пересборка загрузчика Bitmain, кроме случая, когда без этого
  не грузится образ.

## 3. Факты о плате

| Параметр | Значение | Источник |
|---|---|---|
| SoC | Xilinx Zynq-7010, XC7Z010-1CLG400C, 2× Cortex-A9 | даташит, `03_datasheets` |
| ОЗУ | 512 или 1024 Мб DDR3 | варианты платы; U-Boot определяет размер, журнал `20261206_7931bbc` |
| NAND | 256 Мб, Micron MT29F2G08ABAEAWP, on-die ECC | журналы, DTS |
| SD | слот microSD, определение карты MIO46 (`cd-gpios`) | DTS |
| Ethernet | Gigabit, PHY B50612E, адрес 1, `rgmii-id` | DTS, U-Boot |
| UART | `ttyPS0`, 115200 8N1 | журналы |
| NAND-разделы | `boot` 512 Кб, `uboot` 2,5 Мб, `fpga` 4 Мб, `uboot_env` 512 Кб, `kernel` 10 Мб, `rootfs` 238,5 Мб (`0xEE80000`) | `/proc/mtd`, DTS |
| Перемычки | SD: `0 1 0 1`; NAND: `0 1 0 0` | `05_vivado_rebuild_guide.html` §7 |

Загрузчики:

- SD: `boot.bin` (FSBL) + `u-boot.img` (U-Boot 2025.01-OpenWrt), `uEnv.txt`
  на FAT, ядро — FIT `fit.itb`.
- NAND: `uboot.bin` (Bitmain U-Boot 2016.03) с окружением в `uboot_env`,
  `bootcmd` читает битстрим и ядро из NAND.

Окружение NAND-загрузчика (образец — `06_repo/bootloader/env_vars.txt`):

```
bootargs=console=ttyPS0,115200 ubi.mtd=5 root=ubi0:rootfs rootfstype=ubifs rootwait clk_ignore_unused
mtdparts=mtdparts=pl35x-nand:512k(boot),2560k(uboot),4m(fpga),512k(uboot_env),10m(kernel),-(rootfs)
nandboot=nand read 0x2000000 fpga; unzip 0x2000000 0x2100000; fpga loadb 0 0x2100000 ${filesize}; nand read 0x2000000 kernel; bootm 0x2000000
bootcmd=run nandboot
```

## 4. Что взять из проекта zynq-pcm5102

Ссылка на проект zynq-pcm5102  https://github.com/zevs44/sdr_fm_receiver_zynq_7010 

Скопировать в новый проект, не изменяя смысла:

1. **Дерево устройства:** `07_upstream_openwrt/overlay/target/linux/zynq/files/arch/arm/boot/dts/xilinx/zynq-s9.dts`.
   Для «чистого» проекта удалить узлы PL: `axi_i2s_adi`, `fm-radio`, `sound`,
   `audio_clock`, `playback_codec`, `capture_codec`. Оставить NAND, SD, Ethernet,
   UART, GPIO, кнопки, светодиоды, watchdog.
2. **Патчи OpenWrt к DTS:** `06_repo/target_patches/0001_*` и `0002_*` — как
   образец разметки и правок; переносить только нужное.
3. **Установщик NAND:** `06_repo/packages/nand-install/files/nand_install` — как
   образец порядка проверок, записи UBI и восстановления; код переписать под
   Alpine.
4. **Скрипт сборки SD-образа:** `06_repo/target_patches/0200_*` — как образец
   раскладки FAT + корень; в новом проекте сборка своя.
5. **Диагностические команды** из `01_docs/38_release_1_0_1_board_run.md` §4 —
   только как справка, в образ не включать.

## 5. Технические решения

### 5.1. Ядро

Предпочтение — штатное ядро Alpine `linux-lts` для `armv7`. Проверить, входит
ли DTS `zynq-antminer-s9` в его сборку. Если нет:

- взять APKBUILD `linux-lts` из `aports`, добавить только DTS платы
  (и при необходимости правку `armv7/config-lts`), собрать пакет ядра;
- конфигурация остаётся штатной Alpine, кроме символов платы:
  `ARCH_ZYNQ`, `MACB`, `MMC_SDHCI_ARASAN`, `MTD_NAND_PL35X`, `MTD_UBI`,
  `UBIFS_FS`, `GPIO_ZYNQ`, `IIO_XADC`, `WATCHDOG_CADENCE`;
- для NAND — `UBIFS_FS` и `MTD_UBI` в ядре или в initramfs.

### 5.2. Дерево устройства

Собрать DTB из DTS платы под выбранное ядро. В `chosen` задать
`bootargs = "console=ttyPS0,115200 root=/dev/mmcblk0p2 rw rootwait"`.
Для NAND — `root=ubi0:rootfs rootfstype=ubifs ubi.mtd=5`.

### 5.3. Загрузка с SD

- FAT-раздел 16 Мб: `boot.bin`, `u-boot.img`, `uEnv.txt`, `fit.itb`.
- `fit.itb` — FIT с ядром Alpine, DTB и initramfs (если нужен).
- Корень — ext4 на втором разделе, метка `alpine_root`.
- `uEnv.txt`: загрузка FIT и `bootargs` с `root=/dev/mmcblk0p2`.
- U-Boot и FSBL оставить штатные; менять только при доказанной необходимости.

### 5.4. Установка в NAND

Два допустимых варианта; выбрать один и обосновать:

1. **UBIFS-том `rootfs`** (проще): форматировать `mtd5`, создать том, записать
   корень Alpine, `bootargs` — `root=ubi0:rootfs rootfstype=ubifs`.
2. **ext4 на UBI-блоке** (`ubiblock`): том с образом ext4, `root=/dev/ubiblock0_0`,
   `rootfstype=ext4`.

Требования: установщик пишет загрузчик, битстрим (если нужен для штатной
загрузки), ядро и корень; проверяет запись чтением; оставляет путь
восстановления с SD; не запускается из NAND.

### 5.5. Корневая файловая система

Официальный Alpine `armv7` minirootfs; OpenRC; `dropbear`; сеть через
`ifupdown-ng`/DHCP; `getty` на `ttyPS0`; `apk` с официальными репозиториями.
Никаких пакетов из `zynq-pcm5102`.

### 5.6. Сборка

Скрипты в проекте: подготовка rootfs, сборка ядра/DTB, сборка FIT, сборка
SD-образа, установщик NAND. Сборка должна быть воспроизводимой и не требовать
ручных шагов, кроме записи образа и перемычек.

## 6. Порядок работ

1. Проверить наличие DTS платы в ядре Alpine и собрать DTB.
2. Собрать FIT и загрузиться с SD до консоли Alpine.
3. Настроить сеть и SSH; проверить `apk update`.
4. Проверить NAND только на чтение.
5. Реализовать установку в NAND; проверить загрузку без карты.
6. Проверить восстановление: снова загрузиться с SD, переустановить.
7. Оформить документацию и скрипты; при желании — конвейер сборки.

## 7. Критерии готовности

- Плата грузится с SD в Alpine, вход по UART и SSH.
- `apk update` и `apk add` работают из официальных репозиториев.
- Перезагрузка сохраняет изменения корня.
- Установка в NAND завершается успешно; плата грузится без карты в тот же Alpine.
- Восстановление с SD возвращает систему после неудачной установки.
- В образе нет пакетов `fmtx`, `fm_radio`, `kmod-zynq-fm-radio`, `mpd`, `mympd`,
  `luci*`.

## 8. Риски

- **DTS нет в штатном ядре Alpine** — потребуется пакет ядра с одним DTS;
  следить за обновлениями `linux-lts`.
- **NAND и UBIFS**: штатный initramfs Alpine может не содержать модулей UBI;
  тогда собрать свой initramfs или включить UBI/UBIFS в ядро.
- **U-Boot 2016** ограничивает формат ядра и адреса загрузки; проверить FIT.
- **Ethernet PHY**: адрес 1 и `rgmii-id` должны совпасть с DTS; иначе нет сети.
- **Обновление ядра** ломает загрузку, если DTS не входит в новый пакет.
- **Лицензия** исходного проекта автора не меняется: его код без лицензии,
  в новый проект он не переносится.

## 9. Первые проверки

```bash
# на рабочей машине: есть ли DTS платы в исходниках Alpine
grep -r "antminer-s9" /usr/src/linux-*/arch/arm/boot/dts 2>/dev/null

# настройки ядра, которые обязаны быть
zgrep -E "CONFIG_(ARCH_ZYNQ|MACB|MMC_SDHCI_ARASAN|MTD_NAND_PL35X|MTD_UBI|UBIFS_FS)=" /proc/config.gz

# на плате после загрузки Alpine
cat /proc/cmdline
ip -4 addr show eth0
apk update
cat /proc/mtd
```

## 10. Постановка для агента

> Создай новый проект «Alpine на Antminer S9». Цель — воспроизводимый образ
> стандартного Alpine Linux (`armv7`, официальный minirootfs, OpenRC, `apk`)
> для платы Antminer S9 (Zynq-7010), с загрузкой с SD-карты и установкой
> в NAND. Радиотракт, FM, myMPD, LuCI и пакеты проекта `zynq-pcm5102`
> не переносить.
>
> Начни с проверки: входит ли DTS `zynq-antminer-s9` в штатное ядро Alpine
> `linux-lts`; если нет — собери пакет ядра с одним DTS, не меняя остальную
> конфигурацию. Затем собери FIT (ядро + DTB + initramfs), SD-образ
> (FAT + ext4) и установщик NAND. Проверяй каждый этап на реальной плате:
> консоль UART, сеть, `apk`, перезагрузка, загрузка без карты, восстановление
> с карты. Веди проект по Стандартам `ai-standards`: `README.md`,
> `01_docs/01_memory.md`, `01_docs/02_state.md`, проверки `check_all.js`.
> Критерии готовности — раздел 7 этого документа.

## 11. Источники

- Alpine Linux: <https://alpinelinux.org/downloads/> (раздел ARM32).
- OpenWrt, поддержка платы Antminer S9: <https://github.com/openwrt/openwrt/commit/e050bb7>.
- U-Boot, DTS платы: <https://github.com/u-boot/u-boot/blob/master/arch/arm/dts/bitmain-antminer-s9.dts>.
- Факты о плате и загрузке — `01_docs/01_project_memory.md`, `01_docs/38_release_1_0_1_board_run.md`,
  `05_vivado_rebuild_guide.html` §7.
