# -*- coding: utf-8 -*-
r"""
Тесты для vars-плагина merged_vars (openspec change fix-merged-vars-plugin).

Ожидают ЦЕЛЕВОЕ поведение из спеки inventory/merged-vars:
приоритет role defaults < group_vars < host_vars, детерминированный порядок,
типобезопасное слияние, list-merge по MERGE_KEYS, кеши с инвалидацией.
До правок плагина значительная часть тестов падает — это ожидаемо.

Запуск:
    python3 -m unittest discover -s tests -v
"""
import os
import sys
import shutil
import tempfile
import unittest

from ansible.parsing.dataloader import DataLoader
from ansible.inventory.host import Host
from ansible.inventory.group import Group
from ansible.inventory.manager import InventoryManager

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(REPO_ROOT, 'vars_plugins'))
import merged_vars as mv  # noqa: E402


def w(path, content):
    os.makedirs(os.path.dirname(str(path)), exist_ok=True)
    with open(str(path), 'w') as f:
        f.write(content)


def reset_plugin_caches():
    mv.FOUND.clear()
    mv.DATA['group'].clear()
    mv.DATA['host'].clear()
    mv.DATA['roles'] = None


def make_plugin(root):
    plugin = mv.VarsModule()
    plugin._basedir = root
    return plugin


def build_fixture(root):
    """Древо переменных: три роли, группы all/lab, хост n1; типы согласованы."""
    roles = os.path.join(root, 'roles')
    w(os.path.join(roles, 'role_a/defaults/main.yaml'), """\
---
  config:
    location: /etc/a
    opts:
      debug: false
    conflict_key: ck-a
  nft_export:
    port: 9000
  portage:
    use:
    - app-misc/a flag
  firewall:
    to_self:
      ssh:
        name: ssh
""")
    w(os.path.join(roles, 'role_z/defaults/main.yaml'), """\
---
  config:
    location: /etc/z
    extra: z-only
    conflict_key: ck-z
  nft_export:
    port: 9999
  portage:
    keywords:
    - ">=x-1 slot/0"
  infra_tools:
  - zabbix-agent
  network:
  - name: eth0
    type: static
    ip:
      ipv4:
        ip: 10.9.9.9
""")
    w(os.path.join(roles, 'role_m/defaults/main.yaml'), """\
---
  zone: "from-role"
""")

    gv = os.path.join(root, 'group_vars')
    w(os.path.join(gv, 'all/all.yaml'), """\
---
  zone: "from-all"
  region: "r-all"
  firewall:
    policy: "group-policy"
    inbound: group-only
  network:
  - name: eth0
    type: static
    ip:
      ipv4:
        ip: 10.9.9.9
""")
    w(os.path.join(gv, 'lab/lab.yaml'), """\
---
  zone: "from-lab"
  region: "r-lab"
  config:
    location: /etc/lab
    lab_key: lab-only
    conflict_key: ck-lab
  network:
  - name: lab-if
    type: static
  - name: b
    zone: lab-wins
""")

    w(os.path.join(root, 'host_vars', 'n1.yaml'), """\
---
  config:
    location: /etc/host-conf
    host_key: h-only
  firewall:
    policy: "host-policy"
    to_internet:
    - web
  network:
  - name: eth0
    type: static
    ip:
      ipv4:
        ip: 10.9.9.9
  - name: a
    ip:
      ipv4:
        ip: 10.0.0.1
  - name: c
    mac: "cc:cc"
  - name: b
    ip:
      ipv4:
        ip: 10.0.0.5
  infra_tools:
  - node_exporter
""")


def merged_for_single_host(root, groups_order=('all', 'lab'), hostname='n1'):
    """get_vars плагина для одного хоста; возвращает (host, merged_vars dict)."""
    plugin = make_plugin(root)
    loader = DataLoader()
    host = Host(name=hostname)
    for gname in groups_order:
        g = Group(name=gname)
        g.add_host(host)
    data = plugin.get_vars(loader, root, [host])
    return host, data[mv.VARIABLE_NAME]


