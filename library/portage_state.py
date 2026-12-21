#!/usr/bin/python
# -*- coding: utf-8 -*-

from __future__ import absolute_import, division, print_function

__metaclass__ = type

DOCUMENTATION = r'''
---
module: portage_state
short_description: Read-only проверка состояния пакета Gentoo (установлен, USE, keyword)
description:
- Проверяет по базе установленных пакетов (vdb), соответствует ли атом желаемому
  состоянию — установлен ли (C(present)/C(absent)), с какими USE-флагами собран
  и какой keyword.
- USE сверяется с тем, с каким пакет фактически собран (vdb C(USE)), а не с
  настроенным C(package.use) — устаревшая сборка, требующая пересборки,
  определяется как drift.
- Ожидаемый keyword вычисляется из C(unstable)/C(x86_as_amd64) и архитектуры
  хоста, затем сравнивается с C(KEYWORDS) установленного пакета.
- Keyword-сверка отключается C(check_keyword=false) — для live-ebuild'ов с
  C(KEYWORDS=""), у которых keyword-семантика неприменима.
- Модуль read-only — ничего не устанавливает и не изменяет; объявляет
  C(supports_check_mode) и даёт одинаковый вердикт в C(--check) и в apply.
- Возвращает структурированный drift-отчёт (C(matches), C(drift[]) и др.);
  решение «ронять ли прогон» принимает вызывающая сторона
  (задача C(assert)/C(failed_when)).
version_added: "1.1.0"
options:
  name:
    description: Атом вида C(category/package).
    type: str
    required: true
  state:
    description: Желаемое состояние пакета.
    type: str
    choices: [present, absent]
    default: present
  use_enabled:
    description: Требуемые включённые USE-флаги (сверяются с собраннным USE).
    type: list
    elements: str
    default: []
  use_disabled:
    description: Требуемые выключенные USE-флаги (сверяются с собраннным USE).
    type: list
    elements: str
    default: []
  unstable:
    description: Ожидать нестабильный keyword C(~arch) для атома.
    type: bool
    default: false
  x86_as_amd64:
    description: На x86-хосте ожидать keyword C(amd64) (или C(~amd64) вместе с C(unstable)).
    type: bool
    default: false
  check_keyword:
    description: Выполнять ли keyword-сверку (ожидаемый keyword из C(unstable)/
      C(x86_as_amd64) и архитектуры хоста против C(KEYWORDS) установленного
      пакета). Для live-ebuild'ов с C(KEYWORDS="") ставится C(false) —
      keyword-семантика неприменима, сверка дала бы ложный drift. При C(false)
      C(keyword_expected) остаётся C(null), drift по keyword не формируется.
    type: bool
    default: true
author:
- Sheridan (home-it)
'''

EXAMPLES = r'''
- name: Проверить, что пакет установлен с нужными USE и keyword
  portage_state:
    name: net-misc/aria2
    use_enabled: [xmlrpc]
  register: aria2_state

- name: Уронить прогон при расхождении с манифестом
  ansible.builtin.assert:
    that: aria2_state.matches
    fail_msg: "drift: {{ aria2_state.msg }}"

- name: Проверить нестабильную версию
  portage_state:
    name: app-editors/neovim
    unstable: true

- name: Проверить, что пакет отсутствует
  portage_state:
    name: app-portage/layman
    state: absent

- name: Проверить live-ebuild без keyword-сверки (KEYWORDS="")
  portage_state:
    name: "=app-admin/mcp-gentoo-9999"
    check_keyword: false
    use_enabled: [usb, smartctl, btrfs]
'''

RETURN = r'''
matches:
  description: Итоговый вердикт — пакет соответствует желаемому состоянию.
  type: bool
  returned: success
installed:
  description: Атом найден в базе установленных пакетов (vdb).
  type: bool
  returned: success
version:
  description: Версия установленного пакета (из vdb); null если пакет не установлен.
  type: str
  returned: success
built_use:
  description: USE-строка, с которой пакет фактически собран (vdb USE);
    пустая строка если пакет не установлен.
  type: str
  returned: success
use_drift:
  description: USE-расхождения относительно собранного USE.
  type: dict
  returned: success
  contains:
    missing_enabled:
      description: Требуемые USE-флаги, отсутствующие в собраннном USE.
      type: list
      elements: str
    present_disabled:
      description: Запрещённые USE-флаги, присутствующие в собраннном USE.
      type: list
      elements: str
keyword_expected:
  description: Ожидаемый keyword (unstable/x86_as_amd64 + архитектура хоста);
    null если проверка keyword не выполнялась (state=absent, пакет не установлен
    или check_keyword=false).
  type: str
  returned: success
installed_keywords:
  description: Keyword установленного пакета (vdb KEYWORDS).
  type: list
  elements: str
  returned: success
drift:
  description: Человекочитаемые описания расхождений (пусто если matches=true).
  type: list
  elements: str
  returned: success
msg:
  description: Пояснение результата.
  type: str
  returned: always
'''

