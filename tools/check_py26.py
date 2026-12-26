#!/usr/bin/env python3
"""Heuristic Python 2.6 compatibility check for the scripts that run on Mac OS X 10.6.

Usage: check_py26.py FILE_OR_SHELL_SCRIPT...

Snow Leopard ships Python 2.6. This script is NOT a replacement for running the code on 2.6; it
  1. parses the source with lib2to3 (the Python 2 grammar), which catches syntax errors, and
  2. flags constructs that exist only in Python 2.7+ (dict/set comprehensions, set literals,
     auto-numbered '{}' in str.format, 'with a, b:', and a few 2.7-only library calls).
For .sh files, the Python code of every here-document ending in PY and of every run_python -c '...'
one-liner is checked.
Needs Python < 3.13 (lib2to3).
"""
import io
import re
import sys
import warnings

warnings.simplefilter('ignore')
try:
    from lib2to3 import pygram, pytree          # noqa: E402
    from lib2to3.pgen2 import driver, token, tokenize  # noqa: E402
except ImportError:
    sys.stderr.write('check_py26.py: lib2to3 is not available: run it with Python 3.12 or older\n')
    sys.exit(2)

BAD_TEXT = [
    (r'\.format\(', None),   # handled separately
    (r'\bos\.sync\b', 'os.sync() does not exist in 2.6'),
    (r'\bsubprocess\.check_output\b', 'subprocess.check_output() is 2.7+'),
    (r'\bimport\s+argparse\b', 'argparse is 2.7+'),
    (r'\bOrderedDict\b', 'OrderedDict is 2.7+'),
    (r'\bmemoryview\b', 'memoryview is 2.7+'),
    (r'\bassertRaises\([^)]*\)\s*as\b', 'assertRaises as context manager is 2.7+'),
]


def blocks(path):
    text = open(path, encoding='utf-8').read()
    if path.endswith('.py'):
        return [(path, text)]
    out = re.findall(r"<<'PY'\n(.*?)\nPY\n", text, re.S)
    found = [('%s [python block %d]' % (path, i + 1), b + '\n') for i, b in enumerate(out)]
    found += [('%s [python -c, line %d]' % (path, text.count('\n', 0, m.start()) + 1), m.group(1) + '\n')
              for m in re.finditer(r"\brun_python -c '([^']*)'", text)]
    return found


def check(name, src):
    problems = []
    try:
        driver.Driver(pygram.python_grammar, convert=pytree.convert).parse_string(src)
    except Exception as e:  # noqa: BLE001
        return ['syntax error: %s' % e]
    toks = list(tokenize.generate_tokens(io.StringIO(src).readline))
    for i, (tt, ts, start, _, line) in enumerate(toks):
        if tt == token.OP and ts == '{':
            # set literal / comprehension detection: scan to matching brace
            depth, j, has_colon, has_for = 0, i, False, False
            while j < len(toks):
                t2, s2 = toks[j][0], toks[j][1]
                if t2 == token.OP and s2 in '{[(':
                    depth += 1
                elif t2 == token.OP and s2 in '}])':
                    depth -= 1
                    if depth == 0:
                        break
                elif depth == 1 and t2 == token.OP and s2 == ':':
                    has_colon = True
                elif depth == 1 and t2 == token.NAME and s2 == 'for':
                    has_for = True
                j += 1
            inner = j - i > 1
            if has_for:
                problems.append('line %d: dict/set comprehension is 2.7+' % start[0])
            elif inner and not has_colon:
                problems.append('line %d: set literal is 2.7+' % start[0])
        if tt == token.STRING and re.search(r'\{\}', ts) and '.format' in line:
            problems.append('line %d: auto-numbered {} in str.format is 2.7+' % start[0])
    for pat, msg in BAD_TEXT:
        if msg is None:
            continue
        for m in re.finditer(pat, src):
            problems.append('line %d: %s' % (src.count('\n', 0, m.start()) + 1, msg))
    for i, (tt, ts, start, _, _) in enumerate(toks):
        if tt == token.NAME and ts == 'with':
            depth = 0
            for t2, s2, st2, _, _ in toks[i + 1:]:
                if t2 == token.OP and s2 in '([{':
                    depth += 1
                elif t2 == token.OP and s2 in ')]}':
                    depth -= 1
                elif t2 == token.OP and s2 == ':' and depth == 0:
                    break
                elif t2 == token.OP and s2 == ',' and depth == 0:
                    problems.append('line %d: several context managers in one with statement are 2.7+' % start[0])
                    break
    return problems


def main(paths):
    bad = 0
    for p in paths:
        for name, src in blocks(p):
            problems = check(name, src)
            print('%-60s %s' % (name, 'OK' if not problems else 'PROBLEMS'))
            for pr in problems:
                print('    ' + pr)
            bad += bool(problems)
    return 1 if bad else 0


if __name__ == '__main__':
    if len(sys.argv) < 2:
        sys.exit(__doc__)
    sys.exit(main(sys.argv[1:]))
