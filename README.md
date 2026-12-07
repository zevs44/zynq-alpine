# zynq-alpine — установка Alpine Linux на Antminer S9

Проект собирает воспроизводимый образ стандартного Alpine Linux для контрольной
платы Antminer S9 (Zynq-7010, XC7Z010-1CLG400C) и два способа загрузки:
с SD-карты и из внутренней NAND. Радиотракт, FM, myMPD, LuCI и пакеты проекта
`zynq-pcm5102` в образ не входят.

## Структура проекта

```
zynq-alpine/
├─ README.md                    карта проекта и порядок чтения
├─ CLAUDE.md                    правила проекта, импорт Стандартов
├─ .github/workflows/           конвейеры `010_build.yml`, `080_component_kernel.yml`,
│                              `110_recheck_component_kernel.yml`, `033_recheck_image.yml`,
│                              `270_cleanup_runs.yml`, `271_retention_check.yml`,
│                              `241_token_rotation.yml`
├─ .gitignore                   временные файлы и результаты сборки
├─ .standards/                  клон zevs44/ai-standards (не редактируется)
├─ .standards.version           версия Канона
├─ .standards.domains           объявленные домены
├─ .standards.state             бюджеты файлов состояния
├─ .textcheckignore             исключения проверки текстов
├─ .namingignore                исключения проверки имён
├─ 01_docs/                     документация и файлы состояния
│  ├─ 01_memory.md              память: решения, факты, ограничения
│  ├─ 02_state.md               состояние: где остановились и что дальше
│  ├─ 03_task.md                исходная постановка (передаваемый документ)
│  ├─ 04_dialogue.md            хронология сессий и выполненных работ
│  ├─ 05_diagnostics.md         инструкция по диагностике платы и запуску проверки
│  ├─ 06_sd_boot_log.md         разбор журналов загрузки SD
│  ├─ 07_kernel_choice.md       почему штатное ядро не подходит
│  ├─ 08_ideal_prompt.md        идеальный промпт: эталон постановки
│  ├─ 09_conventions.md         конвенции проекта и реестр исключений
│  ├─ 10_glossary.md            глоссарий: DTS, DTB, FIT и другие термины
│  ├─ 11_standards_plan.md      план приведения проекта к Стандартам v4.4.3
│  ├─ 31_open_questions.md      реестр открытых вопросов и обращений в Канон
│  ├─ 32_standard_proposals.md  тексты предложений в Канон
│  └─ 33_questionnaire.md       опросник по текущим решениям
├─ 02_tools/                    скрипты сборки и проверки, NN_ по порядку
├─ 03_datasheet_ro/             даташит платы, только чтение (NV-007)
├─ 04_upstream_ro/              копии внешних репозиториев, только чтение
├─ 05_images/                   собранные образы и их распаковка
└─ logs/                        журналы сборки, загрузки и диагностики
```

Каталоги созданы 2026-12-04; содержимое `04_upstream_ro/` — копии из проекта
`zynq-pcm5102` с проверенными контрольными суммами. `logs/` создан,
индекс — `logs/README.md`.

Рабочие документы `01_memory.md`, `02_state.md`, `04_dialogue.md`
и `31`–`33` ведутся локально и в репозиторий не входят (`.gitignore`);
режим объявлен в `.standards.state` (`docs.working: local`). В клоне их
нет. Стабильные документы `03`, `05`–`09` входят в репозиторий.

Прежние имена конвейеров (RT-001): переименование обнуляет историю прогонов,
разовая чистка выполняется очисткой с `workflow: all`.

| Прежнее имя | Новое имя | Причина |
|---|---|---|
| `68_kernel_build.yml` | `68_component_kernel.yml` | Компонент с ролью `component_kernel` (WF-018) |
| `60_recheck_kernel.yml` | `90_recheck_component.yml` | диапазон `60–69` занят Компонентами (RT-017) |
| `61_recheck_image.yml` | `91_recheck_image.yml` | диапазон `60–69` занят Компонентами (RT-017) |
| `14_recheck.yml` | — | дубль `91`; путь артефакта устарел |
| `01_build.yml` | `010_build.yml` | трёхзначная нумерация (WF-002) |
| `68_component_kernel.yml` | `080_component_kernel.yml` | сборка Компонента — `080–099` (WF-018) |
| `90_recheck_component.yml` | `110_recheck_component_kernel.yml` | проверка Компонента — `110–129` (RT-024) |
| `91_recheck_image.yml` | `033_recheck_image.yml` | проверка Продукта — `030–049` (WF-002) |
| `83_cleanup_runs.yml` | `270_cleanup_runs.yml` | фоновые задачи — `270–289` (WF-002) |
| `84_retention_check.yml` | `271_retention_check.yml` | фоновые задачи — `270–289` (WF-002) |
| `41_token_rotation.yml` | `241_token_rotation.yml` | обслуживание — `240–259` (WF-002) |

