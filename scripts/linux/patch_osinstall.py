#!/usr/bin/env python3
"""Disable the hardware-model check in a Mac OS X Install DVD's OSInstall.mpkg.

Usage: patch_osinstall.py MOUNTED_INSTALL_VOLUME

Some Snow Leopard install media (for example the 10.6.6 media this project was tested with)
refuse to install on models that are not on Apple's list. The check lives in the JavaScript
function hwbeInstallCheck() of the package's Distribution file. This script:
  1. extracts System/Installation/Packages/OSInstall.mpkg (a flat 'xar' package) with bsdtar,
  2. inserts "return true;" as the first statement of hwbeInstallCheck(),
  3. re-creates the xar archive and replaces the file on the (writable) mounted volume.
The original is kept next to it as OSInstall.mpkg.orig-dv5.

Nothing is changed if the function is not found (media without that check) or if the
patch is already present. The script only touches the user's own copy of the media.
Requires: bsdtar (libarchive) with xar support.
"""
import os
import shutil
import subprocess
import sys
import tempfile

MARK = b'// dv5: model check disabled'
FUNC = b'function hwbeInstallCheck() {\n'


def main(volume):
    pkg = os.path.join(volume, 'System', 'Installation', 'Packages', 'OSInstall.mpkg')
    if not os.path.isfile(pkg):
        sys.exit('OSInstall.mpkg not found: is this a Mac OS X install volume?')
    work = tempfile.mkdtemp(prefix='dv5-osinstall-')
    try:
        ex = os.path.join(work, 'x')
        os.mkdir(ex)
        subprocess.check_call(['bsdtar', '--no-xattrs', '--no-acls', '--no-fflags', '-xf', pkg, '-C', ex])
        dist = os.path.join(ex, 'Distribution')
        data = open(dist, 'rb').read()
        if MARK in data:
            print('OSInstall.mpkg is already patched; nothing to do.')
            return
        if data.count(FUNC) != 1:
            print('hwbeInstallCheck() not found exactly once in Distribution (%d): this media has no '
                  'model check this script knows about; leaving OSInstall.mpkg unchanged.' % data.count(FUNC))
            return
        data = data.replace(FUNC, FUNC + b'    return true; ' + MARK + b'\n')
        open(dist, 'wb').write(data)
        entries = sorted(os.listdir(ex))
        out = os.path.join(work, 'OSInstall.mpkg')
        subprocess.check_call(['bsdtar', '--format', 'xar', '--uid', '0', '--gid', '0',
                               '--uname', 'root', '--gname', 'wheel', '-cf', out, '-C', ex] + entries)
        # verify: the new archive extracts and contains the patched Distribution
        chk = subprocess.check_output(['bsdtar', '-xOf', out, 'Distribution'])
        if MARK not in chk:
            sys.exit('Verification of the re-packed OSInstall.mpkg failed; nothing was changed.')
        backup = pkg + '.orig-dv5'
        if not os.path.exists(backup):
            shutil.copyfile(pkg, backup)
        with open(out, 'rb') as src, open(pkg, 'r+b') as dst:
            dst.truncate(0)
            shutil.copyfileobj(src, dst)
        print('OSInstall.mpkg patched (%d bytes); original saved as %s' % (os.path.getsize(pkg), backup))
    finally:
        shutil.rmtree(work, ignore_errors=True)


if __name__ == '__main__':
    if len(sys.argv) != 2:
        sys.exit(__doc__)
    main(sys.argv[1])
