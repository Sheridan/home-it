#!/usr/bin/python
# -*- coding: utf-8 -*-

from __future__ import absolute_import, division, print_function

__metaclass__ = type

DOCUMENTATION = r'''
---
module: portage_package
short_description: Установка одного пакета Gentoo вместе с USE-дельтой и keywords
description:
- Записывает дельту USE-флагов атома к эффективному глобальному USE
  (C(portageq envvar USE)) в C(/etc/portage/package.use/<category>).
- Записывает keyword-строку атома в C(/etc/portage/package.accept_keywords/<category>).
- Выполняет C(emerge --newuse --update) (в check_mode C(--pretend));
  при C(state=absent) выполняет C(emerge --unmerge).
- При сбое C(emerge) полный вывод сохраняется в
  C(/var/log/portage/ansible/<category>_<package>.log); при успехе лог атома удаляется.
version_added: "1.0.0"
options:
  name:
    description: Атом вида C(category/package).
    type: str
    required: true
  state:
    description: Состояние пакета.
    type: str
    choices: [present, absent]
    default: present
  unstable:
    description: Разрешить keyword C(~arch) для пакета.
    type: bool
    default: false
  use_enabled:
    description: USE-флаги, включённые для атома (избыточные с глобальным не записываются).
    type: list
    elements: str
    default: []
  use_disabled:
    description: USE-флаги, выключенные для атома (остаются в строке только глобально включённые).
    type: list
    elements: str
    default: []
  x86_as_amd64:
    description: На x86-хосте использовать keyword C(amd64).
    type: bool
    default: false
  newuse:
    description: Флаг C(emerge --newuse).
    type: bool
    default: true
  update:
    description: Флаг C(emerge --update).
    type: bool
    default: true
author:
- Sheridan (home-it)
'''

EXAMPLES = r'''
- name: Установить пакет с дельтой USE
  portage_package:
    name: net-misc/aria2
    use_enabled: [xmlrpc, metalink]

- name: Установить нестабильную версию
  portage_package:
    name: app-editors/neovim
    unstable: true

- name: Удалить пакет
  portage_package:
    name: app-portage/layman
    state: absent
'''

RETURN = r'''
log:
  description: Путь к файлу лога упавшего emerge (только при сбое).
  type: str
  returned: failure
emerged:
  description: Был ли запуск emerge результативным (что-то собрано/установлено).
  type: bool
  returned: success
msg:
  description: Пояснение результата.
  type: str
  returned: always
'''

import os
import platform
import pwd
import re
import traceback

from ansible.module_utils.basic import AnsibleModule

PORTAGE_DIR = '/etc/portage'
LOG_DIR = '/var/log/portage/ansible'
EMERGE_CHANGED_RE = re.compile(r'(?:>+) Emerging (?:binary )?\(1 of')
EMERGE_PRETEND_RE = re.compile(r'\[(binary|ebuild)')


# ---------------------------------------------------------------------------
# Чистые функции (тестируются без ansible и файловой системы)
# ---------------------------------------------------------------------------

def atom_log_path(name, log_dir=LOG_DIR):
    return os.path.join(log_dir, name.replace('/', '_') + '.log')


def match_regexp(name):
    return '^%s\\s.*$' % re.escape(name)


def use_delta(enabled, disabled, global_use):
    global_set = set(global_use or [])
    enabled_kept = [f for f in (enabled or []) if f not in global_set]
    disabled_kept = [f for f in (disabled or []) if f in global_set]
    return disabled_kept, enabled_kept


def use_line(name, enabled, disabled):
    parts = [name]
    parts.extend('-' + f for f in (disabled or []))
    parts.extend(enabled or [])
    return ' '.join(parts)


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


def ensure_atom_in_text(text, line, regexp):
    pattern = re.compile(regexp)
    lines = text.split('\n')
    out = []
    replaced = False
    for existing in lines:
        if pattern.match(existing):
            if not replaced:
                out.append(line)
                replaced = True
            continue
        out.append(existing)
    if not replaced:
        if lines and lines[-1] == '':
            out[-1] = line
            out.append('')
        else:
            out.append(line)
    return '\n'.join(out)


