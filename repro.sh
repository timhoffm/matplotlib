#!/bin/bash
# Reproducer: Xvfb deadlocks with xkbcomp when Xvfb's stderr is a pipe that is
# not being read (as with pyvirtualdisplay / pytest-xvfb).
#
# On every server reset (last client disconnects), Xvfb runs xkbcomp, which
# inherits Xvfb's stderr and writes its warnings there. Once the unread pipe's
# buffer is full, xkbcomp blocks on write while Xvfb waits for xkbcomp to exit.
set -u
XVFB_ARGS="-br -nolisten tcp -screen 0 800x600x16"
PROBE_TIMEOUT=20
NCLIENTS=60
RESULTS=()

dump_state() {
  echo "----- process tree (wchan) -----"
  ps -eo pid,ppid,etime,stat,wchan:24,args --forest | grep -E "Xvfb|xkbcomp|sh -c|xdpyinfo|sleep" | grep -v grep | cut -c1-300
  for p in $(pgrep -x xkbcomp); do
    echo "----- xkbcomp $p fds:"; sudo ls -l /proc/$p/fd 2>/dev/null
    echo "----- xkbcomp $p kernel stack:"; sudo cat /proc/$p/stack 2>/dev/null
  done
}

# $1 name, $2 stderr mode (file|unread-pipe), $3 extra Xvfb args
scenario() {
  local name=$1 mode=$2 extra=$3
  local disp=":$((RANDOM % 500 + 100))" log="xvfb-$name.log" fifo="fifo-$name" reader=""
  echo "=== scenario: $name (stderr: $mode, Xvfb $disp $XVFB_ARGS $extra)"
  if [ "$mode" = unread-pipe ]; then
    mkfifo "$fifo"
    sleep infinity < "$fifo" &   # holds the read end open but never reads
    reader=$!
    Xvfb $disp $XVFB_ARGS $extra > "$fifo" 2>&1 &
  else
    Xvfb $disp $XVFB_ARGS $extra > "$log" 2>&1 &
  fi
  local xpid=$! result="ok ($NCLIENTS clients)" i
  sleep 2
  for i in $(seq $NCLIENTS); do
    timeout $PROBE_TIMEOUT xdpyinfo -display $disp > /dev/null 2>&1
    local rc=$?
    local size=""; [ "$mode" = file ] && size=", stderr bytes so far: $(stat -c %s "$log")"
    if [ $rc -ne 0 ]; then
      echo "  client $i: HANG/FAIL (exit $rc; 124 = timeout)$size"
      dump_state; result="HANG at client $i"; break
    fi
    echo "  client $i: ok$size"
    sleep 0.5   # let the server finish its reset
  done
  sudo pkill -9 -x xkbcomp 2>/dev/null; kill -9 $xpid 2>/dev/null; [ -n "$reader" ] && kill -9 $reader 2>/dev/null
  wait 2>/dev/null; rm -f "$fifo"
  RESULTS+=("$name: $result")
}

echo "=== environment"
uname -srm; lsb_release -ds 2>/dev/null
dpkg-query -W -f='${Package} ${Version}\n' xvfb xserver-common x11-xkb-utils xkb-data libxkbfile1 2>/dev/null
echo "pipe buffer (default 16 pages): $(getconf PAGESIZE) byte pages"

scenario stderr-file file ""
echo "--- sample of xkbcomp output per reset:"; head -15 xvfb-stderr-file.log
echo "--- warning lines in total: $(grep -c 'Warning' xvfb-stderr-file.log)"
scenario unread-pipe unread-pipe ""
scenario unread-pipe-noreset unread-pipe "-noreset"

echo; echo "=== SUMMARY"; printf '%s\n' "${RESULTS[@]}"
