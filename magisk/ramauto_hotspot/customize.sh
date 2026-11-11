#!/system/bin/sh
SKIPUNZIP=0
ui_print "- RamAuto Hotspot AutoStart"
ui_print "- Hotspot turns on at boot and when the car wakes"
ui_print "- Uses the saved hotspot name, password and band"
ui_print "- Settings: su -c ramauto-hotspot [always|no_wifi|off|now]"
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/system/bin/ramauto-hotspot" 0 2000 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
