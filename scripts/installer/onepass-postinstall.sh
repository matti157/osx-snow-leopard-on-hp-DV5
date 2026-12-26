#!/bin/bash
# Postinstall script of dv5-onepass.pkg. The Snow Leopard installer runs it by itself, after the
# system and the 10.6.8 Combo Update (see OSInstall.collection, written by makeusb.sh).
# $3 is the volume that has just been installed. It runs installdv5.sh from DV5DATA on that volume.
# It exits 1 when a step fails, so that the installer does not report a success. Mac OS X itself
# stays installed: start from the stick again and run installdv5.sh from the Terminal.
# Log: /var/log/dv5-postinstall.log on the installed volume.
TARGET=${3%/}
DATA=/Volumes/DV5DATA
[ -n "$TARGET" ] && [ -d "$TARGET/System/Library" ] || { echo "dv5: no installed volume at '$3': nothing done"; exit 1; }
LOG="$TARGET/private/var/log/dv5-postinstall.log"
mkdir -p "$TARGET/private/var/log" 2>/dev/null
{
  echo "=== dv5 one-pass post-install: $(date) - target: $TARGET"
  if [ -f "$DATA/installdv5.sh" ]; then
    if DV5_TARGET="$TARGET" DV5_AUTO=1 /bin/bash "$DATA/installdv5.sh" </dev/null; then
      echo "RESULT: OK"
    else
      echo "RESULT: FAILED. Start from the stick again and run installdv5.sh from the Terminal."
    fi
  else
    echo "RESULT: FAILED. $DATA is not mounted. Start from the stick again and run installdv5.sh."
  fi
} >>"$LOG" 2>&1
# the installer environment has no tail: take the last RESULT line with the shell alone
RESULT=
while IFS= read -r line; do case $line in RESULT:*) RESULT=$line ;; esac; done <"$LOG"
echo "dv5: ${RESULT:-RESULT: FAILED. $LOG was not written}"
[ "$RESULT" = "RESULT: OK" ]
