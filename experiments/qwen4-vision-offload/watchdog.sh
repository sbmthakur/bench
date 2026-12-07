#!/usr/bin/env bash
# Stops an eval run the moment the server shows the problems we hit with Qwen4:
#   page-cache thrashing, swap-in, or the server going down.
# usage: watchdog.sh <pid-to-stop> <log>
R=$1; LOG=$2; LIM_REFAULT=30; LIM_SWAPIN=10; N=6   # N x 10 s = 1 minute sustained
rf(){ awk '/^workingset_refault_file/{print $2}' /proc/vmstat; }
si(){ awk '/^pswpin/{print $2}' /proc/vmstat; }
pr=$(rf); ps=$(si); hr=0; hs=0; hd=0
while kill -0 $R 2>/dev/null; do
  sleep 10
  r=$(rf); s=$(si); mr=$(( (r-pr)*4/1024/10 )); ms=$(( (s-ps)*4/1024/10 )); pr=$r; ps=$s
  curl -s -m 5 localhost:${PORT:-8080}/health | grep -q ok && hd=0 || hd=$((hd+1))
  [ $mr -gt $LIM_REFAULT ] && hr=$((hr+1)) || hr=0
  [ $ms -gt $LIM_SWAPIN ] && hs=$((hs+1)) || hs=0
  echo "$(date +%T) refault ${mr}MiB/s swapin ${ms}MiB/s avail $(free -m | awk 'NR==2{print $7}')M health_fail $hd" >> $LOG
  why=""
  [ $hr -ge $N ] && why="page-cache re-reads >${LIM_REFAULT} MiB/s for 1 min"
  [ $hs -ge $N ] && why="swap-in >${LIM_SWAPIN} MiB/s for 1 min"
  [ $hd -ge 3 ] && why="server health check failed 3 times"
  if [ -n "$why" ]; then
    echo "$(date +%T) WATCHDOG STOP: $why" | tee -a $LOG
    pkill -TERM -P $R; kill -TERM $R; exit 1
  fi
done
echo "$(date +%T) run finished, watchdog exiting" >> $LOG