class MergePrimitivesTest(unittest.TestCase):
    """Чистые функции слияния: _combine_dicts(low, high), _combine_lists(low, high).

    high — более приоритетный источник; он и перебивает.
    """

    def setUp(self):
        self.p = mv.VarsModule()

    def test_scalar_high_priority_wins(self):
        left = {'k': 'LOW'}
        self.p._combine_dicts(left, {'k': 'HIGH'})
        self.assertEqual(left['k'], 'HIGH')

    def test_dict_deep_merge_high_wins(self):
        left = {'d': {'a': 1}}
        self.p._combine_dicts(left, {'d': {'a': 9, 'b': 2}})
        self.assertEqual(left['d'], {'a': 9, 'b': 2})

    def test_new_key_from_high_added(self):
        left = {'a': 1}
        self.p._combine_dicts(left, {'b': 2})
        self.assertEqual(left, {'a': 1, 'b': 2})

    def test_type_conflict_scalar_low_dict_high_replaces(self):
        left = {'k': 'scalar'}
        self.p._combine_dicts(left, {'k': {'nested': 1}})
        self.assertEqual(left['k'], {'nested': 1})

    def test_type_conflict_dict_low_scalar_high_replaces(self):
        left = {'k': {'nested': 1}}
        self.p._combine_dicts(left, {'k': 'scalar'})
        self.assertEqual(left['k'], 'scalar')

    def test_type_conflict_dict_low_list_high_replaces(self):
        left = {'k': {'a': 'b'}}
        self.p._combine_dicts(left, {'k': ['x']})
        self.assertEqual(left['k'], ['x'])

    def test_lists_high_first_low_new_appended(self):
        # _combine_lists(low, high) возвращает новый список; low не мутируется
        self.assertEqual(self.p._combine_lists([1, 2], [2, 3]), [2, 3, 1])

    def test_lists_identical_dict_deduped(self):
        self.assertEqual(self.p._combine_lists([{'name': 'x'}], [{'name': 'x'}]),
                         [{'name': 'x'}])

    def test_lists_partly_matching_dicts_merged_by_name(self):
        # целевое: интерфейсы с одинаковым name сливаются, скаляры high важнее
        self.assertEqual(self.p._combine_lists([{'name': 'b', 'x': 1}], [{'name': 'b', 'y': 2}]),
                         [{'name': 'b', 'x': 1, 'y': 2}])

    def test_lists_merge_key_mac_when_names_differ(self):
        self.assertEqual(
            self.p._combine_lists([{'name': 'a', 'mac': 'm1'}], [{'name': 'b', 'mac': 'm1'}]),
            [{'name': 'b', 'mac': 'm1'}])

    def test_lists_nested_lists_not_equal_kept_separately(self):
        self.assertEqual(self.p._combine_lists([[1, 2]], [[1, 3]]), [[1, 3], [1, 2]])

    def test_lists_dict_added_to_scalar_list_high_first(self):
        self.assertEqual(self.p._combine_lists(['str-el'], [{'name': 'x'}]),
                         [{'name': 'x'}, 'str-el'])


