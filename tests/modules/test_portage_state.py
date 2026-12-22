# -*- coding: utf-8 -*-
r"""
Unit-тесты модуля library/portage_state.py (openspec change add-portage-state-module).

Проверяются чистые функции сравнения (USE-drift по собранному USE, keyword,
ожидаемый keyword из unstable/x86_as_amd64/архитектуры, агрегация отчёта)
и поток модуля на mock-vartree (без реального portage и записи на диск).

Тесты:
    python3 -m unittest tests.modules.test_portage_state -v
"""
import contextlib
import importlib.util
import os
import platform
import re
import sys
import types
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))
MODULE_PATH = os.path.join(REPO_ROOT, 'library', 'portage_state.py')

_spec = importlib.util.spec_from_file_location('portage_state', MODULE_PATH)
ps = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(ps)


class TestHostArch(unittest.TestCase):
    def test_known_machines(self):
        self.assertEqual(ps.host_arch('x86_64'), 'amd64')
        self.assertEqual(ps.host_arch('i686'), 'x86')

    def test_default_uses_platform(self):
        self.assertEqual(ps.host_arch(), ps.host_arch(platform.machine()))
        self.assertIn(ps.host_arch(), ('amd64', 'x86'))


class TestKeywordLine(unittest.TestCase):
    def test_unstable_amd64(self):
        self.assertEqual(ps.keyword_line('a/b', True, False, 'amd64'), 'a/b ~amd64')

    def test_unstable_x86(self):
        self.assertEqual(ps.keyword_line('a/b', True, False, 'x86'), 'a/b ~x86')

    def test_unstable_x86_as_amd64(self):
        self.assertEqual(ps.keyword_line('a/b', True, True, 'x86'), 'a/b ~amd64')

    def test_x86_as_amd64_without_unstable(self):
        self.assertEqual(ps.keyword_line('a/b', False, True, 'x86'), 'a/b amd64')

    def test_amd64_host_ignores_x86_as_amd64(self):
        self.assertIsNone(ps.keyword_line('a/b', False, True, 'amd64'))

    def test_plain(self):
        self.assertIsNone(ps.keyword_line('a/b', False, False, 'amd64'))


class TestMatchRegexp(unittest.TestCase):
    def test_literal_name(self):
        regexp = ps.match_regexp('dev-libs/libstdc++')
        self.assertTrue(re.match(regexp, 'dev-libs/libstdc++ foo bar'))
        self.assertFalse(re.match(regexp, 'dev-libs/libstdcXX foo'))
        self.assertFalse(re.match(regexp, 'dev-libs/libstdc++foo'))


class TestExpectedKeyword(unittest.TestCase):
    def test_unstable_amd64(self):
        self.assertEqual(ps.expected_keyword(True, False, 'amd64'), '~amd64')

    def test_unstable_x86(self):
        self.assertEqual(ps.expected_keyword(True, False, 'x86'), '~x86')

    def test_unstable_x86_as_amd64(self):
        self.assertEqual(ps.expected_keyword(True, True, 'x86'), '~amd64')

    def test_x86_as_amd64_stable(self):
        self.assertEqual(ps.expected_keyword(False, True, 'x86'), 'amd64')

    def test_x86_as_amd64_ignored_on_amd64_host(self):
        self.assertEqual(ps.expected_keyword(False, True, 'amd64'), 'amd64')

    def test_stable_is_host_arch(self):
        self.assertEqual(ps.expected_keyword(False, False, 'amd64'), 'amd64')
        self.assertEqual(ps.expected_keyword(False, False, 'x86'), 'x86')


class TestParseUseFlags(unittest.TestCase):
    def test_mixed(self):
        self.assertEqual(ps.parse_use_flags('ssl -gtk X'), {'ssl', 'X'})

    def test_disabled_only(self):
        self.assertEqual(ps.parse_use_flags('-gtk -ssl'), set())

    def test_reenabled_after_disabled(self):
        self.assertEqual(ps.parse_use_flags('-ssl ssl'), {'ssl'})

    def test_empty_and_none(self):
        self.assertEqual(ps.parse_use_flags(''), set())
        self.assertEqual(ps.parse_use_flags(None), set())


