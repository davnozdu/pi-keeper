#!/system/bin/sh
# PI Keeper - detached Wallet foreground watcher (single instance).
MODDIR=${0%/*}/..
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/wallet.sh"

pidf=$STATE/wallet.watch.pid
if wallet_pid_alive; then
  exit 0
fi
echo $$ > "$pidf"
log "wallet: watcher started (pid $$)"
wallet_watch_loop