import platform
import re
import traceback

from ansible.module_utils.basic import AnsibleModule


# ---------------------------------------------------------------------------
# Чистые функции (тестируются без ansible и реального portage)
# ---------------------------------------------------------------------------

def match_regexp(name):
    return '^%s\\s.*$' % re.escape(name)


def keyword_line(name, unstable, x86_as_amd64, arch):
    if unstable:
        key = '~' + ('amd64' if (x86_as_amd64 and arch == 'x86') else arch)
    elif x86_as_amd64 and arch == 'x86':
        key = 'amd64'
    else:
        return None
    return '%s %s' % (name, key)


def host_arch(machine=None):
    machine = machine or platform.machine()
    return 'amd64' if machine == 'x86_64' else 'x86'


def expected_keyword(unstable, x86_as_amd64, arch):
    """Ожидаемый keyword из unstable/x86_as_amd64 и архитектуры хоста.

    Переиспользует keyword_line; в стабильном случае (keyword_line вернул
    None) ожидается стабильный keyword архитектуры хоста.
    """
    line = keyword_line('atom', unstable, x86_as_amd64, arch)
    if line is None:
        return arch
    return line.split(' ', 1)[1]


def parse_use_flags(built_use):
    """USE-строка из vdb (aux) -> множество включённых флагов.

    Формат: пробел-разделённые токены, префикс '-' — выключенный флаг:
    'ssl -gtk X' -> {'ssl', 'X'}.
    """
    enabled = set()
    for token in (built_use or '').split():
        if token.startswith('-'):
            enabled.discard(token[1:])
        else:
            enabled.add(token)
    return enabled


def use_drift(built_use, enabled, disabled):
    """Сравнение собранного USE (строка из vdb) с требуемым.

    missing_enabled — требуемые включённые флаги, отсутствующие в собранном USE;
    present_disabled — запрещённые флаги, присутствующие в собранном USE
    (флаг, которого нет в собранном USE, считается выключенным — не drift).
    """
    built_enabled = parse_use_flags(built_use)
    return {
        'missing_enabled': [f for f in (enabled or []) if f not in built_enabled],
        'present_disabled': [f for f in (disabled or []) if f in built_enabled],
    }


def keyword_tokens(installed_keywords):
    """KEYWORDS из vdb (строка или список) -> список токенов."""
    keywords = installed_keywords or []
    if isinstance(keywords, str):
        return keywords.split()
    return list(keywords)


def keyword_ok(installed_keywords, expected):
    return expected in keyword_tokens(installed_keywords)


def cpv_version(cpv):
    """Версия из CPV: 'cat/pkg-1.2.3-r1' -> '1.2.3-r1'; иначе cpv или None.

    Паттерн повторяет portage.versions.catpkgsplit: версия — часть после
    дефиса, за которым идёт цифра (первый такой дефис; pn может содержать
    дефисы, например python-dateutil-2.8.8).
    """
    if not cpv:
        return None
    match = re.match(r'^.*/.+?-([0-9].*)$', cpv)
    return match.group(1) if match else cpv


