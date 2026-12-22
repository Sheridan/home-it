# -*- coding: utf-8 -*-
r"""
Страж формата записей манифеста пакетов (openspec change package-manifest, D2).

Проверяет структуру трёхслойного манифеста (spec system/package-manifest):
- roles/*/defaults/main.yaml: голый top-level `packages` — список валидных записей;
- host_vars/, group_vars/: `host_packages` / `group_packages` — списки валидных
  записей; слои group/host НЕ определяют голое `packages`;
- запись манифеста: `name` вида category/package (regex ^[^/]+/[^/]+$),
  допустимые ключи {name, state, use, unstable, x86_as_amd64, check_keyword},
  `state` ∈ {present, absent}, `use.enabled`/`use.disabled` — списки строк,
  `check_keyword` — bool (для live-ebuild'ов с KEYWORDS="" — false).

Vault-файлы ($ANSIBLE_VAULT) и не-YAML пропускаются.

Запуск:
    python3 -m unittest tests.modules.test_package_manifest -v
"""
import os
import re
import unittest

import yaml

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

NAME_RE = re.compile(r'^[^/]+/[^/]+$')
ENTRY_KEYS = {'name', 'state', 'use', 'unstable', 'x86_as_amd64',
              'check_keyword'}
USE_KEYS = {'enabled', 'disabled'}
STATES = ('present', 'absent')
VAR_FILE_EXT = ('.yaml', '.yml')


def load_yaml(path):
    """YAML-файл → данные; vault-файлы → None (пропуск)."""
    with open(path) as f:
        content = f.read()
    if content.lstrip().startswith('$ANSIBLE_VAULT'):
        return None
    return yaml.safe_load(content)


def check_record(entry, where, errors):
    """Валидация одной записи манифеста; ошибки копятся в errors."""
    if not isinstance(entry, dict):
        errors.append('%s: запись должна быть mapping, получено %s'
                      % (where, type(entry).__name__))
        return
    extra = set(entry) - ENTRY_KEYS
    if extra:
        errors.append('%s: недопустимые ключи записи: %s'
                      % (where, ', '.join(sorted(extra))))
    name = entry.get('name')
    if not isinstance(name, str) or not NAME_RE.match(name):
        errors.append('%s: name должен быть вида category/package, получено: %r'
                      % (where, name))
    state = entry.get('state', 'present')
    if state not in STATES:
        errors.append('%s: state должен быть одним из %s, получено: %r'
                      % (where, list(STATES), state))
    check_keyword = entry.get('check_keyword', True)
    if not isinstance(check_keyword, bool):
        errors.append('%s: check_keyword должен быть bool, получено: %r'
                      % (where, check_keyword))
    use = entry.get('use')
    if use is not None:
        if not isinstance(use, dict):
            errors.append('%s: use должен быть mapping' % where)
        else:
            unknown_use = set(use) - USE_KEYS
            if unknown_use:
                errors.append('%s: недопустимые ключи use: %s'
                              % (where, ', '.join(sorted(unknown_use))))
            for key in ('enabled', 'disabled'):
                value = use.get(key)
                if value is None:
                    continue
                if not isinstance(value, list) or \
                        not all(isinstance(flag, str) for flag in value):
                    errors.append('%s: use.%s должен быть списком строк'
                                  % (where, key))


def check_package_list(value, where, errors):
    """Валидация списка записей манифеста."""
    if not isinstance(value, list):
        errors.append('%s: должен быть списком, получено %s'
                      % (where, type(value).__name__))
        return
    for i, entry in enumerate(value):
        check_record(entry, '%s[%d]' % (where, i), errors)


class TestRoleDefaultsPackages(unittest.TestCase):
    """Голый top-level `packages` в defaults ролей."""

    def test_role_packages_records(self):
        errors = []
        roles_dir = os.path.join(REPO_ROOT, 'roles')
        for role in sorted(os.listdir(roles_dir)):
            path = os.path.join(roles_dir, role, 'defaults', 'main.yaml')
            if not os.path.isfile(path):
                continue
            data = load_yaml(path)
            if not isinstance(data, dict) or 'packages' not in data:
                continue
            rel = os.path.relpath(path, REPO_ROOT)
            check_package_list(data['packages'], '%s: packages' % rel, errors)
        self.assertEqual(errors, [], '\n'.join(errors))


class TestHostGroupVars(unittest.TestCase):
    """host_packages/group_packages в host_vars/group_vars; запрет голого packages."""

    def test_host_group_packages_records(self):
        errors = []
        for layer, key in (('host_vars', 'host_packages'),
                           ('group_vars', 'group_packages')):
            root = os.path.join(REPO_ROOT, layer)
            for dirpath, _dirnames, filenames in os.walk(root):
                for filename in sorted(filenames):
                    if not filename.endswith(VAR_FILE_EXT):
                        continue
                    path = os.path.join(dirpath, filename)
                    rel = os.path.relpath(path, REPO_ROOT)
                    data = load_yaml(path)
                    if not isinstance(data, dict):
                        continue
                    if key in data:
                        check_package_list(data[key], '%s: %s' % (rel, key),
                                           errors)
                    if 'packages' in data:
                        errors.append('%s: слой %s не определяет голое packages'
                                      % (rel, layer))
        self.assertEqual(errors, [], '\n'.join(errors))


if __name__ == '__main__':
    unittest.main()