def remove_atoms_from_text(text, regexp):
    pattern = re.compile(regexp)
    return '\n'.join(l for l in text.split('\n') if not pattern.match(l))


def parse_emerged_output(output, check_mode=False):
    for line in output.splitlines():
        if EMERGE_CHANGED_RE.match(line):
            return True
        if check_mode and EMERGE_PRETEND_RE.match(line):
            return True
    return False


# ---------------------------------------------------------------------------
# Операции с файловой системой (детерминированы, тестируются на tmpfs)
# ---------------------------------------------------------------------------

def resolve_uid(name, required=True, module=None):
    try:
        return pwd.getpwnam(name).pw_uid
    except KeyError:
        if required:
            if module is not None:
                module.fail_json(msg='Пользователь %s не найден' % name)
            return None
        return None


def ensure_dir(path, uid, gid, check_mode=False, mode=0o755):
    if os.path.isdir(path):
        return False
    if not check_mode:
        os.makedirs(path, mode=mode)
        if uid is not None:
            os.chown(path, uid, gid)
    return True


def ensure_atom_line(path, line, regexp, uid, check_mode=False, diffs=None):
    text = _read(path)
    base = text if text is not None else ''
    new_text = ensure_atom_in_text(base, line, regexp)
    if text is not None and new_text == text:
        return False
    _record_diff(diffs, text or '', new_text, path)
    if not check_mode:
        _write(path, new_text, uid)
    return True


def remove_atom_lines(path, regexp, uid, check_mode=False, diffs=None):
    text = _read(path)
    if text is None:
        return False
    new_text = remove_atoms_from_text(text, regexp)
    if new_text == text:
        return False
    _record_diff(diffs, text, new_text, path)
    if not check_mode:
        _write(path, new_text, uid)
    return True


def write_atom_log(name, stdout, stderr, log_dir=LOG_DIR):
    path = atom_log_path(name, log_dir)
    if not os.path.isdir(log_dir):
        os.makedirs(log_dir, mode=0o755)
    with open(path, 'w') as f:
        f.write('--- stdout ---\n')
        f.write(stdout)
        f.write('\n--- stderr ---\n')
        f.write(stderr)
        f.write('\n')
    return path


def clean_atom_log(name, log_dir=LOG_DIR):
    path = atom_log_path(name, log_dir)
    if os.path.exists(path):
        os.remove(path)
        return True
    return False


def _read(path):
    if not os.path.exists(path):
        return None
    with open(path) as f:
        return f.read()


def _write(path, text, uid):
    existed = os.path.exists(path)
    with open(path, 'w') as f:
        f.write(text)
    if not existed:
        os.chmod(path, 0o644)
    if uid is not None:
        try:
            os.chown(path, uid, -1)
        except OSError:
            pass


def _record_diff(diffs, before, after, path):
    if diffs is not None:
        diffs.append({'before': before, 'after': after, 'before_header': path,
                      'after_header': path})


# ---------------------------------------------------------------------------
# Запросы к portage и emerge (только на цели)
# ---------------------------------------------------------------------------

def fetch_global_use(module):
    portageq = module.get_bin_path('portageq', required=False)
    if not portageq:
        return set()
    rc, out, err = module.run_command([portageq, 'envvar', 'USE'])
    if rc != 0:
        return set()
    return set(out.split())


def query_installed(module, name):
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
        return bool(vdb.match(name))
    except Exception:
        return False


def run_emerge(module, name, action):
    emerge = module.get_bin_path('emerge', required=True)
    cmd = [emerge, '--ask=n']
    if module.check_mode:
        cmd.append('--pretend')
    if action == 'merge':
        cmd.append('--noreplace')
        if module.params['newuse']:
            cmd.append('--newuse')
        if module.params['update']:
            cmd.append('--update')
    else:
        cmd.append('--unmerge')
    cmd.append(name)
    rc, out, err = module.run_command(cmd)
    return cmd, rc, out, err


