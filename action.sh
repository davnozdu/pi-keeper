#!/system/bin/sh
# PI Keeper - manual "force refresh" action.
#
# Shown as the Action button in KernelSU / Magisk / APatch module managers.
# Use it when Play Integrity broke and you want the module to redo its work
# right now instead of waiting for the next periodic tick:
#   1. zeroes the prop-spoof switches again,
#   2. fetches the freshest keybox from the catalog, installs it, restarts
#      Tricky Store and checks the Play Integrity verdict,
#   3. reports what happened on screen and in the log.

MODDIR=${0%/*}
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/guard.sh"
. "$MODDIR/scripts/wallet.sh"
. "$MODDIR/scripts/keybox.sh"

say() {
  echo "$*"
  log "action: $*"
}

say "PI Keeper: force refresh"
echo

# 1. Prop spoof guard
IB_PROP=$IB_DIR/integrity.box.prop
if [ -f "$IB_PROP" ]; then
  guard_spoof
  say "spoof switches: $(grep -E '^spoof' "$IB_PROP" 2>/dev/null | tr '\n' ' ')"
else
  say "Integrity Box prop file not found - nothing to guard"
fi
echo

# 1b. Wallet foreground guard
wallet_ensure
say "wallet guard: active=$(wallet_pid_alive && echo yes || echo no) state=$(cat "$STATE/wallet.cur" 2>/dev/null) flags: adb=$(settings get global adb_enabled </dev/null 2>/dev/null) wifi=$(settings get global adb_wifi_enabled </dev/null 2>/dev/null) developer=$(settings get global development_settings_enabled </dev/null 2>/dev/null)"
echo

# 2. Keybox refresh
if [ ! -d "$TS_DIR" ]; then
  say "Tricky Store not installed - nothing to refresh"
  exit 0
fi

if ! pk_lock; then
  say "another PI Keeper job is running - try again in a minute"
  exit 0
fi
trap 'pk_unlock' EXIT

say "current keybox serial: $(keybox_serial "$TS_KEYBOX")"
say "fetching fresh keybox from catalog ..."

rm -f "$STATE/tried.txt" "$STATE/last_verify" "$STATE/catalog.json" "$STATE/crl.json"

if rotate_keybox; then
  say "keybox updated: $(meta_get source)/$(meta_get version) serial=$(meta_get serial) expires=$(meta_get expires)"
else
  say "no usable new keybox found - previous configuration kept"
  if app_installed; then
    say "checking Play Integrity verdict ..."
    res=$(sh "$MODDIR/scripts/verify.sh" </dev/null)
    rc=$?
    say "verdict: $res (rc=$rc)"
  else
    say "checker app ($CHECKER_PKG) not installed - verdict not checked"
  fi
fi

say "done"
