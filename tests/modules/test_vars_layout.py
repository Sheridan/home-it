# -*- coding: utf-8 -*-
r"""
Страж структурных инвариантов раскладки переменных (openspec changes:
merged-vars-removal, fix-dist-difference-shadowing).

Часть 1 (задача 3.6, фаза (b)):
- повышенные деревья (P2, design D7): консёрны tor/ntpd/xorg/hyprland объявлены в
  `group_vars/all/<concern>.yaml` и ОТСУТСТВУЮТ в defaults соответствующих ролей
  (роль сохраняет только packages-манифест);
- сплит windows (P4, design D5): `windows_packages`/`windows_oem`/`windows_tune`
  объявлены ровно одной ролью (windows_packages — packages, windows_oem — windows_oem,
  windows_tune — windows_tune); host-объявления — только в host_vars/elena-notebook.yaml
  (windows_oem — полное дерево P3, windows_users); обёртка `windows` больше нигде не
  существует (роль defaults / group_vars / host_vars).

Часть 2 (задача 4.9, фаза (c)):
- расплющенные host-деревья (P3, design D7): ly/wayland/pipewire/grub2/
  node_exporter/hardware — словари, содержащие все top-level ключи defaults
  роли-владельца (hardware — fallback-дефолты smartctl_exporter) и ключи,
  необходимые потребителям (textfile_dir, storage). Старый чек-лист
  бинарников/путей (self-check ключи required_*) у ly/wayland/pipewire
  удалён — проверка пакетов через манифест `packages` (change
  workstation-packages-manifest), обязательных ключей-потребителей у этих
  консёрнов нет.

Часть 3 (задача 5.4, фаза (d)):
- firewall (D3): имена <group>_to_internet уникальны среди всех group_vars
  (коллизий top-level нет); top-level ключ firewall в group_vars отсутствует
  (host-часть host_to_internet/to_host — только host_vars, single-source);
- observer (D4): фрагменты observer_journald/observer_logfile/
  observer_journald_extra/observer_grafana объявлены ровно по одному разу;
  top-level ключ observer в group_vars отсутствует.

Часть 4 (change fix-dist-difference-shadowing, задача 3.1, design D7):
- dist_difference: объявлен ровно в одном файле — group_vars/all/dist_difference.yaml;
  отсутствует в defaults всех ролей (ранее дублировался в defaults nginx и
  node_exporter — effective-значение для кросс-ролевых читателей зависело от
  порядка ролей и import_role); под-ключи nginx.user и
  node_exporter.{user,binary_path} присутствуют с map по дистрибутивам.

Vault-файлы ($ANSIBLE_VAULT) и не-YAML пропускаются.

Запуск:
    python3 -m unittest tests.modules.test_vars_layout -v
"""
import os
import unittest

import yaml

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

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


class TestFlattenedHostTrees(unittest.TestCase):
    """P3 (D7): расплющенные host-деревья — полные effective-структуры.

    Для каждого консёрна фазы (c) (ly/wayland/pipewire/grub2/node_exporter/
    hardware): если у хоста есть host-объявление консёрна, оно ЯВЛЯЕТСЯ СЛОВАРЁМ
    и содержит все top-level ключи эталонных defaults (роль-владелец; для
    hardware — fallback-дефолты роли smartctl_exporter), плюс ключи, которые
    читают потребители (node_exporter: textfile_dir; hardware: storage).
    У ly/wayland/pipewire обязательных ключей-потребителей нет: старый
    чек-лист бинарников/путей (self-check ключи required_*) удалён
    (change workstation-packages-manifest, проверка пакетов — через
    манифест `packages` роли). Нативное замещение слоями не должно терять
    ни одного ключа эталона.
    """

    # консёрн -> (роль-владелец defaults для сверки, обязательные ключи потребителям)
    CONCERNS = {
        'ly': ('ly', ()),
        'wayland': ('wayland', ()),
        'pipewire': ('pipewire', ()),
        'grub2': ('grub2', ()),
        'node_exporter': ('node_exporter', ('textfile_dir',)),
        'hardware': ('smartctl_exporter', ('storage',)),
    }

    def reference_tree(self, role):
        p = os.path.join(REPO_ROOT, 'roles', role, 'defaults', 'main.yaml')
        data = load_yaml(p)
        self.assertIsInstance(data, dict, f'{role}/defaults: не dict')
        return data

    def host_concern_files(self, concern):
        """Файлы host_vars (файл консёрна или main.yaml и т.п.), где объявлен ключ."""
        found = {}
        host_dir = os.path.join(REPO_ROOT, 'host_vars')
        for entry in sorted(os.listdir(host_dir)):
            p = os.path.join(host_dir, entry)
            if os.path.isdir(p):
                candidates = [os.path.join(p, f'{concern}.yaml')]
                candidates += [os.path.join(p, f) for f in sorted(os.listdir(p))
                               if f.endswith(VAR_FILE_EXT)]
            elif entry.endswith(VAR_FILE_EXT):
                candidates = [p]
            else:
                continue
            for cand in candidates:
                if not os.path.isfile(cand):
                    continue
                data = load_yaml(cand)
                if isinstance(data, dict) and concern in data:
                    found.setdefault(entry, cand)
        return found

    def test_flattened_trees_are_dicts_with_required_keys(self):
        for concern, (role, required_keys) in self.CONCERNS.items():
            defaults = self.reference_tree(role)
            ref = defaults.get(concern)
            if not isinstance(ref, dict):
                continue  # у роли-владельца нет дерева консёрна — сверять не с чем
            ref_keys = set(ref)
            hosts = self.host_concern_files(concern)
            self.assertTrue(hosts, f'{concern}: ни один host_vars не объявлен?!')
            for host, path in hosts.items():
                data = load_yaml(path)
                tree = data[concern]
                self.assertIsInstance(tree, dict,
                                      f'{host}/{os.path.basename(path)}: {concern} не словарь')
                missing = ref_keys - set(tree)
                self.assertFalse(missing,
                                 f'{host}: расплющенное {concern} потеряло ключи defaults {role}: '
                                 f'{sorted(missing)}')
                for key in required_keys:
                    self.assertIn(key, tree,
                                  f'{host}: в {concern} нет ключа {key} (нужен потребителям)')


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


