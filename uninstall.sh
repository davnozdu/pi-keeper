#!/system/bin/sh
# PI Keeper - cleanup on uninstall.
#
# Make sure the debug flags are not left lowered if Wallet happened to be in
# the foreground when the module got removed.
MODDIR=${0%/*}
if [ -f /data/adb/pi-keeper/wallet.active ] && [ -f "$MODDIR/scripts/wallet.sh" ]; then
  . "$MODDIR/scripts/common.sh"
  . "$MODDIR/scripts/wallet.sh"
  wallet_spoof_off
fi
rm -rf /data/adb/pi-keeper
rm -f /data/local/tmp/pi_keeper_ui1.xml /data/local/tmp/pi_keeper_ui2.xml /data/local/tmp/pi_keeper_ui3.xml
