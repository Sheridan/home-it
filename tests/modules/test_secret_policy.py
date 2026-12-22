# -*- coding: utf-8 -*-
r"""
Проверка секрет-политики репозитория (openspec change add-vault-secret-safeguards).

Правила (спека secrets/vault-handling):
  1. vars/vault.yaml попадает в git только зашифрованным ansible-vault.
  2. Файлы пароля vault (.vault-password и аналоги) не отслеживаются git.
  3. Сообщения о нарушениях не содержат содержимого файлов и значений секретов.

Запуск проверки индекса:
    python3 -m tests.modules.test_secret_policy
Тесты:
    python3 -m unittest tests.modules.test_secret_policy -v
"""
import fnmatch
import os
import subprocess
import sys
import tempfile
import unittest

REPO_ROOT = os.path.dirname(os.path.dirname(os.path.dirname(os.path.abspath(__file__))))

VAULT_PATH = 'vars/vault.yaml'
VAULT_MAGIC = '$ANSIBLE_VAULT'

PASSWORD_PATTERNS = (
    '.vault-password',
    '.vault-password.*',
    '*vault-password*',
)


def _git(repo_dir, *args):
    return subprocess.run(
        ('git',) + tuple(args),
        cwd=repo_dir,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
    )


def _git_text(repo_dir, *args):
    res = _git(repo_dir, *args)
    if res.returncode != 0:
        raise RuntimeError(res.stderr.decode('utf-8', 'replace').strip())
    return res.stdout.decode('utf-8', 'surrogateescape')


def is_password_file(path):
    return any(fnmatch.fnmatch(path, pat) for pat in PASSWORD_PATTERNS)


def check_index(repo_dir):
    """Возвращает список строк-нарушений для индекса git; пусто — политика чиста."""
    violations = []

    tracked = _git_text(repo_dir, 'ls-files').splitlines()

    for path in tracked:
        if is_password_file(path):
            violations.append(
                '%s: файл пароля vault отслеживается git — '
                'он должен остаться локальным (см. .gitignore)' % path
            )

    if VAULT_PATH in tracked:
        res = _git(repo_dir, 'show', ':' + VAULT_PATH)
        if res.returncode != 0:
            violations.append(
                '%s: не удалось прочитать версию из индекса git' % VAULT_PATH
            )
        else:
            head = res.stdout[:len(VAULT_MAGIC)]
            if head.decode('ascii', 'replace') != VAULT_MAGIC:
                violations.append(
                    '%s: версия в индексе git не зашифрована ansible-vault '
                    '(нет маркера %s) — расшифрованный vault коммитить нельзя; '
                    'зашифруйте обратно: tools/encrypt-vault.sh'
                    % (VAULT_PATH, VAULT_MAGIC)
                )

    return violations


def _isolated_env():
    env = os.environ.copy()
    env['GIT_CONFIG_GLOBAL'] = os.devnull
    env['GIT_CONFIG_SYSTEM'] = os.devnull
    return env


def _run(repo_dir, *args, **kwargs):
    env = _isolated_env()
    env.update(kwargs.pop('extra_env', {}))
    res = subprocess.run(
        ('git', '-c', 'user.name=test', '-c', 'user.email=test@example.invalid',
         '-c', 'core.hooksPath=',) + tuple(args),
        cwd=repo_dir,
        stdout=subprocess.PIPE,
        stderr=subprocess.PIPE,
        env=env,
    )
    assert res.returncode == 0, res.stderr.decode('utf-8', 'replace')
    return res.stdout


def _write(path, content):
    os.makedirs(os.path.dirname(path) or '.', exist_ok=True)
    with open(path, 'w') as f:
        f.write(content)


ENCRYPTED_VAULT = VAULT_MAGIC + ';1.1;AES256\n646663393731336563383039356464333436\n'
DECRYPTED_VAULT = 'telegram_bot_token: s3cr3t-value-not-shown-in-reports\n'


class CheckIndexTests(unittest.TestCase):
    def setUp(self):
        self._tmp = tempfile.TemporaryDirectory()
        self.repo = self._tmp.name
        _run(self.repo, 'init', '-q')
        _write(os.path.join(self.repo, 'README.md'), 'demo\n')
        _run(self.repo, 'add', 'README.md')
        _run(self.repo, 'commit', '-q', '-m', 'init')

    def tearDown(self):
        self._tmp.cleanup()

    def _stage_vault(self, content):
        _write(os.path.join(self.repo, 'vars', 'vault.yaml'), content)
        _run(self.repo, 'add', 'vars/vault.yaml')

    def test_clean_repo_has_no_violations(self):
        self.assertEqual(check_index(REPO_ROOT), [])

    def test_clean_tmp_repo(self):
        self.assertEqual(check_index(self.repo), [])

    def test_encrypted_vault_passes(self):
        self._stage_vault(ENCRYPTED_VAULT)
        self.assertEqual(check_index(self.repo), [])

    def test_decrypted_vault_violates(self):
        self._stage_vault(DECRYPTED_VAULT)
        violations = check_index(self.repo)
        self.assertEqual(len(violations), 1)
        self.assertIn(VAULT_PATH, violations[0])

    def test_password_file_violates(self):
        _write(os.path.join(self.repo, '.vault-password'), 'hunter2\n')
        _run(self.repo, 'add', '-f', '.vault-password')
        violations = check_index(self.repo)
        self.assertEqual(len(violations), 1)
        self.assertIn('.vault-password', violations[0])

    def test_password_like_file_violates(self):
        _write(os.path.join(self.repo, 'ci-vault-password.txt'), 'x\n')
        _run(self.repo, 'add', 'ci-vault-password.txt')
        self.assertEqual(len(check_index(self.repo)), 1)

    def test_reports_do_not_leak_file_content(self):
        self._stage_vault(DECRYPTED_VAULT)
        _write(os.path.join(self.repo, '.vault-password'), 'hunter2\n')
        _run(self.repo, 'add', '-f', '.vault-password')
        report = '\n'.join(check_index(self.repo))
        self.assertNotIn('s3cr3t-value-not-shown-in-reports', report)
        self.assertNotIn('hunter2', report)


if __name__ == '__main__':
    if len(sys.argv) > 1:
        print('usage: python3 -m tests.modules.test_secret_policy', file=sys.stderr)
        sys.exit(2)
    try:
        root = subprocess.run(
            ('git', 'rev-parse', '--show-toplevel'),
            stdout=subprocess.PIPE, check=True,
        ).stdout.decode().strip()
        found = check_index(root)
    except (RuntimeError, subprocess.CalledProcessError) as exc:
        print('secret-policy: ошибка проверки: %s' % exc, file=sys.stderr)
        sys.exit(2)
    if found:
        print('secret-policy: нарушена политика секретов:', file=sys.stderr)
        for v in found:
            print('  - %s' % v, file=sys.stderr)
        sys.exit(1)
    sys.exit(0)
