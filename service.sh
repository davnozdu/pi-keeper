#!/system/bin/sh
# PI Keeper - late stage: keep things healthy after boot.
MODDIR=${0%/*}
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/guard.sh"
. "$MODDIR/scripts/keybox.sh"
. "$MODDIR/scripts/wallet.sh"

# Single instance only.
LOCK=$STATE/service.lock
if ! mkdir "$LOCK" 2>/dev/null; then
  old=$(cat "$LOCK/pid" 2>/dev/null)
  if [ -n "$old" ] && [ -r "/proc/$old/cmdline" ] && tr '\0' ' ' < "/proc/$old/cmdline" 2>/dev/null | grep -q 'pi-keeper/service.sh'; then
    exit 0
  fi
  rm -rf "$LOCK"
  mkdir "$LOCK" 2>/dev/null || exit 0
fi
echo $$ > "$LOCK/pid"
trap 'rm -rf "$LOCK"; exit 0' EXIT INT TERM

# Wait for Android to finish booting.
i=0
while [ "$(getprop sys.boot_completed)" != "1" ]; do
  sleep 2
  i=$((i + 1))
  [ "$i" -gt 300 ] && break
done
sleep 60

log "service started"

# One pass per hour. Every step is a couple of greps on small files, and the
# shell `sleep` does not hold a wakelock, so this sleeps with the phone and
# costs nothing while the device is idle.  tick() is wrapped in a timeout so
# a stuck UI/network step can never freeze the guard loop for good.
while true; do
  wallet_ensure
  guard_spoof
  if command -v timeout >/dev/null 2>&1; then
    timeout 900 sh -c '. "$1/scripts/common.sh"; . "$1/scripts/guard.sh"; . "$1/scripts/keybox.sh"; . "$1/scripts/wallet.sh"; tick' pi-keeper-tick "$MODDIR" || {
      log "tick: exited non-zero (timeout or error)"
      pkill -f 'pi-keeper/scripts/verify.sh' 2>/dev/null
      am force-stop "$CHECKER_PKG" >/dev/null 2>&1
      rm -rf "$STATE/pk.lock"
    }
  else
    tick
  fi
  sleep 3600
done
