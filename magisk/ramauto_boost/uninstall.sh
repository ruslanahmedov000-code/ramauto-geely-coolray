#!/system/bin/sh
# Runs when the module is removed in Magisk: undo power-related changes.
# Granted permissions are left as they are (same as if granted manually).
PKG=com.ramauto.app
dumpsys deviceidle whitelist -"$PKG" >/dev/null 2>&1
appops set "$PKG" RUN_ANY_IN_BACKGROUND default >/dev/null 2>&1
exit 0
