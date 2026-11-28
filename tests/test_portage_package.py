# -*- coding: utf-8 -*-
r"""
Unit-тесты модуля library/portage_package.py (openspec change portage-package-module).

Проверяются чистые функции генерации строк (дельта USE, keyword, regexp, путь лога),
текстовые операции с файлами package.use/accept_keywords и helper-функции логов.

Тесты:
    python3 -m unittest tests.test_portage_package -v
"""
import importlib.util
import os
import re
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
MODULE_PATH = os.path.join(REPO_ROOT, 'library', 'portage_package.py')

_spec = importlib.util.spec_from_file_location('portage_package', MODULE_PATH)
pp = importlib.util.module_from_spec(_spec)
_spec.loader.exec_module(pp)


class TestUseDelta(unittest.TestCase):
    def test_enabled_redundant_dropped(self):
        self.assertEqual(pp.use_delta(['ssl'], [], {'ssl'}), ([], []))

    def test_enabled_not_global_kept(self):
        self.assertEqual(pp.use_delta(['xmlrpc'], [], {'ssl'}), ([], ['xmlrpc']))

    def test_disabled_global_kept(self):
        self.assertEqual(pp.use_delta([], ['fuse'], {'fuse', 'ssl'}), (['fuse'], []))

    def test_disabled_not_global_dropped(self):
        self.assertEqual(pp.use_delta([], ['gtk'], {'ssl'}), ([], []))

    def test_mixed_order_preserved(self):
        self.assertEqual(
            pp.use_delta(['a', 'b', 'c'], ['x', 'y'], {'b', 'x'}),
            (['x'], ['a', 'c']),
        )

    def test_empty_inputs(self):
        self.assertEqual(pp.use_delta([], [], {'ssl'}), ([], []))
        self.assertEqual(pp.use_delta(None, None, None), ([], []))


class TestUseLine(unittest.TestCase):
    def test_both(self):
        self.assertEqual(pp.use_line('app-arch/hdf5', ['c', 'd'], ['a', 'b']),
                         'app-arch/hdf5 -a -b c d')

    def test_enabled_only(self):
        self.assertEqual(pp.use_line('net-misc/aria2', ['xmlrpc'], []),
                         'net-misc/aria2 xmlrpc')

    def test_disabled_only(self):
        self.assertEqual(pp.use_line('app-emulation/ceph', [], ['fuse']),
                         'app-emulation/ceph -fuse')

    def test_name_only(self):
        self.assertEqual(pp.use_line('sys-apps/foo', [], []), 'sys-apps/foo')


class TestKeywordLine(unittest.TestCase):
    def test_unstable_amd64(self):
        self.assertEqual(pp.keyword_line('a/b', True, False, 'amd64'), 'a/b ~amd64')

    def test_unstable_x86(self):
        self.assertEqual(pp.keyword_line('a/b', True, False, 'x86'), 'a/b ~x86')

    def test_unstable_x86_as_amd64(self):
        self.assertEqual(pp.keyword_line('a/b', True, True, 'x86'), 'a/b ~amd64')

    def test_x86_as_amd64_without_unstable(self):
        self.assertEqual(pp.keyword_line('a/b', False, True, 'x86'), 'a/b amd64')

    def test_amd64_host_ignores_x86_as_amd64(self):
        self.assertIsNone(pp.keyword_line('a/b', False, True, 'amd64'))

    def test_plain(self):
        self.assertIsNone(pp.keyword_line('a/b', False, False, 'amd64'))


class TestHelpers(unittest.TestCase):
    def test_atom_log_path(self):
        self.assertEqual(
            pp.atom_log_path('app-misc/aria2', '/logs'), '/logs/app-misc_aria2.log',
        )

    def test_match_regexp_literal_name(self):
        regexp = pp.match_regexp('dev-libs/libstdc++')
        self.assertTrue(re.match(regexp, 'dev-libs/libstdc++ foo bar'))
        self.assertFalse(re.match(regexp, 'dev-libs/libstdcXX foo'))
        self.assertFalse(re.match(regexp, 'dev-libs/libstdc++foo'))

    def test_host_arch(self):
        self.assertEqual(pp.host_arch('x86_64'), 'amd64')
        self.assertEqual(pp.host_arch('i686'), 'x86')

    def test_parse_emerged_output(self):
        out = ('These are the packages that would be merged:\n'
               '[ebuild  N     ] dev-libs/foo-1.0::gentoo  USE="a"\n')
        self.assertTrue(pp.parse_emerged_output(out, check_mode=True))
        self.assertFalse(pp.parse_emerged_output(out, check_mode=False))
        real = ('>>> Emerging (1 of 2) dev-libs/foo-1.0::gentoo\n'
                '>>> Installing (1 of 2)\n')
        self.assertTrue(pp.parse_emerged_output(real))
        self.assertFalse(pp.parse_emerged_output('Everything up to date\n'))


