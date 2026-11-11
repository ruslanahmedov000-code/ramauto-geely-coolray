#!/system/bin/sh
# Starts the hotspot keeper as early as possible after boot and restarts it if it exits.
MODDIR=${0%/*}
DATA=/data/adb/ramauto_hotspot
mkdir -p $DATA
[ -f $DATA/mode ] || echo always > $DATA/mode

i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do sleep 1; i=$((i + 1)); done
sleep 3

(
  quick=0
  while true; do
    [ -f $MODDIR/disable ] && break
    t0=$(date +%s)
    CLASSPATH=$MODDIR/hotspot.dex app_process /system/bin ru.ramauto.HotspotKeeper $DATA/mode $DATA/hotspot.log >> $DATA/keeper.out 2>&1
    rc=$?
    [ "$(wc -c < $DATA/keeper.out)" -gt 65536 ] && tail -c 32768 $DATA/keeper.out > $DATA/keeper.out.tmp && mv $DATA/keeper.out.tmp $DATA/keeper.out
    if [ $(( $(date +%s) - t0 )) -lt 60 ]; then quick=$((quick + 1)); else quick=0; fi
    if [ $quick -ge 5 ]; then wait_s=120; else wait_s=10; fi
    echo "$(date '+%F %T') keeper exited (code $rc), restarting in $wait_s s" >> $DATA/hotspot.log
    sleep $wait_s
  done
) &
exit 0
