#!/bin/bash
# Reproducer: Xvfb deadlocks with xkbcomp on server reset after certain clients.
# Each scenario starts a fresh Xvfb (same args as pytest-xvfb), runs clients
# one after another, and probes the server with xdpyinfo after each client.
set -u
XVFB_ARGS="-br -nolisten tcp -screen 0 800x600x16"
PROBE_TIMEOUT=20
RESULTS=()

dump_state() {
  echo "----- process tree (wchan) -----"
  ps -eo pid,ppid,etime,stat,wchan:24,args --forest | grep -E "Xvfb|xkbcomp|sh -c|python|xdpyinfo" | grep -v grep | cut -c1-400
  for p in $(pgrep -x xkbcomp); do
    echo "----- xkbcomp $p: $(tr '\0' ' ' < /proc/$p/cmdline)"
    ls -l /proc/$p/fd 2>/dev/null
    echo "pipe buffer: $(cat /proc/sys/fs/pipe-max-size 2>/dev/null) (max), stack:"; sudo cat /proc/$p/stack 2>/dev/null
  done
  for p in $(pgrep -x Xvfb); do echo "----- Xvfb $p stack:"; sudo cat /proc/$p/stack 2>/dev/null; done
}

probe() {  # $1 = display, $2 = label
  timeout $PROBE_TIMEOUT xdpyinfo -display "$1" >/dev/null 2>&1
  local rc=$?
  if [ $rc -eq 0 ]; then echo "  probe after $2: ok"; return 0; fi
  echo "  probe after $2: HANG/FAIL (exit $rc; 124 = timeout)"; dump_state; return 1
}

scenario() {  # $1 = name, $2 = extra Xvfb args, rest = client commands
  local name=$1 extra=$2; shift 2
  local disp=":$((RANDOM % 500 + 100))"
  echo "=== scenario: $name (Xvfb $disp $XVFB_ARGS $extra)"
  Xvfb $disp $XVFB_ARGS $extra > "xvfb-$name.log" 2>&1 &
  local xpid=$!
  sleep 2
  local result=ok i=0
  probe $disp "startup" || result=HANG
  for cmd in "$@"; do
    [ $result = ok ] || break
    i=$((i+1))
    DISPLAY=$disp timeout 60 bash -c "$cmd" > client.log 2>&1; echo "  client $i [$cmd]: exit $? $(tail -1 client.log | cut -c1-120)"
    sleep 1   # give the server time to reset after the last client is gone
    probe $disp "client $i" || result="HANG after client $i ($cmd)"
  done
  pkill -9 -P $xpid 2>/dev/null; kill -9 $xpid 2>/dev/null; pkill -9 -x xkbcomp 2>/dev/null; wait $xpid 2>/dev/null
  echo "--- Xvfb log ($name), last lines:"; tail -5 "xvfb-$name.log"
  RESULTS+=("$name: $result")
}

echo "=== environment"
uname -a; lsb_release -ds 2>/dev/null
dpkg-query -W -f='${Package} ${Version}\n' xvfb xserver-common x11-xkb-utils xkb-data libxkbcommon0 libxkbfile1 2>/dev/null
python -c "import PySide6, PyQt6.QtCore as c; print('PySide6', PySide6.__version__, '| PyQt6', c.PYQT_VERSION_STR, '| Qt', c.QT_VERSION_STR)"

plain=(); for i in $(seq 20); do plain+=("xdpyinfo -display \$DISPLAY >/dev/null && echo xdpyinfo ok"); done
scenario plain-reset "" "${plain[@]}"
scenario pyqt6 "" "python qtclient.py PyQt6" "python qtclient.py PyQt6" "python qtclient.py PyQt6"
scenario pyside6 "" "python qtclient.py PySide6" "python qtclient.py PySide6" "python qtclient.py PySide6"
scenario pyside6-noreset "-noreset" "python qtclient.py PySide6" "python qtclient.py PySide6" "python qtclient.py PySide6"

echo; echo "=== SUMMARY"; printf '%s\n' "${RESULTS[@]}"
