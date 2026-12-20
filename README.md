# zynq-alpine — образ Alpine Linux для Antminer S9

Воспроизводимый образ стандартного Alpine Linux (`armv7`) для контрольной
платы Antminer S9 (Zynq-7010). Образ загружается с microSD-карты и
устанавливается во внутреннюю NAND; загрузка работает с карты и из NAND
без карты. Консоль выходит на UART, сеть поднимается по DHCP, вход — по SSH.

## Состав

- `scripts/` — скрипты сборки образа;
- `sources_ro/` — входные материалы: загрузчик, дерево устройства, патчи, minirootfs;
- `docs/` — руководства и инженерные заметки;
- `CHANGELOG.md` — заметки к выпускам;
- `LICENSE` — лицензия продукта (MIT);
- `THIRD_PARTY_NOTICES.md` — лицензии и источники сторонних компонентов.

## Документация

- `docs/01_diagnostics.md` — диагностика платы и проверка после загрузки;
- `docs/02_kernel_choice.md` — почему штатное ядро Alpine не подходит;
- `docs/03_nand_install.md` — установка Alpine в NAND с SD-карты;
- `docs/technical_notes/README.md` — индекс инженерных заметок сборки и
  пересборки:
  - `docs/technical_notes/01_kernel_build.md` — сборка ядра;
  - `docs/technical_notes/02_image_build.md` — сборка корня и SD-образа;
  - `docs/technical_notes/03_nand_layout.md` — раскладка NAND и запись
    установщиком.

## Выпуски

Готовые образы, контрольные суммы и заметки к выпускам публикуются
в разделе Releases.

## Лицензия

Продукт распространяется по лицензии MIT (`LICENSE`, Copyright (c) 2026 zevs44).
Сторонние компоненты действуют по своим лицензиям — `THIRD_PARTY_NOTICES.md`.