class TestEnsureAtomInText(unittest.TestCase):
    def test_create(self):
        self.assertEqual(pp.ensure_atom_in_text('', 'a/b x', pp.match_regexp('a/b')),
                         'a/b x\n')

    def test_replace_first_and_drop_duplicates(self):
        text = 'c/d old\na/b one\nother line\na/b two\n'
        new = pp.ensure_atom_in_text(text, 'a/b new', pp.match_regexp('a/b'))
        self.assertEqual(new, 'c/d old\na/b new\nother line\n')

    def test_idempotent(self):
        once = pp.ensure_atom_in_text('', 'a/b x', pp.match_regexp('a/b'))
        twice = pp.ensure_atom_in_text(once, 'a/b x', pp.match_regexp('a/b'))
        self.assertEqual(once, twice)

    def test_append_keeps_missing_trailing_newline(self):
        new = pp.ensure_atom_in_text('a/b x', 'c/d y', pp.match_regexp('c/d'))
        self.assertEqual(new, 'a/b x\nc/d y')

    def test_other_atoms_untouched(self):
        text = 'a/bc x\na/bxyz y\n'
        self.assertEqual(pp.ensure_atom_in_text(text, 'a/b z', pp.match_regexp('a/b')),
                         'a/bc x\na/bxyz y\na/b z\n')


class TestRemoveAtomsFromText(unittest.TestCase):
    def test_remove_matches(self):
        text = 'c/d old\na/b one\na/b two\n'
        self.assertEqual(pp.remove_atoms_from_text(text, pp.match_regexp('a/b')),
                         'c/d old\n')

    def test_no_match_unchanged(self):
        text = 'c/d old\n'
        self.assertEqual(pp.remove_atoms_from_text(text, pp.match_regexp('a/b')), text)

    def test_empty_text(self):
        self.assertEqual(pp.remove_atoms_from_text('', pp.match_regexp('a/b')), '')


class FsTestCase(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.tmp = self._tmp.name
        self.addCleanup(self._tmp.cleanup)

    def path(self, *parts):
        return os.path.join(self.tmp, *parts)


class TestEnsureDir(FsTestCase):
    def test_creates_and_idempotent(self):
        target = self.path('package.use')
        self.assertTrue(pp.ensure_dir(target, None, -1))
        self.assertTrue(os.path.isdir(target))
        self.assertFalse(pp.ensure_dir(target, None, -1))

    def test_check_mode_no_create(self):
        target = self.path('nope')
        self.assertTrue(pp.ensure_dir(target, None, -1, check_mode=True))
        self.assertFalse(os.path.exists(target))


class TestAtomLineFs(FsTestCase):
    def test_create_file_mode_0644(self):
        target = self.path('net-misc')
        regexp = pp.match_regexp('net-misc/aria2')
        self.assertTrue(pp.ensure_atom_line(target, 'net-misc/aria2 xmlrpc', regexp, None))
        self.assertEqual(oct(os.stat(target).st_mode & 0o777), '0o644')
        with open(target) as f:
            self.assertEqual(f.read(), 'net-misc/aria2 xmlrpc\n')
        self.assertFalse(pp.ensure_atom_line(target, 'net-misc/aria2 xmlrpc', regexp, None))

    def test_check_mode_reports_without_write(self):
        target = self.path('cat')
        self.assertTrue(pp.ensure_atom_line(target, 'cat/pkg x', pp.match_regexp('cat/pkg'),
                                            None, check_mode=True))
        self.assertFalse(os.path.exists(target))

    def test_remove_noop_cases(self):
        missing = self.path('missing')
        self.assertFalse(pp.remove_atom_lines(missing, pp.match_regexp('a/b'), None))
        other = self.path('other')
        with open(other, 'w') as f:
            f.write('c/d x\n')
        self.assertFalse(pp.remove_atom_lines(other, pp.match_regexp('a/b'), None))

    def test_remove_leaves_other_atoms(self):
        target = self.path('app-misc')
        with open(target, 'w') as f:
            f.write('app-misc/one 1\napp-misc/two 2\n')
        self.assertTrue(pp.remove_atom_lines(target, pp.match_regexp('app-misc/one'), None))
        with open(target) as f:
            self.assertEqual(f.read(), 'app-misc/two 2\n')
        self.assertFalse(pp.remove_atom_lines(target, pp.match_regexp('app-misc/one'), None))

    def test_diffs_recorded(self):
        diffs = []
        target = self.path('diff')
        pp.ensure_atom_line(target, 'a/b x', pp.match_regexp('a/b'), None, diffs=diffs)
        self.assertEqual(len(diffs), 1)
        self.assertEqual(diffs[0]['before'], '')
        self.assertEqual(diffs[0]['after'], 'a/b x\n')


class TestLogs(FsTestCase):
    def test_write_and_clean(self):
        log_dir = self.path('logs')
        path = pp.write_atom_log('app-misc/aria2', 'OUT', 'ERR', log_dir=log_dir)
        self.assertEqual(path, self.path('logs', 'app-misc_aria2.log'))
        with open(path) as f:
            content = f.read()
        self.assertIn('OUT', content)
        self.assertIn('ERR', content)
        self.assertTrue(pp.clean_atom_log('app-misc/aria2', log_dir=log_dir))
        self.assertFalse(os.path.exists(path))
        self.assertFalse(pp.clean_atom_log('app-misc/aria2', log_dir=log_dir))

    def test_overwrite_on_new_failure(self):
        log_dir = self.path('logs')
        pp.write_atom_log('a/b', 'old-out', 'old-err', log_dir=log_dir)
        pp.write_atom_log('a/b', 'new-out', 'new-err', log_dir=log_dir)
        with open(pp.atom_log_path('a/b', log_dir)) as f:
            content = f.read()
        self.assertNotIn('old-out', content)
        self.assertIn('new-out', content)


if __name__ == '__main__':
    unittest.main()
