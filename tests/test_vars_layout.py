# -*- coding: utf-8 -*-
r"""
Страж структурных инвариантов раскладки переменных (openspec change merged-vars-removal).

Часть 1 (задача 3.6, фаза (b)):
- повышенные деревья (P2, design D7): консёрны tor/ntpd/xorg/hyprland объявлены в
  `group_vars/all/<concern>.yaml` и ОТСУТСТВУЮТ в defaults соответствующих ролей
  (роль сохраняет только packages-манифест);
- сплит windows (P4, design D5): `windows_packages`/`windows_oem`/`windows_tune`
  объявлены ровно одной ролью (windows_packages — packages, windows_oem — windows_oem,
  windows_tune — windows_tune); host-объявления — только в host_vars/elena-notebook.yaml
  (windows_oem — полное дерево P3, windows_users); обёртка `windows` больше нигде не
  существует (роль defaults / group_vars / host_vars).

Vault-файлы ($ANSIBLE_VAULT) и не-YAML пропускаются.

Запуск:
    python3 -m unittest tests.test_vars_layout -v
"""
import os
import unittest

import yaml

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))

# Консёрны, повышенные в group_vars/all (фаза b, design D7/P2)
PROMOTED_CONCERNS = ('tor', 'ntpd', 'xorg', 'hyprland')

# Сплит консёрна windows (фаза b, design D5/P4): variable -> owning role
WINDOWS_SPLIT = {
    'windows_packages': 'packages',
    'windows_oem': 'windows_oem',
    'windows_tune': 'windows_tune',
}

VAR_FILE_EXT = ('.yaml', '.yml')


def load_yaml(path):
    """YAML-файл → данные; vault-файлы и не-YAML → None (пропуск)."""
    try:
        with open(path) as f:
            content = f.read()
    except (OSError, UnicodeDecodeError):
        return None
    if content.lstrip().startswith('$ANSIBLE_VAULT'):
        return None
    try:
        return yaml.safe_load(content)
    except yaml.YAMLError:
        return None


def iter_files(root, recursive=True):
    """YAML-файлы под root (рекурсивно, если recursive)."""
    base = os.path.join(REPO_ROOT, root)
    if not os.path.isdir(base):
        return
    if recursive:
        for dirpath, dirnames, filenames in os.walk(base):
            dirnames[:] = [d for d in dirnames if d != '__pycache__']
            for fn in sorted(filenames):
                if fn.endswith(VAR_FILE_EXT):
                    yield os.path.join(dirpath, fn)
    else:
        for fn in sorted(os.listdir(base)):
            p = os.path.join(base, fn)
            if os.path.isfile(p) and fn.endswith(VAR_FILE_EXT):
                yield p


def iter_role_defaults():
    """(role_name, path) для всех roles/*/defaults/main.yaml."""
    roles_dir = os.path.join(REPO_ROOT, 'roles')
    for role in sorted(os.listdir(roles_dir)):
        p = os.path.join(roles_dir, role, 'defaults', 'main.yaml')
        if os.path.isfile(p):
            yield role, p


def declaring_roles(key):
    """Имена ролей, объявляющих top-level key в своих defaults."""
    found = []
    for role, p in iter_role_defaults():
        data = load_yaml(p)
        if isinstance(data, dict) and key in data:
            found.append(role)
    return found


def declaring_hosts(key):
    """Имена host-файлов (относительные пути), объявляющих top-level key."""
    found = []
    for p in iter_files('host_vars'):
        data = load_yaml(p)
        if isinstance(data, dict) and key in data:
            found.append(os.path.relpath(p, REPO_ROOT))
    return found


def declaring_group_vars(key):
    """Имена group-файлов (относительные пути), объявляющих top-level key."""
    found = []
    for p in iter_files('group_vars'):
        data = load_yaml(p)
        if isinstance(data, dict) and key in data:
            found.append(os.path.relpath(p, REPO_ROOT))
    return found


class TestPromotedTrees(unittest.TestCase):
    """P2 (D7): кросс-ролевые консёрны повышены в group_vars/all."""

    def test_promoted_tree_exists_in_group_vars_all(self):
        for concern in PROMOTED_CONCERNS:
            path = os.path.join(REPO_ROOT, 'group_vars', 'all', f'{concern}.yaml')
            self.assertTrue(os.path.isfile(path),
                            f'{concern}: нет group_vars/all/{concern}.yaml')
            data = load_yaml(path)
            self.assertIsInstance(data, dict, f'{concern}.yaml: не dict')
            tree = data.get(concern)
            self.assertIsInstance(tree, dict,
                                  f'{concern}.yaml: нет top-level ключа {concern}')
            self.assertTrue(tree, f'{concern}.yaml: пустое дерево')

    def test_promoted_tree_absent_from_role_defaults(self):
        # роль сохраняет только packages-манифест — дерева консёрна в defaults быть не должно
        for concern in PROMOTED_CONCERNS:
            role, p = concern, os.path.join(REPO_ROOT, 'roles', concern, 'defaults', 'main.yaml')
            self.assertTrue(os.path.isfile(p), f'{role}: нет defaults/main.yaml')
            data = load_yaml(p)
            self.assertIsInstance(data, dict, f'{role}/defaults: не dict')
            self.assertNotIn(concern, data,
                             f'{role}/defaults/main.yaml: дерево {concern} не повышено '
                             f'(осталось в defaults)')


class TestWindowsSplit(unittest.TestCase):
    """P4 (D5): сплит windows в непересекающиеся top-level переменные."""

    def test_each_windows_var_declared_by_exactly_one_role(self):
        for var, owner in WINDOWS_SPLIT.items():
            roles = declaring_roles(var)
            self.assertEqual(roles, [owner],
                             f'{var}: ожидается ровно одна роль-владелец {owner}, '
                             f'найдено {roles}')

    def test_windows_host_overrides_only_elena_notebook(self):
        # host-оверрайды windows_oem (полное дерево, P3) и windows_users — только elena-notebook
        self.assertEqual(declaring_hosts('windows_oem'),
                         [os.path.join('host_vars', 'elena-notebook.yaml')])
        self.assertEqual(declaring_hosts('windows_users'),
                         [os.path.join('host_vars', 'elena-notebook.yaml')])
        # windows_packages/windows_tune — role-local, host-объявлений нет
        self.assertEqual(declaring_hosts('windows_packages'), [])
        self.assertEqual(declaring_hosts('windows_tune'), [])

    def test_windows_wrapper_removed(self):
        # обёртка `windows` не существует ни в одном слое
        for key, sources in (('windows', declaring_roles('windows')),
                             ('windows(group_vars)', declaring_group_vars('windows')),
                             ('windows(host_vars)', declaring_hosts('windows'))):
            self.assertEqual(sources, [], f'обёртка {key} ещё объявлена: {sources}')


if __name__ == '__main__':
    unittest.main()