def fail_with_log(module, name, cmd, rc, out, err, files_changed):
    if module.check_mode:
        module.fail_json(
            msg='emerge упал в check_mode (--pretend)', cmd=' '.join(cmd),
            rc=rc, stdout=out, stderr=err, changed=files_changed,
        )
    log = write_atom_log(name, out, err)
    module.fail_json(
        msg='emerge завершился с ошибкой; полный вывод сохранён в %s' % log,
        cmd=' '.join(cmd), rc=rc, log=log, changed=files_changed,
    )


# ---------------------------------------------------------------------------
# Основной поток
# ---------------------------------------------------------------------------

def run_module():
    module = AnsibleModule(
        argument_spec=dict(
            name=dict(type='str', required=True),
            state=dict(type='str', default='present', choices=['present', 'absent']),
            unstable=dict(type='bool', default=False),
            use_enabled=dict(type='list', elements='str', default=[]),
            use_disabled=dict(type='list', elements='str', default=[]),
            x86_as_amd64=dict(type='bool', default=False),
            newuse=dict(type='bool', default=True),
            update=dict(type='bool', default=True),
        ),
        supports_check_mode=True,
    )

    name = module.params['name']
    if '/' not in name:
        module.fail_json(msg='name должен быть вида category/package: %s' % name)
    category = name.split('/')[0]
    state = module.params['state']
    diffs = [] if module._diff else None
    files_changed = False

    uid = resolve_uid('portage', required=(state == 'present'), module=module)

    if state == 'present':
        use_dir = os.path.join(PORTAGE_DIR, 'package.use')
        kw_dir = os.path.join(PORTAGE_DIR, 'package.accept_keywords')
        files_changed |= ensure_dir(use_dir, uid, 0, module.check_mode)
        files_changed |= ensure_dir(kw_dir, uid, 0, module.check_mode)

        regexp = match_regexp(name)

        global_use = fetch_global_use(module)
        disabled_kept, enabled_kept = use_delta(
            module.params['use_enabled'], module.params['use_disabled'], global_use,
        )
        use_path = os.path.join(use_dir, category)
        if disabled_kept or enabled_kept:
            line = use_line(name, enabled_kept, disabled_kept)
            files_changed |= ensure_atom_line(
                use_path, line, regexp, uid, module.check_mode, diffs,
            )
        else:
            files_changed |= remove_atom_lines(
                use_path, regexp, uid, module.check_mode, diffs,
            )

        kw = keyword_line(
            name, module.params['unstable'], module.params['x86_as_amd64'],
            host_arch(),
        )
        kw_path = os.path.join(kw_dir, category)
        if kw is not None:
            files_changed |= ensure_atom_line(
                kw_path, kw, regexp, uid, module.check_mode, diffs,
            )
        else:
            files_changed |= remove_atom_lines(
                kw_path, regexp, uid, module.check_mode, diffs,
            )
    else:
        regexp = match_regexp(name)
        for sub in ('package.use', 'package.accept_keywords'):
            files_changed |= remove_atom_lines(
                os.path.join(PORTAGE_DIR, sub, category), regexp, uid,
                module.check_mode, diffs,
            )

    if state == 'absent':
        if not query_installed(module, name):
            clean_atom_log(name)
            module.exit_json(changed=files_changed, emerged=False,
                             msg='Пакет не установлен', diff=diffs or [])
        cmd, rc, out, err = run_emerge(module, name, 'unmerge')
        if rc != 0:
            fail_with_log(module, name, cmd, rc, out, err, files_changed)
        clean_atom_log(name)
        module.exit_json(changed=True, emerged=True, msg='Пакет удалён',
                         diff=diffs or [])

    if not (module.params['newuse'] or module.params['update']):
        if query_installed(module, name):
            clean_atom_log(name)
            module.exit_json(changed=files_changed, emerged=False,
                             msg='Пакет уже установлен', diff=diffs or [])

    cmd, rc, out, err = run_emerge(module, name, 'merge')
    if rc != 0:
        fail_with_log(module, name, cmd, rc, out, err, files_changed)
    emerged = parse_emerged_output(out, module.check_mode)
    clean_atom_log(name)
    msg = 'Пакет обновлён/установлен' if emerged else 'Изменений нет'
    module.exit_json(changed=bool(files_changed or emerged), emerged=emerged,
                     msg=msg, diff=diffs or [])


def main():
    run_module()


if __name__ == '__main__':
    main()