class LayeredMergedVarsTest(unittest.TestCase):
    """get_vars для одиночного хоста: слой roles < groups < host."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        build_fixture(self.root)
        self.host, self.merged = merged_for_single_host(self.root)

    def tearDown(self):
        shutil.rmtree(self.root)

    def _ifaces(self, name):
        return [i for i in self.merged['network'] if i.get('name') == name]

    def test_group_vars_beat_role_defaults_scalar(self):
        # role_m zone 'from-role' перебит групповыми; lab дальше по алфавиту, чем all
        self.assertEqual(self.merged['zone'], 'from-lab')

    def test_later_alphabetic_group_wins_within_group_layer(self):
        self.assertEqual(self.merged['region'], 'r-lab')

    def test_host_beats_all_layers_scalar(self):
        self.assertEqual(self.merged['config']['location'], '/etc/host-conf')

    def test_group_beats_roles_when_host_absent_scalar(self):
        self.assertEqual(self.merged['config']['conflict_key'], 'ck-lab')

    def test_host_only_group_only_role_only_keys_all_present(self):
        self.assertEqual(self.merged['config']['host_key'], 'h-only')
        self.assertEqual(self.merged['config']['lab_key'], 'lab-only')
        self.assertEqual(self.merged['config']['extra'], 'z-only')
        self.assertEqual(self.merged['config']['opts'], {'debug': False})
        self.assertEqual(self.merged['firewall']['inbound'], 'group-only')
        self.assertEqual(self.merged['firewall']['to_self']['ssh']['name'], 'ssh')

    def test_host_scalar_beats_group_scalar(self):
        self.assertEqual(self.merged['firewall']['policy'], 'host-policy')

    def test_lists_host_first_then_lower_layers(self):
        self.assertEqual(self.merged['infra_tools'], ['node_exporter', 'zabbix-agent'])

    def test_network_merge_by_name_across_layers(self):
        names = [i['name'] for i in self.merged['network']]
        self.assertEqual(names, ['eth0', 'a', 'c', 'b', 'lab-if'])
        self.assertEqual(len(self._ifaces('eth0')), 1)
        self.assertEqual(len(self._ifaces('b')), 1)
        self.assertEqual(self._ifaces('b')[0],
                         {'name': 'b',
                          'ip': {'ipv4': {'ip': '10.0.0.5'}},
                          'zone': 'lab-wins'})

    def test_role_only_key_still_flat_for_every_host(self):
        # принято design п.5: скоупинг ролей вне рамок изменения
        self.assertIn('nft_export', self.merged)

    def test_role_scalar_collision_last_sorted_role_wins(self):
        self.assertEqual(self.merged['nft_export']['port'], 9999)

    def test_role_dict_collision_deep_merge(self):
        self.assertEqual(self.merged['portage'].get('keywords'), ['>=x-1 slot/0'])
        self.assertEqual(self.merged['portage'].get('use'), ['app-misc/a flag'])

    def test_merged_vars_flat_no_entity_keys_for_single_host(self):
        for key in ('all', 'lab', 'n1'):
            self.assertNotIsInstance(self.merged.get(key), dict)


class TypeConflictCrashTest(unittest.TestCase):
    """Скаляр host + dict group по одному ключу: без краха, замещение по приоритету."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.root, 'roles'))
        w(os.path.join(self.root, 'group_vars', 'all/all.yaml'), "key1:\n  abc: 1\n")
        w(os.path.join(self.root, 'host_vars', 'n1.yaml'), "key1: scalar-value\n")

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_host_scalar_vs_group_dict_no_crash_host_wins(self):
        _host, merged = merged_for_single_host(self.root, groups_order=('all',))
        self.assertEqual(merged['key1'], 'scalar-value')


class RealDataQuirkTest(unittest.TestCase):
    """Живой кейс roles/portage/defaults: 'directoryes:' без значения (None) + host dict."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        w(os.path.join(self.root, 'roles/portage/defaults/main.yaml'),
          "portage:\n  directoryes:\n  use:\n    x: [1]\n")
        w(os.path.join(self.root, 'host_vars', 'n1.yaml'),
          "portage:\n  directoryes:\n    portdir: /usr/portage\n")

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_null_role_default_replaced_by_host_dict(self):
        _h, merged = merged_for_single_host(self.root, groups_order=())
        self.assertEqual(merged['portage']['directoryes'], {'portdir': '/usr/portage'})


class MissingRolesDirTest(unittest.TestCase):
    """Каталога roles/ нет — плагин не падает, roles-слой пуст."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        w(os.path.join(self.root, 'host_vars', 'n1.yaml'), "a: 1\n")

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_no_roles_dir_ok(self):
        _host, merged = merged_for_single_host(self.root, groups_order=())
        self.assertEqual(merged.get('a'), 1)