class TestFirewallSplit(unittest.TestCase):
    """P4 (D3): firewall-группы — top-level <group>_to_internet, host-часть вложена."""

    def test_to_internet_names_unique_across_group_vars(self):
        seen = {}
        for p in iter_files('group_vars'):
            data = load_yaml(p)
            if not isinstance(data, dict):
                continue
            for key in data:
                if key.endswith('_to_internet'):
                    seen.setdefault(key, []).append(os.path.relpath(p, REPO_ROOT))
        self.assertTrue(seen, 'не нашлось ни одного <group>_to_internet')
        for key, files in seen.items():
            self.assertEqual(len(files), 1,
                             f'{key}: коллизия top-level в group_vars: {files}')

    def test_no_firewall_wrapper_in_group_vars(self):
        for p in iter_files('group_vars'):
            data = load_yaml(p)
            if isinstance(data, dict):
                self.assertNotIn('firewall', data,
                                 f'{p}: top-level ключ firewall в group_vars (должен быть '
                                 f'только в host_vars — single-source)')


class TestObserverFragments(unittest.TestCase):
    """P4 (D4): observer-фрагменты — независимые top-level переменные."""

    FRAGMENTS = {
        'observer_journald': 'group_vars/all/all.yaml',
        'observer_logfile': 'group_vars/gentoo.yaml',
        'observer_journald_extra': os.path.join('host_vars', 'gate', 'observer.yaml'),
        'observer_grafana': os.path.join('host_vars', 'gate', 'observer.yaml'),
    }

    def test_fragments_declared_exactly_once(self):
        for frag, expected_file in self.FRAGMENTS.items():
            found = []
            for p in list(iter_files('group_vars')) + list(iter_files('host_vars')):
                data = load_yaml(p)
                if isinstance(data, dict) and frag in data:
                    found.append(os.path.relpath(p, REPO_ROOT))
            self.assertEqual(found, [expected_file],
                             f'{frag}: объявление не ровно в одном месте {expected_file}: {found}')

    def test_no_observer_wrapper_in_group_vars(self):
        for p in iter_files('group_vars'):
            data = load_yaml(p)
            if isinstance(data, dict):
                self.assertNotIn('observer', data,
                                 f'{p}: top-level ключ observer в group_vars '
                                 f'(фрагменты D4 — observer_journald/observer_logfile)')


class TestDistDifferenceSingleSource(unittest.TestCase):
    """fix-dist-difference-shadowing (design D7): единый источник dist_difference.

    Top-level ключ dist_difference ранее объявлялся в defaults двух ролей
    (nginx, node_exporter) с разными под-ключами — effective-значение для
    кросс-ролевых читателей зависело от порядка ролей и
    import_role (design D1–D3). Теперь ключ объявлен ровно один раз —
    group_vars/all/dist_difference.yaml; роли его не дублируют.
    """

    EXPECTED_FILE = os.path.join('group_vars', 'all', 'dist_difference.yaml')
    DISTROS = ('Ubuntu', 'Debian', 'Gentoo')

    def test_dist_difference_declared_only_in_group_vars_all(self):
        found = (declaring_group_vars('dist_difference')
                 + declaring_hosts('dist_difference'))
        self.assertEqual(found, [self.EXPECTED_FILE],
                         f'dist_difference: ожидается ровно одно объявление в '
                         f'{self.EXPECTED_FILE}, найдено: {found}')

    def test_dist_difference_absent_from_role_defaults(self):
        # дубль в defaults любой роли возвращает зависимость резолвинга
        # от порядка ролей и import_role — см. design D1–D3
        roles = declaring_roles('dist_difference')
        self.assertEqual(roles, [],
                         f'dist_difference: найден в defaults ролей (второй источник): '
                         f'{roles}')

    def assert_distro_map(self, mapping, what):
        self.assertIsInstance(mapping, dict, f'{what}: не словарь')
        missing = [d for d in self.DISTROS if d not in mapping]
        self.assertFalse(missing, f'{what}: нет map по дистрибутивам, отсутствуют {missing}')

    def test_subtrees_present_with_distro_maps(self):
        data = load_yaml(os.path.join(REPO_ROOT, self.EXPECTED_FILE))
        self.assertIsInstance(data, dict, f'{self.EXPECTED_FILE}: не dict')
        tree = data.get('dist_difference')
        self.assertIsInstance(tree, dict,
                              f'{self.EXPECTED_FILE}: нет top-level ключа dist_difference')

        nginx = tree.get('nginx')
        self.assertIsInstance(nginx, dict, 'dist_difference.nginx: не словарь')
        self.assert_distro_map(nginx.get('user'), 'dist_difference.nginx.user')

        ne = tree.get('node_exporter')
        self.assertIsInstance(ne, dict, 'dist_difference.node_exporter: не словарь')
        self.assert_distro_map(ne.get('user'), 'dist_difference.node_exporter.user')
        self.assert_distro_map(ne.get('binary_path'),
                               'dist_difference.node_exporter.binary_path')


if __name__ == '__main__':
    unittest.main()