def build_report(name, state, installed, version=None, built_use='',
                 use_drift_result=None, keyword_expected=None,
                 installed_keywords=None):
    """Агрегация результатов сравнения в структурированный drift-отчёт.

    Для state=absent учитывается только установленность атома; для
    state=present — установленность, USE-дельта и keyword.
    """
    use_drift_result = use_drift_result or {'missing_enabled': [],
                                            'present_disabled': []}
    drift = []
    if state == 'absent':
        if installed:
            drift.append('пакет %s установлен (%s), а должен отсутствовать'
                         % (name, version or 'версия неизвестна'))
    else:
        if not installed:
            drift.append('пакет %s не установлен' % name)
        else:
            for flag in use_drift_result.get('missing_enabled') or []:
                drift.append('не хватает требуемого USE-флага: %s' % flag)
            for flag in use_drift_result.get('present_disabled') or []:
                drift.append('присутствует запрещённый USE-флаг: %s' % flag)
            if keyword_expected is not None and not keyword_ok(
                    installed_keywords, keyword_expected):
                drift.append('keyword [%s] не совпадает с ожидаемым [%s]'
                             % (' '.join(keyword_tokens(installed_keywords))
                                or 'нет', keyword_expected))
    matches = not drift
    if matches:
        if state == 'absent':
            msg = 'пакет %s не установлен (как и требуется)' % name
        else:
            msg = 'пакет %s соответствует желаемому состоянию' % name
    else:
        msg = 'drift %s: %s' % (name, '; '.join(drift))
    return {
        'matches': matches,
        'installed': installed,
        'version': version,
        'built_use': built_use or '',
        'use_drift': use_drift_result,
        'keyword_expected': keyword_expected,
        'installed_keywords': keyword_tokens(installed_keywords),
        'drift': drift,
        'msg': msg,
    }


# ---------------------------------------------------------------------------
# Доступ к portage (только на цели)
# ---------------------------------------------------------------------------

def query_installed_state(module, name):
    """Запрос атома к vdb: (installed, cpv, built_use, installed_keywords).

    ground-truth «что реально стоит и как собран» — vdb: vartree.match(name)
    (наличие) и aux_get(cpv, ['USE', 'KEYWORDS']) (фактическое состояние).
    """
    try:
        from portage.dbapi import vartree
    except ImportError:
        module.fail_json(
            msg='Не импортируется python-модуль portage: %s' % traceback.format_exc(),
        )
    try:
        vdb = vartree.vardbapi()
    except Exception:
        module.fail_json(msg='Не удалось открыть vdb: %s' % traceback.format_exc())
    try:
        found = vdb.match(name)
    except Exception:
        module.fail_json(
            msg='Ошибка поиска атома %s в vdb: %s' % (name, traceback.format_exc()),
        )
    if not found:
        return False, None, '', ''
    cpv = next(iter(found)) if isinstance(found, dict) else found[0]
    try:
        aux = vdb.aux_get(cpv, ['USE', 'KEYWORDS'])
    except Exception:
        module.fail_json(
            msg='Не удалось прочитать aux %s из vdb: %s' % (cpv, traceback.format_exc()),
        )
    built_use = aux[0] if len(aux) > 0 else ''
    installed_keywords = aux[1] if len(aux) > 1 else ''
    return True, cpv, built_use, installed_keywords


# ---------------------------------------------------------------------------
# Основной поток
# ---------------------------------------------------------------------------

def run_module():
    module = AnsibleModule(
        argument_spec=dict(
            name=dict(type='str', required=True),
            state=dict(type='str', default='present', choices=['present', 'absent']),
            use_enabled=dict(type='list', elements='str', default=[]),
            use_disabled=dict(type='list', elements='str', default=[]),
            unstable=dict(type='bool', default=False),
            x86_as_amd64=dict(type='bool', default=False),
            check_keyword=dict(type='bool', default=True),
        ),
        supports_check_mode=True,
    )

    name = module.params['name']
    if '/' not in name:
        module.fail_json(msg='name должен быть вида category/package: %s' % name)
    state = module.params['state']

    installed, cpv, built_use, installed_keywords = query_installed_state(module, name)

    version = cpv_version(cpv) if installed else None
    use_drift_result = None
    keyword_expected = None
    if installed and state == 'present':
        use_drift_result = use_drift(built_use, module.params['use_enabled'],
                                     module.params['use_disabled'])
        if module.params['check_keyword']:
            keyword_expected = expected_keyword(module.params['unstable'],
                                                module.params['x86_as_amd64'],
                                                host_arch())

    report = build_report(name, state, installed, version=version,
                          built_use=built_use, use_drift_result=use_drift_result,
                          keyword_expected=keyword_expected,
                          installed_keywords=installed_keywords)
    module.exit_json(changed=False, **report)


def main():
    run_module()


if __name__ == '__main__':
    main()