class TestUseDrift(unittest.TestCase):
    def test_missing_enabled(self):
        result = ps.use_drift('ssl', ['ssl', 'xmlrpc'], [])
        self.assertEqual(result['missing_enabled'], ['xmlrpc'])
        self.assertEqual(result['present_disabled'], [])

    def test_present_disabled(self):
        result = ps.use_drift('ssl gtk', [], ['gtk'])
        self.assertEqual(result['missing_enabled'], [])
        self.assertEqual(result['present_disabled'], ['gtk'])

    def test_no_drift(self):
        result = ps.use_drift('ssl xmlrpc -gtk', ['ssl'], ['gtk'])
        self.assertEqual(result, {'missing_enabled': [], 'present_disabled': []})

    def test_disabled_flag_absent_from_build_is_not_drift(self):
        # флага нет в собранном USE — он фактически выключен
        result = ps.use_drift('ssl', [], ['gtk'])
        self.assertEqual(result['present_disabled'], [])

    def test_both_kinds_at_once(self):
        result = ps.use_drift('ssl', ['ssl', 'xmlrpc', 'acl'], ['gtk', 'geoip'])
        self.assertEqual(result['missing_enabled'], ['xmlrpc', 'acl'])
        self.assertEqual(result['present_disabled'], [])
        result = ps.use_drift('ssl gtk xmlrpc', ['acl'], ['gtk'])
        self.assertEqual(result, {'missing_enabled': ['acl'],
                                  'present_disabled': ['gtk']})

    def test_order_preserved(self):
        result = ps.use_drift('', ['b', 'a', 'c'], [])
        self.assertEqual(result['missing_enabled'], ['b', 'a', 'c'])

    def test_none_inputs(self):
        self.assertEqual(ps.use_drift(None, None, None),
                         {'missing_enabled': [], 'present_disabled': []})


class TestKeywordOk(unittest.TestCase):
    def test_string_input_match(self):
        self.assertTrue(ps.keyword_ok('amd64 ~arm64', '~arm64'))

    def test_list_input_match(self):
        self.assertTrue(ps.keyword_ok(['amd64', '~arm64'], 'amd64'))

    def test_mismatch(self):
        self.assertFalse(ps.keyword_ok(['~amd64'], 'amd64'))

    def test_empty(self):
        self.assertFalse(ps.keyword_ok('', 'amd64'))
        self.assertFalse(ps.keyword_ok(None, 'amd64'))
        self.assertFalse(ps.keyword_ok([], 'amd64'))


class TestCpvVersion(unittest.TestCase):
    def test_plain(self):
        self.assertEqual(ps.cpv_version('net-misc/aria2-1.36.0'), '1.36.0')

    def test_revision(self):
        self.assertEqual(ps.cpv_version('cat/pkg-1.0-r1'), '1.0-r1')

    def test_hyphen_in_name(self):
        self.assertEqual(ps.cpv_version('dev-python/python-dateutil-2.8.8'), '2.8.8')

    def test_empty(self):
        self.assertIsNone(ps.cpv_version(''))
        self.assertIsNone(ps.cpv_version(None))

    def test_without_version_falls_back_to_cpv(self):
        self.assertEqual(ps.cpv_version('cat/pkg'), 'cat/pkg')


