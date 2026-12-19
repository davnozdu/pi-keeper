#!/system/bin/sh
# PI Keeper - per-app debugging hide for Google Wallet.
#
# Google Wallet warns ("USB debugging is on") and can refuse tap-to-pay while
# Settings.Global.ADB_ENABLED is set.  Instead of switching debugging off for
# the whole system, the three flags are lowered only while Wallet is in the
# foreground and restored as soon as it leaves.  Nothing is injected into any
# app process: it is plain settings writes.
#
# State files:
#   $STATE/wallet.orig     saved original values (key=1), restored on leave
#   $STATE/wallet.active   present while the flags are lowered
#   $STATE/wallet.cur      last seen foreground state: on|off
#   $STATE/wallet.ctrl     optional: contains 0 -> watcher stays off
#   $STATE/allow_adb       if younger than an hour, do not touch anything

WALLET_PKGS='com.google.android.apps.walletnfcrel'
WALLET_KEYS='adb_wifi_enabled development_settings_enabled adb_enabled'

wallet_allow_adb() {
  [ -f "$STATE/allow_adb" ] || return 1
  age=$(( $(date +%s) - $(stat -c %Y "$STATE/allow_adb" 2>/dev/null || echo 0) ))
  [ "$age" -lt 3600 ]
}

# Is the watcher process alive?
wallet_pid_alive() {
  pidf=$STATE/wallet.watch.pid
  old=$(cat "$pidf" 2>/dev/null)
  [ -n "$old" ] && [ -r "/proc/$old/cmdline" ] \
    && tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null | grep -q 'walletwatch'
}

# Start the detached watcher if it is not running (safe to call anytime).
wallet_ensure() {
  if [ "$(cat "$STATE/wallet.ctrl" 2>/dev/null)" = 0 ]; then
    return 0
  fi
  wallet_pid_alive && return 0
  ( setsid sh "$MODDIR/scripts/walletwatch.sh" </dev/null >/dev/null 2>&1 & )
  log "wallet: watcher spawned"
  return 0
}

# Serialize wallet_spoof_on/off: the logcat handler, the 30 s poller and the
# debounced "off" subshell all run concurrently.  mkdir is atomic.
wallet_lock() {
  i=0
  while ! mkdir "$STATE/wallet.lock" 2>/dev/null; do
    i=$((i + 1))
    if [ "$i" -gt 30 ]; then
      # stale lock (a holder died): take it over
      rm -rf "$STATE/wallet.lock"
      mkdir "$STATE/wallet.lock" 2>/dev/null
      return 0
    fi
    sleep 1
  done
  return 0
}

wallet_unlock() {
  rm -rf "$STATE/wallet.lock" 2>/dev/null
}

wallet_spoof_on() {
  wallet_lock
  _wallet_spoof_on
  wallet_unlock
  return 0
}

wallet_spoof_off() {
  wallet_lock
  _wallet_spoof_off
  wallet_unlock
  return 0
}

# Save current values and set the debug flags to 0.
_wallet_spoof_on() {
  wallet_allow_adb && return 0
  [ -f "$STATE/wallet.active" ] && return 0
  : > "$STATE/wallet.orig.tmp"
  for k in $WALLET_KEYS; do
    v=$(settings get global "$k" </dev/null 2>/dev/null)
    case "$v" in 1|true) echo "$k=$v" >> "$STATE/wallet.orig.tmp" ;; esac
  done
  if [ ! -s "$STATE/wallet.orig.tmp" ]; then
    rm -f "$STATE/wallet.orig.tmp"
    return 0
  fi
  mv -f "$STATE/wallet.orig.tmp" "$STATE/wallet.orig"
  date +%s > "$STATE/wallet.active"
  for k in $WALLET_KEYS; do
    settings put global "$k" 0 </dev/null 2>/dev/null
  done
  log "wallet: foreground -> hid debug flags ($(tr '\n' ' ' < "$STATE/wallet.orig"))"
  return 0
}

