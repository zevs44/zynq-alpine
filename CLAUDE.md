# Правила проекта zynq-alpine

<!-- ai-standards:begin -->
## Кросс-проектные правила

@.standards/rules/01_naming.md
@.standards/rules/02_naming_files.md
@.standards/rules/03_naming_exceptions.md
@.standards/rules/04_naming_tools.md
@.standards/rules/05_workflow.md
@.standards/rules/06_workflow_runs.md
@.standards/rules/07_workflow_diagnostics.md
@.standards/rules/08_text_style.md
@.standards/rules/09_text_documents.md
@.standards/rules/10_git.md
@.standards/rules/11_session.md
@.standards/rules/12_session_truth.md
@.standards/rules/13_session_questions.md
@.standards/rules/14_session_permissions.md
@.standards/rules/15_maintenance.md
@.standards/rules/16_versions.md
@.standards/rules/17_updates.md
@.standards/rules/18_audit.md
@.standards/rules/19_compatibility.md
@.standards/rules/20_domains.md
@.standards/rules/21_consumers.md
@.standards/rules/22_release.md
@.standards/rules/23_release_notes.md
@.standards/rules/24_build.md
@.standards/rules/25_build_diagnostics.md
@.standards/rules/26_security.md
@.standards/rules/27_backup.md
<!-- ai-standards:end -->

<!-- ai-standards:domains:begin -->
## Правила доменов

@.standards/rules/domains/linux/01_scripts.md
@.standards/rules/domains/linux/02_kernel.md
@.standards/rules/domains/alpine/01_image.md
<!-- ai-standards:domains:end -->

## Проектные дополнения

- **Назначение:** сборка воспроизводимого образа стандартного Alpine Linux
  (`armv7`, официальный minirootfs, OpenRC, `apk`) для платы Antminer S9
  (Zynq-7010) с загрузкой с SD-карты и установкой в NAND.
- **Домены:** `linux` и `alpine` объявлены в `.standards.domains`.
  Домен `linux` задаёт правила ядра и пользовательских скриптов
  `LX-001`–`LX-007`: каталог `/myscripts` и права `0777`, имя
  скрипта с префиксом `run`, явная проверка опций Kconfig, модули
  монтирования корня. Домен `alpine` задаёт `AL-001`–`AL-006`:
  minirootfs, пакеты `main`/`community`, пакет ядра из APKBUILD, модули
  монтирования корня, службы OpenRC, исключения вне официальных
  репозиториев. Домен `openwrt` снят решением 2026-12-04; записи
  P1–P2 удалены вместе с ним.
- **Исключения именования:** реестр — `01_docs/09_conventions.md` (правило EX-003).
  Новая запись сначала вносится в Канон, затем — привязка в проект.
- **Язык документов:** русский; имена файлов, сигналов, разделов и флагов
  не переводятся.
- **Термины проекта** поясняются при первом употреблении: DTB — скомпилированное
  дерево устройства, FIT — контейнер ядра, DTB и initramfs с контрольными суммами,
  UBIFS — файловая система для NAND, FSBL — первая стадия загрузчика Zynq,
  битстрим — файл конфигурации FPGA, minirootfs — минимальный корень дистрибутива.
- **Память проекта** — только файлы этой папки (`README.md`, `01_docs/*`); глобальная
  память агента для проекта не используется.
- **Проверка текстов:** `node .standards/scripts/check_text_style.js .`
- **Обновление правил:** `node .standards/bootstrap.js --update`; при закреплении
  на теге — `git -C .standards fetch --tags`, затем `checkout <версия>` (UP-007).
