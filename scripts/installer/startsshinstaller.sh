#!/bin/bash
# startsshinstaller.sh (OPTIONAL, remote assistance): from the Snow Leopard installer Terminal (root)
# start a temporary sshd so that a helper can work on the laptop over the network.
# Everything lives in RAM and disappears at reboot. Root login with a public key only
# (DV5DATA/dv5-ssh/authorized_keys, which YOU must create), no password.
DATA=/Volumes/DV5DATA
TARGET="/Volumes/Macintosh HD"
# In the installer / and /tmp are read-only; /Volumes is a writable RAM disk
D=/Volumes/dv5ssh
export TMPDIR=/Volumes
mkdir -p $D && chmod 700 $D
pick() { # pick <relative path>: installer first, then the installed system
  if [ -x "/$1" ]; then echo "/$1"; elif [ -x "$TARGET/$1" ]; then echo "$TARGET/$1"; fi
}
SSHD=$(pick usr/sbin/sshd); KEYGEN=$(pick usr/bin/ssh-keygen)
[ -n "$SSHD" ] && [ -n "$KEYGEN" ] || { echo "ERROR: sshd/ssh-keygen found neither in the installer nor on Macintosh HD"; exit 1; }
export DYLD_FALLBACK_LIBRARY_PATH="$TARGET/usr/lib:/usr/lib"
export DYLD_FALLBACK_FRAMEWORK_PATH="$TARGET/System/Library/Frameworks:/System/Library/Frameworks"
echo "sshd: $SSHD"
[ -f $D/host_rsa ] || "$KEYGEN" -q -t rsa -b 2048 -N '' -f $D/host_rsa || { echo "ERROR: ssh-keygen failed"; exit 1; }
cp "$DATA/dv5-ssh/authorized_keys" $D/authorized_keys && chmod 600 $D/authorized_keys
cat > $D/sshd_config <<CFG
Port 22
Protocol 2
HostKey $D/host_rsa
PidFile $D/sshd.pid
PermitRootLogin yes
PubkeyAuthentication yes
AuthorizedKeysFile $D/authorized_keys
PasswordAuthentication no
ChallengeResponseAuthentication no
UsePAM no
UsePrivilegeSeparation no
StrictModes no
UseDNS no
CFG
# shellcheck disable=SC2046,SC2086
[ -f $D/sshd.pid ] && kill $(cat $D/sshd.pid) 2>/dev/null
"$SSHD" -f $D/sshd_config || { echo "ERROR: sshd failed to start; try: $SSHD -d -f $D/sshd_config"; exit 1; }
sleep 1
[ -f $D/sshd.pid ] && echo "SSH RUNNING (pid $(cat $D/sshd.pid))" || echo "WARNING: sshd does not appear to be running"
echo "IP addresses of the laptop:"
/sbin/ifconfig | grep "inet " | grep -v 127.0.0.1
