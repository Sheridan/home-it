#!/usr/bin/env python3
# -*- coding: utf-8 -*-
r"""
Нормализация kernel .config для roles/kernel/defconfig/<host>.config
(openspec change kernel-update-automation, задача 3.1, design D3).

Правила нормализации:
  - volatile-символы исключаются (меняются при каждой сборке и не несут
    смысловой информации; см. VOLATILE_SYMBOLS);
  - CRLF/CR -> LF, хвостовые пробелы убраны, пустые строки удалены,
    файл завершается ровно одним \n;
  - форма отрицания приводится к канонической: CONFIG_X=n -> "# CONFIG_X is not set";
  - порядок строк СОХРАНЯЕТСЯ: вход (вывод make/olddefconfig с живого хоста)
    уже отсортирован по Kconfig — это и есть «сортировка Kconfig»;
    alphabetic-сортировка здесь вредна: она ломает группировку символов
    и даёт шум в диффах при каждой перегенерации olddefconfig;
  - дубли объявлений одного символа запрещены (падение с внятным отчётом):
    в выводе make дублей не бывает, значит дубли = правка руками = дрейф.

Идемпотентно: normalize(normalize(x)) == normalize(x)
(проверка задачи 3.1: два прогона -> идентичный вывод).

Использование:
    tools/normalize-kernel-config.py <input.config>           # в stdout
    tools/normalize-kernel-config.py <input.config> -o <out>  # в файл
    cat .config | tools/normalize-kernel-config.py -           # stdin -> stdout

Коды возврата: 0 — успех; 2 — ошибка нормализации (дубли/мусорный ввод).
"""
import argparse
import re
import sys

# Volatile-символы: меняются при каждой сборке, в git не храним.
# Пополняется по находкам (критерий: значение не несит конфигурации хоста).
VOLATILE_SYMBOLS = frozenset({
    'CONFIG_BUILD_SALT',
})

ASSIGN_RE = re.compile(r'^(CONFIG_[A-Z0-9_]+)=(.*)$')
NOT_SET_RE = re.compile(r'^# (CONFIG_[A-Z0-9_]+) is not set$')


def normalize(text, errors):
    """text: str (сырой .config) -> str (нормализованный).

    Проблемные места добавляются в список errors (сообщения без содержимого
    значений — только имя символа и номер строки).
    """
    out = []
    seen = {}  # symbol -> lineno первого объявления
    for lineno, raw in enumerate(text.splitlines(), 1):
        line = raw.strip('\r').rstrip()
        if not line:
            continue
        m = ASSIGN_RE.match(line)
        if m:
            symbol, value = m.group(1), m.group(2)
            if symbol in VOLATILE_SYMBOLS:
                continue
            if symbol in seen:
                errors.append(
                    f'строка {lineno}: дубль символа {symbol} '
                    f'(первое объявление — строка {seen[symbol]})')
                continue
            seen[symbol] = lineno
            if value == 'n':
                # каноническая форма отрицания — как в выводе make
                out.append(f'# {symbol} is not set')
            else:
                out.append(line)
            continue
        m = NOT_SET_RE.match(line)
        if m:
            symbol = m.group(1)
            if symbol in VOLATILE_SYMBOLS:
                continue
            if symbol in seen:
                errors.append(
                    f'строка {lineno}: дубль символа {symbol} '
                    f'(первое объявление — строка {seen[symbol]})')
                continue
            seen[symbol] = lineno
            out.append(line)
            continue
        # Прочие строки — комментарии-заголовки (# ...), их храним как есть.
        out.append(line)
    return '\n'.join(out) + '\n' if out else ''


def read_input(path):
    if path == '-':
        return sys.stdin.read()
    with open(path, encoding='utf-8', errors='replace') as f:
        return f.read()


def main(argv=None):
    ap = argparse.ArgumentParser(description=__doc__.splitlines()[1])
    ap.add_argument('input', help='путь к .config либо "-" (stdin)')
    ap.add_argument('-o', '--output', help='файл вывода (по умолчанию stdout)')
    args = ap.parse_args(argv)

    try:
        text = read_input(args.input)
    except OSError as e:
        print(f'ошибка чтения {args.input}: {e}', file=sys.stderr)
        return 2

    errors = []
    result = normalize(text, errors)
    if errors:
        for msg in errors:
            print(f'нормализация: {msg}', file=sys.stderr)
        print('нормализация прервана: исправьте вход (дубли символов).',
              file=sys.stderr)
        return 2

    if args.output:
        with open(args.output, 'w', encoding='utf-8', newline='\n') as f:
            f.write(result)
    else:
        sys.stdout.write(result)
    return 0


if __name__ == '__main__':
    sys.exit(main())