class TestBuildReport(unittest.TestCase):
    def report_keys(self, report):
        self.assertEqual(
            sorted(report.keys()),
            sorted(['matches', 'installed', 'version', 'built_use', 'use_drift',
                    'keyword_expected', 'installed_keywords', 'drift', 'msg']),
        )

    def test_present_installed_no_drift(self):
        report = ps.build_report(
            'net-misc/aria2', 'present', True, version='1.36.0',
            built_use='ssl xmlrpc',
            use_drift_result=ps.use_drift('ssl xmlrpc', ['xmlrpc'], []),
            keyword_expected='amd64', installed_keywords='amd64 ~arm64',
        )
        self.assertTrue(report['matches'])
        self.assertEqual(report['drift'], [])
        self.assertIn('соответствует', report['msg'])
        self.report_keys(report)

    def test_present_not_installed(self):
        report = ps.build_report('net-misc/aria2', 'present', False)
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('не установлен', report['drift'][0])
        self.assertFalse(report['installed'])
        self.assertIsNone(report['version'])
        self.assertEqual(report['use_drift'], {'missing_enabled': [],
                                               'present_disabled': []})
        self.assertEqual(report['installed_keywords'], [])

    def test_present_use_drift_missing_enabled(self):
        report = ps.build_report(
            'a/b', 'present', True, version='1.0', built_use='ssl',
            use_drift_result=ps.use_drift('ssl', ['ssl', 'xmlrpc'], []),
            keyword_expected='amd64', installed_keywords='amd64',
        )
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('xmlrpc', report['drift'][0])
        self.assertEqual(report['use_drift']['missing_enabled'], ['xmlrpc'])

    def test_present_use_drift_present_disabled(self):
        report = ps.build_report(
            'a/b', 'present', True, version='1.0', built_use='ssl gtk',
            use_drift_result=ps.use_drift('ssl gtk', [], ['gtk']),
            keyword_expected='amd64', installed_keywords='amd64',
        )
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('gtk', report['drift'][0])
        self.assertEqual(report['use_drift']['present_disabled'], ['gtk'])

    def test_present_keyword_drift(self):
        report = ps.build_report(
            'a/b', 'present', True, version='1.0', built_use='ssl',
            keyword_expected='~amd64', installed_keywords='amd64',
        )
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('~amd64', report['drift'][0])
        self.assertEqual(report['installed_keywords'], ['amd64'])

    def test_present_all_drifts_aggregated(self):
        report = ps.build_report(
            'a/b', 'present', True, version='1.0', built_use='ssl gtk',
            use_drift_result=ps.use_drift('ssl gtk', ['ssl', 'xmlrpc'], ['gtk']),
            keyword_expected='~amd64', installed_keywords='amd64',
        )
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 3)
        self.assertIn('drift', report['msg'])

    def test_absent_not_installed_matches(self):
        report = ps.build_report('app-portage/layman', 'absent', False)
        self.assertTrue(report['matches'])
        self.assertEqual(report['drift'], [])
        self.assertIn('не установлен', report['msg'])

    def test_absent_installed_is_drift(self):
        report = ps.build_report('app-portage/layman', 'absent', True,
                                 version='2.6.0')
        self.assertFalse(report['matches'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('должен отсутствовать', report['drift'][0])
        self.assertIn('2.6.0', report['drift'][0])

    def test_absent_ignores_use_and_keyword(self):
        # для absent USE/keyword не учитываются — только установленность
        report = ps.build_report(
            'a/b', 'absent', False,
            use_drift_result={'missing_enabled': ['x'], 'present_disabled': ['y']},
            keyword_expected='~amd64', installed_keywords='',
        )
        self.assertTrue(report['matches'])

    def test_keyword_expected_none_skips_keyword_check(self):
        report = ps.build_report('a/b', 'present', True, version='1.0',
                                 built_use='', keyword_expected=None,
                                 installed_keywords='')
        self.assertTrue(report['matches'])


# ---------------------------------------------------------------------------
# Поток модуля на mock-vartree (без реального portage и записи на диск)
# ---------------------------------------------------------------------------

class FakeVardb:
    """Мок portage vardbapi; записывает все вызовы (для проверки read-only)."""

    def __init__(self, matches=None, aux=None):
        self.matches = matches or {}
        self.aux = aux or {}
        self.calls = []

    def match(self, atom):
        self.calls.append(('match', atom))
        cpv = self.matches.get(atom)
        return [cpv] if cpv else []

    def aux_get(self, cpv, keys):
        self.calls.append(('aux_get', cpv, tuple(keys)))
        return self.aux.get(cpv, ('', ''))


@contextlib.contextmanager
def fake_portage(vdb):
    """Подменяет portage.dbapi.vartree в sys.modules на mock с данным vdb."""
    portage = types.ModuleType('portage')
    dbapi = types.ModuleType('portage.dbapi')
    vartree_mod = types.ModuleType('portage.dbapi.vartree')
    vartree_mod.vardbapi = lambda: vdb
    dbapi.vartree = vartree_mod
    portage.dbapi = dbapi
    names = ('portage', 'portage.dbapi', 'portage.dbapi.vartree')
    saved = {name: sys.modules.get(name) for name in names}
    sys.modules['portage'] = portage
    sys.modules['portage.dbapi'] = dbapi
    sys.modules['portage.dbapi.vartree'] = vartree_mod
    try:
        yield
    finally:
        for name, value in saved.items():
            if value is None:
                sys.modules.pop(name, None)
            else:
                sys.modules[name] = value


def base_params(**overrides):
    params = {
        'name': 'net-misc/aria2',
        'state': 'present',
        'use_enabled': [],
        'use_disabled': [],
        'unstable': False,
        'x86_as_amd64': False,
        'check_keyword': True,
    }
    params.update(overrides)
    return params


def run_flow(params, vdb, check_mode=False, arch='amd64', inject=True):
    """Прогоняет portage_state.run_module на fake AnsibleModule и mock-vartree.

    host_arch детерминированно фиксируется через arch. Возвращает
    (report|None, fail|None, captured_module).
    """
    result = {}

    class FakeModule:
        def __init__(self, argument_spec=None, supports_check_mode=False):
            self.argument_spec = argument_spec
            self.supports_check_mode = supports_check_mode
            self.check_mode = check_mode
            self.params = dict(params)
            result['module'] = self

        def exit_json(self, **kwargs):
            result['exit'] = kwargs

        def fail_json(self, **kwargs):
            result['fail'] = kwargs
            raise SystemExit(1)

    original_module = ps.AnsibleModule
    original_arch = ps.host_arch
    ps.AnsibleModule = FakeModule
    ps.host_arch = lambda machine=None: arch
    try:
        if inject:
            with fake_portage(vdb):
                _call_run_module(result)
        else:
            _call_run_module(result)
    finally:
        ps.AnsibleModule = original_module
        ps.host_arch = original_arch
    return result.get('exit'), result.get('fail'), result.get('module')


def _call_run_module(result):
    try:
        ps.run_module()
    except SystemExit:
        pass


class TestModuleFlow(unittest.TestCase):
    def test_matches(self):
        vdb = FakeVardb(
            {'net-misc/aria2': 'net-misc/aria2-1.36.0'},
            {'net-misc/aria2-1.36.0': ('ssl xmlrpc', 'amd64 ~arm64')},
        )
        report, fail, _ = run_flow(base_params(use_enabled=['xmlrpc']), vdb)
        self.assertIsNone(fail)
        self.assertTrue(report['matches'])
        self.assertTrue(report['installed'])
        self.assertEqual(report['version'], '1.36.0')
        self.assertEqual(report['built_use'], 'ssl xmlrpc')
        self.assertEqual(report['keyword_expected'], 'amd64')
        self.assertEqual(report['installed_keywords'], ['amd64', '~arm64'])
        self.assertEqual(report['use_drift'],
                         {'missing_enabled': [], 'present_disabled': []})
        self.assertEqual(report['drift'], [])
        self.assertFalse(report['changed'])

    def test_not_installed_present(self):
        report, fail, _ = run_flow(base_params(), FakeVardb({}, {}))
        self.assertIsNone(fail)
        self.assertFalse(report['matches'])
        self.assertFalse(report['installed'])
        self.assertIsNone(report['version'])
        self.assertEqual(len(report['drift']), 1)
        self.assertIn('не установлен', report['drift'][0])

    def test_use_drift(self):
        vdb = FakeVardb({'a/b': 'a/b-1.0'}, {'a/b-1.0': ('ssl gtk', 'amd64')})
        report, _, _ = run_flow(
            base_params(name='a/b', use_enabled=['ssl', 'xmlrpc'],
                        use_disabled=['gtk']), vdb)
        self.assertFalse(report['matches'])
        self.assertEqual(report['use_drift'],
                         {'missing_enabled': ['xmlrpc'],
                          'present_disabled': ['gtk']})
        self.assertEqual(len(report['drift']), 2)

    def test_keyword_drift(self):
        vdb = FakeVardb({'a/b': 'a/b-1.0'}, {'a/b-1.0': ('ssl', 'amd64')})
        report, _, _ = run_flow(base_params(name='a/b', unstable=True), vdb)
        self.assertFalse(report['matches'])
        self.assertEqual(report['keyword_expected'], '~amd64')
        self.assertTrue(any('~amd64' in d for d in report['drift']))

    def test_keyword_ok_when_unstable_installed(self):
        vdb = FakeVardb({'a/b': 'a/b-1.0'},
                        {'a/b-1.0': ('ssl', 'amd64 ~amd64')})
        report, _, _ = run_flow(base_params(name='a/b', unstable=True), vdb)
        self.assertTrue(report['matches'])

    def test_absent_but_installed(self):
        vdb = FakeVardb({'app-portage/layman': 'app-portage/layman-2.6.0'},
                        {'app-portage/layman-2.6.0': ('', 'amd64')})
        report, _, _ = run_flow(
            base_params(name='app-portage/layman', state='absent'), vdb)
        self.assertFalse(report['matches'])
        self.assertTrue(report['installed'])
        self.assertEqual(report['version'], '2.6.0')
        self.assertTrue(any('должен отсутствовать' in d
                            for d in report['drift']))

    def test_absent_not_installed(self):
        report, _, _ = run_flow(base_params(state='absent'), FakeVardb({}, {}))
        self.assertTrue(report['matches'])
        self.assertEqual(report['drift'], [])

    def test_readonly_only_match_and_aux_get(self):
        # read-only: из vdb только чтение (match/aux_get), никаких записей
        vdb = FakeVardb({'a/b': 'a/b-1.0'}, {'a/b-1.0': ('ssl', 'amd64')})
        report, _, _ = run_flow(base_params(name='a/b'), vdb)
        self.assertEqual([c[0] for c in vdb.calls], ['match', 'aux_get'])
        self.assertFalse(report['changed'])
        vdb_absent = FakeVardb({}, {})
        run_flow(base_params(state='absent'), vdb_absent)
        self.assertEqual([c[0] for c in vdb_absent.calls], ['match'])

    def test_check_mode_declared_and_same_verdict(self):
        params = base_params(name='a/b', use_enabled=['xmlrpc'])
        matches = {'a/b': 'a/b-1.0'}
        aux = {'a/b-1.0': ('ssl', 'amd64')}
        report_check, _, module = run_flow(params, FakeVardb(matches, aux),
                                           check_mode=True)
        report_apply, _, _ = run_flow(params, FakeVardb(matches, aux),
                                      check_mode=False)
        self.assertTrue(module.supports_check_mode)
        self.assertFalse(report_check['matches'])
        self.assertEqual(report_check, report_apply)

    def test_check_keyword_false_skips_keyword_check(self):
        # live-ebuild (KEYWORDS=""): check_keyword=False — сверка keyword
        # не выполняется, keyword_expected=null, drift по keyword не формируется
        vdb = FakeVardb(
            {'=app-admin/mcp-gentoo-9999': 'app-admin/mcp-gentoo-9999'},
            {'app-admin/mcp-gentoo-9999': ('usb smartctl btrfs', '')},
        )
        report, fail, _ = run_flow(
            base_params(name='=app-admin/mcp-gentoo-9999',
                        check_keyword=False,
                        use_enabled=['usb', 'smartctl', 'btrfs']), vdb)
        self.assertIsNone(fail)
        self.assertTrue(report['matches'])
        self.assertIsNone(report['keyword_expected'])
        self.assertEqual(report['installed_keywords'], [])
        self.assertEqual(report['drift'], [])

    def test_check_keyword_default_checks_keyword(self):
        # default (check_keyword=True): поведение как раньше — keyword
        # сверяется; тот же live-ebuild с пустыми keywords даёт drift
        vdb = FakeVardb(
            {'=app-admin/mcp-gentoo-9999': 'app-admin/mcp-gentoo-9999'},
            {'app-admin/mcp-gentoo-9999': ('usb smartctl btrfs', '')},
        )
        report, _, _ = run_flow(
            base_params(name='=app-admin/mcp-gentoo-9999',
                        use_enabled=['usb', 'smartctl', 'btrfs']), vdb)
        self.assertFalse(report['matches'])
        self.assertEqual(report['keyword_expected'], 'amd64')
        self.assertTrue(any('keyword' in d for d in report['drift']))

    def test_invalid_name_fails(self):
        report, fail, _ = run_flow(base_params(name='aria2'), FakeVardb({}, {}))
        self.assertIsNone(report)
        self.assertIsNotNone(fail)
        self.assertIn('category/package', fail['msg'])

    def test_missing_portage_import_guard(self):
        # guard импорта: при отсутствии portage — понятная ошибка, не traceback
        saved = sys.modules.get('portage')
        sys.modules['portage'] = None  # импорт portage -> ImportError
        try:
            report, fail, _ = run_flow(base_params(), FakeVardb({}, {}),
                                       inject=False)
        finally:
            if saved is None:
                sys.modules.pop('portage', None)
            else:
                sys.modules['portage'] = saved
        self.assertIsNone(report)
        self.assertIsNotNone(fail)
        self.assertIn('portage', fail['msg'])


if __name__ == '__main__':
    unittest.main()