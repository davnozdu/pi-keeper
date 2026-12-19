#!/system/bin/sh
# PI Keeper - detached Wallet foreground watcher (single instance).
MODDIR=${0%/*}/..
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/wallet.sh"

# Atomic single-instance guard (mkdir), so two concurrent spawns cannot both win.
lockd=$STATE/wallet.watch.lock
if ! mkdir "$lockd" 2>/dev/null; then
  # Another instance may be just starting (pid file not written yet).
  sleep 2
  wallet_pid_alive && exit 0
  rm -rf "$lockd"
  mkdir "$lockd" 2>/dev/null || exit 0
fi
echo $$ > "$STATE/wallet.watch.pid"

POLL_PID=
trap '[ -n "$POLL_PID" ] && kill "$POLL_PID" 2>/dev/null; rm -rf "$lockd"; rm -f "$STATE/wallet.watch.pid"; exit 0' EXIT INT TERM

log "wallet: watcher started (pid $$)"
wallet_watch_loop
