#!/system/bin/sh
# PI Keeper - hide developer / debugging state from apps.
#
# Google Wallet (and many banking apps) refuse tap-to-pay or show a warning
# when USB debugging is on: they read Settings.Global.ADB_ENABLED (and can
# also look at DEVELOPMENT_SETTINGS_ENABLED / ADB_WIFI_ENABLED).  These are
# plain settings, not props, so this just forces them to 0.
#
# Escape hatch: while $STATE/allow_adb exists and is younger than an hour,
# nothing is touched, so adb can be used for maintenance.  Create it with:
#   touch /data/adb/pi-keeper/allow_adb
# The file is ignored after 60 minutes; the values go back to 0 on the next
# pass (hourly) or on the next boot.

hide_debug() {
  if [ -f "$STATE/allow_adb" ]; then
    age=$(( $(date +%s) - $(stat -c %Y "$STATE/allow_adb" 2>/dev/null || echo 0) ))
    [ "$age" -lt 3600 ] && return 0
  fi

  # If the settings store was written in the last 15 minutes, someone just
  # flipped a switch by hand (e.g. enabling USB debugging to plug the phone
  # in for maintenance).  Let them work; the next pass will clean up.
  smt=$(stat -c %Y /data/system/users/0/settings_global.xml 2>/dev/null || echo 0)
  [ "$smt" -gt 0 ] && [ $(( $(date +%s) - smt )) -lt 900 ] && return 0

  all=$(settings list global </dev/null 2>/dev/null)
  if [ -n "$all" ]; then
    for k in adb_wifi_enabled development_settings_enabled adb_enabled; do
      v=$(printf '%s\n' "$all" | sed -n "s/^$k=//p" | head -n 1)
      case "$v" in
        1|true)
          settings put global "$k" 0 </dev/null 2>/dev/null
          log "quiet: $k=$v -> 0"
          ;;
      esac
    done
    return 0
  fi

  # Fallback: settings list failed, query one by one.
  for k in adb_wifi_enabled development_settings_enabled adb_enabled; do
    cur=$(settings get global "$k" </dev/null 2>/dev/null)
    case "$cur" in
      1|true)
        settings put global "$k" 0 </dev/null 2>/dev/null
        log "quiet: $k=$cur -> 0"
        ;;
    esac
  done
  return 0
}
