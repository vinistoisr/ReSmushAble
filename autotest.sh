#!/bin/sh
# Starts an app via run.sh, then injects taps listed as "x,y" args (raw touch
# coords), waiting between them. Prints the app log at the end.
# Usage: autotest.sh <qml|app> <limit> <day> [x,y | waitN ...]  ("app" = fresh copy of the game)
DIR=/home/root/wordpile
QML="$1"; LIMIT="$2"; DAY="$3"; shift 3
rm -rf /tmp/wptest; cp -r "$DIR/app" /tmp/wptest; [ "$QML" = app ] && QML=/tmp/wptest/main.qml
(setsid nohup "$DIR/run.sh" "$QML" "$LIMIT" $DAY </dev/null >/dev/null 2>&1 &)
i=0; until pidof launcher >/dev/null || [ $i -ge 120 ]; do sleep 1; i=$((i+1)); done
pidof launcher >/dev/null || { echo "launcher never started"; exit 1; }
sleep 4
for p in "$@"; do
  case "$p" in
    wait*) sleep "${p#wait}";;
    *) "$DIR/tap" "${p%,*}" $((1871 - ${p#*,})); sleep 1.5;;   # screen y -> raw touch y
  esac
done
i=0; while pidof launcher >/dev/null && [ $i -lt "$LIMIT" ]; do sleep 1; i=$((i+1)); done
sleep 2
cat "$DIR/run.log"
echo "xochitl: $(systemctl is-active xochitl)"
