# Внешние копии

Каталог только для чтения: содержимое не редактируется (N-35), имена сохраняют
смысл источника (N-06). Копии сняты 2026-12-04 из проекта `zynq-pcm5102`
без изменений; контрольные суммы проверены.

| Каталог | Содержимое |
|---|---|
| `bootloader/mainline/` | mainline U-Boot 2026.10 (commit `5508406…`): SPL `boot.bin`, `u-boot.img` для SD, `uboot.bin` для NAND; из `zevs44/sdr_fm_receiver_zynq_7010` |
| `dts/zynq-s9.dts` | эталонное дерево устройства платы из OpenWrt-оверлея |
| `patches/` | образцы патчей: поддержка платы и сборка SD-образа |

Пара `mainline` скопирована из публичного репозитория
`zevs44/sdr_fm_receiver_zynq_7010`, каталог `bootloader/mainline/`, и сверена
по `sha256sums`: SPL `boot.bin` 121 908 байт, `u-boot.img` и `uboot.bin`
730 368 байт. Сборка U-Boot — `bitmain_antminer_s9_defconfig`,
commit `5508406…`, `CONFIG_ENV_IS_NOWHERE`, `WATCHDOG_AUTOSTART` выключен.
Встроенный `bootcmd` читает `uEnv.txt` с `mmc 0:1`, импортирует его и
выполняет `uenvcmd`; при отсутствии карты задаёт `bootargs` для UBIFS
и загружает FIT из раздела NAND `kernel`. Один SPL `boot.bin` обслуживает
загрузку с SD-карты и из NAND. Пара проверена на плате 05.12.2026:
загрузка с SD-карты и из NAND; установщик NAND пишет `uboot.bin`, окружение
в NAND не хранится. Совместимость с Alpine: FIT и `bootm` поддерживаются,
`load mmc 0:1` читает FAT-раздел `ALPINE_BOOT`. Решение владельца
2026-12-06: `mainline` — единственный загрузчик продукта (Q23).

Проверка целостности: `sha256sum` файлов совпадает с `sha256sums`;
значения зафиксированы в `01_docs/02_state.md` §1.
