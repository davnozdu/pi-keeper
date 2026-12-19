#!/system/bin/sh
# PI Keeper - late stage: keep things healthy after boot.
MODDIR=${0%/*}
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/guard.sh"
. "$MODDIR/scripts/keybox.sh"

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

while true; do
  guard_spoof
  tick
  sleep 1200
done
