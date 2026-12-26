#!/usr/bin/env python3
"""Tests for scripts/linux/make_pkg.py. No root needed; writes only to a temporary folder.
Needs bsdtar (libarchive) to cross-check the archives with an independent reader."""
import gzip
import io
import os
import subprocess
import sys
import tempfile
import unittest

ROOT = os.path.dirname(os.path.dirname(os.path.abspath(__file__)))
sys.path.insert(0, os.path.join(ROOT, 'tools'))
import flatpkg  # noqa: E402

MAKE_PKG = os.path.join(ROOT, 'scripts', 'linux', 'make_pkg.py')
SCRIPT = os.path.join(ROOT, 'scripts', 'installer', 'onepass-postinstall.sh')


def read(path):
    with open(path, 'rb') as f:
        return f.read()


def bsdtar(args, data=None):
    return subprocess.run(['bsdtar'] + args, input=data, stdout=subprocess.PIPE, check=True).stdout


class MakePkg(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.tmp = tempfile.TemporaryDirectory()
        cls.pkgs = []
        for i, source in enumerate((SCRIPT, os.path.join(cls.tmp.name, 'copy.sh'))):
            if i:  # same content, other name and time stamp
                with open(source, 'wb') as f:
                    f.write(read(SCRIPT))
                os.utime(source, (1, 1))
            out = os.path.join(cls.tmp.name, '%d.pkg' % i)
            subprocess.check_call([sys.executable, '-I', MAKE_PKG, out, source],
                                  env=dict(os.environ, PYTHONHASHSEED=str(i)))
            cls.pkgs.append(out)

    @classmethod
    def tearDownClass(cls):
        cls.tmp.cleanup()

    def test_deterministic(self):
        self.assertEqual(read(self.pkgs[0]), read(self.pkgs[1]))

    def test_structure_and_checksums(self):
        members = flatpkg.read_xar(read(self.pkgs[0]))
        self.assertEqual(sorted(members), ['PackageInfo', 'Scripts'])
        self.assertIn(b'identifier="org.osx-snow-leopard-on-hp-dv5.onepass"', members['PackageInfo'])
        self.assertIn(b'auth="root"', members['PackageInfo'])
        self.assertEqual(flatpkg.postinstall_of(read(self.pkgs[0])), (0o100755, read(SCRIPT)))

    def test_damage_is_detected(self):
        data = bytearray(read(self.pkgs[0]))
        data[-1] ^= 1
        with self.assertRaises(ValueError):
            flatpkg.read_xar(bytes(data))

    def test_bsdtar_reads_it(self):
        self.assertEqual(sorted(bsdtar(['-tf', self.pkgs[0]]).split()), [b'PackageInfo', b'Scripts'])
        scripts = bsdtar(['-xOf', self.pkgs[0], 'Scripts'])
        listing = bsdtar(['-tvf', '-'], scripts).decode().splitlines()
        modes = dict((line.split()[-1], line.split()[0]) for line in listing)
        self.assertEqual(modes['./postinstall'], '-rwxr-xr-x')
        self.assertEqual(bsdtar(['-xOf', '-', './postinstall'], scripts), read(SCRIPT))

    def test_component(self):
        source = os.path.join(self.tmp.name, 'combo')
        files = {'Bom': b'bom' * 100, 'PackageInfo': b'<pkg-info/>', 'Payload': gzip.compress(b'payload' * 100)}
        os.makedirs(os.path.join(source, 'Part.pkg'))
        for name, data in files.items():
            with open(os.path.join(source, 'Part.pkg', name), 'wb') as f:
                f.write(data)
        combo = os.path.join(self.tmp.name, 'combo.pkg')
        bsdtar(['--format', 'xar', '-cf', combo, '-C', source, 'Part.pkg'])
        outputs = []
        for name in ('a.pkg', 'b.pkg'):
            out = os.path.join(self.tmp.name, name)
            subprocess.check_call([sys.executable, '-I', MAKE_PKG, '--component', out, combo, 'Part.pkg'])
            outputs.append(read(out))
        self.assertEqual(outputs[0], outputs[1])
        self.assertEqual(flatpkg.read_xar(outputs[0]), files)
        for name, data in files.items():
            self.assertEqual(bsdtar(['-xOf', out, name]), data)


if __name__ == '__main__':
    unittest.main()
