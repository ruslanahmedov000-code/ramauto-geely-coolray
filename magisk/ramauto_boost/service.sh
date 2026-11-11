#!/system/bin/sh
# RamAuto CarPlay Boost - runs once per boot (Magisk late_start service).
# Only changes package permissions / power settings of com.ramauto.app.
# Nothing in /system is replaced, so disabling the module is fully safe.

PKG=com.ramauto.app
MODDIR=${0%/*}
LOG=$MODDIR/boost.log

log() { echo "$(date '+%F %T') $*" >> "$LOG"; }

# keep the log small
[ -f "$LOG" ] && [ "$(wc -c < "$LOG")" -gt 65536 ] && : > "$LOG"

# wait for Android to finish booting (max ~3 min)
i=0
while [ "$(getprop sys.boot_completed)" != "1" ] && [ $i -lt 180 ]; do
  sleep 1; i=$((i + 1))
done
sleep 10

if ! pm path "$PKG" >/dev/null 2>&1; then
  log "$PKG is not installed - nothing to do"
  exit 0
fi

log "boot: applying settings for $PKG (sdk $(getprop ro.build.version.sdk))"

# 1. Runtime permissions (ones missing on this Android version are skipped)
for P in \
  android.permission.ACCESS_FINE_LOCATION \
  android.permission.ACCESS_COARSE_LOCATION \
  android.permission.RECORD_AUDIO \
  android.permission.READ_EXTERNAL_STORAGE \
  android.permission.BLUETOOTH_CONNECT \
  android.permission.NEARBY_WIFI_DEVICES \
  android.permission.POST_NOTIFICATIONS
do
  if pm grant "$PKG" "$P" >/dev/null 2>&1; then log "grant $P: ok"; else log "grant $P: skipped"; fi
done

# 2. App-ops: overlay, settings, usage access, local VPN (wired CarPlay),
#    and permission to keep running in background
for OP in SYSTEM_ALERT_WINDOW WRITE_SETTINGS GET_USAGE_STATS ACTIVATE_VPN \
          RUN_IN_BACKGROUND RUN_ANY_IN_BACKGROUND
do
  if appops set "$PKG" "$OP" allow >/dev/null 2>&1; then log "appops $OP: allow"; else log "appops $OP: skipped"; fi
done

# 3. Exclude from Doze / battery optimisation
if dumpsys deviceidle whitelist +"$PKG" >/dev/null 2>&1; then log "deviceidle whitelist: ok"; else log "deviceidle whitelist: skipped"; fi

# 4. Keep the app in the "active" standby bucket (Android 9+)
if am set-standby-bucket "$PKG" active >/dev/null 2>&1; then log "standby bucket: active"; else log "standby bucket: skipped"; fi

# 5. Lower the chance that the low-memory killer stops CarPlay:
#    while RamAuto runs, move its processes to a protected OOM level.
#    (Checked every 15 s; does nothing when RamAuto is not running.)
(
  while true; do
    for PID in $(pidof "$PKG" "$PKG:carplay" 2>/dev/null); do
      if [ -w /proc/$PID/oom_score_adj ]; then
        CUR=$(cat /proc/$PID/oom_score_adj 2>/dev/null)
        # only raise protection, never lower it; 0 = foreground level
        [ -n "$CUR" ] && [ "$CUR" -gt 0 ] && echo 0 > /proc/$PID/oom_score_adj 2>/dev/null
      fi
    done
    sleep 15
  done
) &

log "done"
exit 0
