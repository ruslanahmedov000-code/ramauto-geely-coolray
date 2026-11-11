#!/system/bin/sh
# Shown in Magisk while installing. No files are placed in /system.
SKIPUNZIP=0
ui_print "- RamAuto CarPlay Boost"
ui_print "- Does not modify /system"
ui_print "- Settings are applied on every boot"
ui_print "- Log: /data/adb/modules/ramauto_boost/boost.log"
if [ -d /data/data/com.ramauto.app ]; then
  ui_print "- RamAuto found"
else
  ui_print "! RamAuto is not installed yet - install it, then reboot"
fi
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
