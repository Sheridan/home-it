# Tasks

## 1. Spec `system/portage` (apply)

- [x] 1.1 Переписать Purpose в `openspec/specs/system/portage/spec.md` прямой правкой
  (CLI не применяет Purpose из дельты для существующей capability — design D2): заменить
  текст под заголовком `## Purpose` на:
  «Определяет разделение ответственности в Gentoo-домене пакетов после LLM-миграции:
  portage-конфиг (`/etc/portage/make.conf`, глобальный `USE`, репозитории/repos.conf,
  `package.*`) ведёт mcp-gentoo (LLM) по разрешению оператора; репозиторий хранит манифест
  пакетов (см. `system/package-manifest`); Ansible — read-only проверка состояния пакетов.
  Настоящая спека определяет контракт проверочного модуля `portage_state`: что именно он
  сверяет (наличие, фактически собранный USE, keyword/версия), его read-only-природу и
  поведение под `--check`.»
  Verify: `openspec show system/portage --type spec --json --no-scenarios` печатает новый
  Purpose; требования ещё 11 (дельта ещё не синкнута — это ожидаемо до архивации).
- [x] 1.2 Прогнать валидацию change'а: `openspec validate rewrite-portage-spec` — без
  ошибок; при проблемах с заголовками REMOVED сверить их посимвольно с основным spec'а
  (9 заголовков, whitespace-insensitive). Verify: команда завершается успешно.
- [x] 1.3 В TODO.md отметить шаг #3 как `[x]` и восстановить чекбокс шага #1 (выполнен —
  change `add-portage-state-module` заархивирован, отметка потерялась). Verify:
  `grep -n "\[x\] \*\*[13]\." TODO.md` показывает обе строки.

## Workflow follow-up

- Архивация: `openspec-archive-change` для `rewrite-portage-spec` — синк дельты снимает
  9 требований из основного spec'а; уже обновлённый Purpose синк сохраняет.
- После архивации: `openspec show system/portage --type spec` — ровно 2 требования
  (контракт `portage_state`), новый Purpose; `openspec list --specs` — `system/portage`
  присутствует (не retired).
- Известный остаток (решение оператора — отдельно, вне этого change'а): устаревшее
  требование spec `workstation/hyprland` «роль SHALL устанавливать пакет
  hyprland-plugin/hy3 механизмом установки пакетов роли portage» (роль теперь только
  проверяет) — править отдельным небольшим change'ом или на финальной чистке.
- Опционально (с согласия оператора): дописать в TODO.md future-шаг «MCP-миграция
  portage-конфига / снос рендера из роли `portage`» (design, Open Questions) — шага нет
  в явном виде среди #1–#5.