Роли конвейеров (RT-017, WF-018, RT-024):

| Номер | Файл | Роль | Тип |
|---|---|---|---|
| `010` | `010_build.yml` | `build` | Продукт |
| `033` | `033_recheck_image.yml` | `recheck_image` | проверка Продукта |
| `080` | `080_component_kernel.yml` | `component_kernel` | сборка Компонента |
| `110` | `110_recheck_component_kernel.yml` | `recheck_component_kernel` | проверка Компонента |
| `241` | `241_token_rotation.yml` | `token_rotation` | обслуживание |
| `270` | `270_cleanup_runs.yml` | `cleanup_runs` | фоновая задача |
| `271` | `271_retention_check.yml` | `retention_check` | фоновая задача |

## Порядок чтения

1. `README.md` — карта проекта.
2. `01_docs/01_memory.md` — что решено и почему.
3. `01_docs/02_state.md` — где остановились и что дальше.
4. `01_docs/03_task.md` — исходная постановка, границы и критерии готовности.
5. `01_docs/05_diagnostics.md` — диагностика платы и запуск проверки.
6. `01_docs/06_sd_boot_log.md` — разбор журналов загрузки SD.
7. `01_docs/07_kernel_choice.md` — почему штатное ядро не подходит.
8. `01_docs/08_ideal_prompt.md` — эталон постановки для будущих сессий.
9. `01_docs/09_conventions.md` — конвенции проекта, исключения, домены.
10. `01_docs/10_glossary.md` — термины платы и загрузки.
11. `01_docs/11_standards_plan.md` — план приведения к Стандартам и остаток работ.
12. `01_docs/31_open_questions.md` — открытые вопросы и обращения в Канон.
13. `01_docs/04_dialogue.md` — хронология сессий.

## Состояние работ

- [x] Стандарты подключены: версия `v4.6.0`, домены `linux` и `alpine`.
- [x] Каркас проекта: README, память, состояние, конвенции, идеальный промпт.
- [x] Журналы: `logs/README.md`; заявление потребителя принято в Каноне
  (v3.32.1, Issue #103).
- [x] Репозиторий: `https://github.com/zevs44/zynq-alpine` (приватный).
- [x] Конвейер `010 build` собирает DTB, корень, FIT и SD-образ:
  прогоны #35–#39, коммит `bf41027`.
- [x] Штатное ядро `linux-lts` 7.3.7-r1 и DTB платы.
- [x] FIT и SD-образ: `sdcard-alpine-3.25.0-22fcecd-none`; образ 256 Мб,
  метка корня `ALPINE_S9`.
- [x] Диагностика в образе: `/myscripts/run_diag_boot.sh`,
  инструкция — `01_docs/05_diagnostics.md`; скрипт проверяется
  в qemu перед выпуском.
- [x] Корень очищен от `/tmp` и кеша `apk`, модули ограничены:
  23,4 Мб, 299 модулей; две копии окружения U-Boot в `/etc/fw_env.config`.
- [x] Разобран журнал загрузки SD: `01_docs/06_sd_boot_log.md`;
  `uboot_env.bin` добавлен на FAT.
- [ ] Записать образ на карту и загрузиться до консоли Alpine.
- [ ] Запустить `sh /myscripts/run_diag_boot.sh` и передать журнал.
- [ ] Проверить DHCP и SSH на порту 22, `apk update`, сменить пароль `root`.
- [x] Собран пакет ядра с NAND/UBI/UBIFS: `kernel-custom-d181581`,
  `zImage` 5,87 Мб (прогон #47638836975).
- [x] Публикация Компонента `080 component kernel` и сборка `010 build`
  по версии из `component-ref.txt` (RT-019, RT-020): Release
  `kernel-custom-9492053` (прогон #47852797996), образ
  `sdcard-alpine-3.25.0-a56718d-mainline-custom-none` (прогон #47893702047).
- [ ] Прочитать NAND и снять `nanddump`-копии разделов.
- [ ] Выбрать UBIFS-том (рекомендуется) или `ubiblock`; реализовать установку.
- [ ] Проверить загрузку без карты и восстановление с SD.

Критерии готовности — `01_docs/03_task.md` §7.

## Проверки

```bash
node .standards/bootstrap.js --check
node .standards/scripts/check_all.js .
```

## Обновление правил

```bash
node .standards/bootstrap.js --check-updates
node .standards/bootstrap.js --update
```
