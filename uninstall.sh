#!/system/bin/sh
# PI Keeper - cleanup on uninstall.
#
# This script usually runs very early in boot, when the settings provider is
# not up yet, so a plain `settings put` would silently do nothing.  If Wallet
# had the debug flags lowered, hand the saved values to a detached helper that
# waits for boot to finish and restores them, and only then drop our state.
ST=/data/adb/pi-keeper

vals=
if [ -f "$ST/wallet.active" ] && [ -s "$ST/wallet.orig" ]; then
  vals=$(tr '\n' ' ' < "$ST/wallet.orig" 2>/dev/null)
fi

if [ -n "$vals" ]; then
  ( setsid sh -c '
      i=0
      while [ "$(getprop sys.boot_completed)" != "1" ] && [ "$i" -lt 300 ]; do
        sleep 2; i=$((i + 1))
      done
      sleep 20
      for kv in $1; do
        settings put global "${kv%%=*}" "${kv#*=}" </dev/null 2>/dev/null
      done
    ' pi-keeper-restore "$vals" </dev/null >/dev/null 2>&1 & )
fi

rm -rf "$ST"
rm -f /data/local/tmp/pi_keeper_ui1.xml /data/local/tmp/pi_keeper_ui2.xml /data/local/tmp/pi_keeper_ui3.xml