# Put the saved values back.
_wallet_spoof_off() {
  [ -f "$STATE/wallet.active" ] || return 0
  if [ -s "$STATE/wallet.orig" ]; then
    while IFS='=' read -r k v; do
      [ -n "$k" ] || continue
      settings put global "$k" "$v" </dev/null 2>/dev/null
    done < "$STATE/wallet.orig"
  fi
  rm -f "$STATE/wallet.active" "$STATE/wallet.orig"
  log "wallet: left foreground -> debug flags restored"
  return 0
}

wallet_state_apply() {
  echo "$1" > "$STATE/wallet.cur"
  if [ "$1" = on ]; then wallet_spoof_on; else wallet_spoof_off; fi
}

# Debounced leave: wait a few seconds, restore only if Wallet did not come back.
wallet_schedule_off() {
  echo off > "$STATE/wallet.cur"
  (
    sleep 5
    [ "$(cat "$STATE/wallet.cur" 2>/dev/null)" = off ] && wallet_spoof_off
  ) &
}

# Is Wallet the resumed/top activity?  -> prints on|off
wallet_top_state() {
  top=$(dumpsys activity activities </dev/null 2>/dev/null \
        | grep -m1 -E 'topResumedActivity|mResumedActivity|ResumedActivity')
  case "$top" in
    *"$WALLET_PKGS"*) echo on ;;
    *) echo off ;;
  esac
}

# Main loop of scripts/walletwatch.sh (runs detached, single instance).
wallet_watch_loop() {
  # Anything left over from a crash / reboot gets restored first.
  wallet_spoof_off
  echo off > "$STATE/wallet.cur"

  # Safety net: poll the top activity every 30 s.
  (
    while true; do
      sleep 30
      # allow_adb / wallet.ctrl=0 created while Wallet is open: give the flags back now
      if [ -f "$STATE/wallet.active" ] && { wallet_allow_adb || [ "$(cat "$STATE/wallet.ctrl" 2>/dev/null)" = 0 ]; }; then
        wallet_spoof_off
        echo off > "$STATE/wallet.cur"
      fi
      want=$(wallet_top_state)
      cur=$(cat "$STATE/wallet.cur" 2>/dev/null)
      if [ "$want" != "$cur" ]; then
        wallet_state_apply "$want"
      fi
    done
  ) &
  POLL_PID=$!

  # Primary trigger: activity events, instant.
  #
  # Android 17 (SDK 37) events buffer uses the wm_* names, not am_resume_*:
  #   wm_set_resumed_activity / wm_resume_activity  -> includes package/activity
  #   wm_pause_activity / wm_stop_activity / wm_finish_activity -> includes pkg
  #   am_proc_died / am_kill                        -> includes pkg
  # (wm_on_resume_called and friends carry only the class name, no package, so
  # they cannot tell our app from another and are deliberately not matched.)
  while true; do
    logcat -b events -v brief -T 1 </dev/null 2>/dev/null | while IFS= read -r line; do
      case "$line" in
        *wm_set_resumed_activity*|*wm_resume_activity*)
          case "$line" in
            *"$WALLET_PKGS"*)
              [ "$(cat "$STATE/wallet.cur" 2>/dev/null)" = on ] || wallet_state_apply on
              ;;
            *wm_set_resumed_activity*|*wm_resume_activity*)
              if [ -f "$STATE/wallet.active" ] && [ "$(cat "$STATE/wallet.cur" 2>/dev/null)" != off ]; then
                wallet_schedule_off
              fi
              ;;
          esac
          ;;
        *wm_pause_activity*"$WALLET_PKGS"*|*wm_stop_activity*"$WALLET_PKGS"*|*wm_finish_activity*"$WALLET_PKGS"*)
          [ "$(cat "$STATE/wallet.cur" 2>/dev/null)" != off ] && wallet_schedule_off
          ;;
        *am_proc_died*"$WALLET_PKGS"*|*am_kill*"$WALLET_PKGS"*)
          [ "$(cat "$STATE/wallet.cur" 2>/dev/null)" != off ] && wallet_schedule_off
          ;;
      esac
    done
    sleep 2
  done
}