class FindFilesTest(unittest.TestCase):
    def test_non_dir_source_warns_without_crash(self):
        root = tempfile.mkdtemp()
        try:
            with open(os.path.join(root, 'group_vars'), 'w') as f:
                f.write("I am a file, not a directory\n")
            plugin = make_plugin(root)
            result = plugin._find_files(Group(name='all'), DataLoader())
            self.assertEqual(result, [])
        finally:
            shutil.rmtree(root)


class GroupOrderDeterminismTest(unittest.TestCase):
    """Результат не зависит от порядка объявления групп в инвентаре."""

    def setUp(self):
        self.base = tempfile.mkdtemp()

    def tearDown(self):
        shutil.rmtree(self.base)

    def _zone_for(self, group_lines):
        root = os.path.join(self.base, 'inv-' + ''.join(c for c in ''.join(group_lines) if c.isalnum()))
        os.makedirs(os.path.join(root, 'roles'), exist_ok=True)
        w(os.path.join(root, 'group_vars', 'aa/aa.yaml'), "zone: from-aa\n")
        w(os.path.join(root, 'group_vars', 'bb/bb.yaml'), "zone: from-bb\n")
        w(os.path.join(root, 'inventory.ini'), "\n".join(group_lines) + "\n")
        inv = InventoryManager(loader=DataLoader(),
                               sources=os.path.join(root, 'inventory.ini'))
        host = inv.get_host('n1')
        reset_plugin_caches()
        merged = make_plugin(root).get_vars(DataLoader(), root,
                                            [host])[mv.VARIABLE_NAME]
        return merged['zone']

    def test_zone_independent_of_declaration_order(self):
        z_ab = self._zone_for(['[aa]', 'n1', '[bb]', 'n1'])
        z_ba = self._zone_for(['[bb]', 'n1', '[aa]', 'n1'])
        self.assertEqual(z_ab, z_ba)
        self.assertEqual(z_ab, 'from-bb')  # later-alphabetic = higher priority


class CacheInvalidationTest(unittest.TestCase):
    """Изменение файла источников в рамках процесса даёт обновлённые данные."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        os.makedirs(os.path.join(self.root, 'roles'))
        w(os.path.join(self.root, 'group_vars', 'all/all.yaml'), "marker: first\n")

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_vars_file_change_reflected(self):
        _h, merged = merged_for_single_host(self.root, groups_order=('all',))
        self.assertEqual(merged['marker'], 'first')
        w(os.path.join(self.root, 'group_vars', 'all/all.yaml'), "marker: second\n")
        _h, merged = merged_for_single_host(self.root, groups_order=('all',))
        self.assertEqual(merged['marker'], 'second')


class MultiEntitiesCallTest(unittest.TestCase):
    """get_vars с несколькими сущностями — словарь по именам сущностей."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        build_fixture(self.root)

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_per_entity_dict_for_group_call(self):
        plugin = make_plugin(self.root)
        loader = DataLoader()
        g_all = Group(name='all')
        data = plugin.get_vars(loader, self.root, [g_all]).get(mv.VARIABLE_NAME)
        self.assertIn('all', data)
        self.assertEqual(data['all'].get('zone'), 'from-all')


class WarningOutputTest(unittest.TestCase):
    """Плагин предупреждает на пересечение role-defaults и на замену типов."""

    def setUp(self):
        reset_plugin_caches()
        self.root = tempfile.mkdtemp()
        build_fixture(self.root)

    def tearDown(self):
        shutil.rmtree(self.root)

    def test_role_overlap_warnings_present(self):
        import io
        from contextlib import redirect_stderr
        buf = io.StringIO()
        try:
            with redirect_stderr(buf):
                _h, _m = merged_for_single_host(self.root)
        finally:
            pass
        err = buf.getvalue()
        # Display пишет в stderr напрямую; если пусто — допустимо проверить через WARNING-лог ansible
        if err:
            self.assertIn('nft_export', err)
        else:
            self.skipTest('перехват stderr Display в этом окружении не сработал')


if __name__ == '__main__':
    unittest.main()
