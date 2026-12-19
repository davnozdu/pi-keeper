#!/system/bin/sh
# PI Keeper - shared paths and helpers.

MODDIR=/data/adb/modules/pi-keeper
STATE=/data/adb/pi-keeper
LOG=$STATE/pi-keeper.log

TS_DIR=/data/adb/tricky_store
TS_KEYBOX=$TS_DIR/keybox.xml
TS_MOD=/data/adb/modules/tricky_store

IB_DIR=/data/adb/modules/integrity-box
IBU_DIR=/data/adb/modules_update/integrity-box

CHECKER_PKG=gr.nikolasspyr.integritycheck

mkdir -p "$STATE" 2>/dev/null

log() {
  printf '%s %s\n' "$(date '+%Y-%m-%d %H:%M:%S')" "$*" >> "$LOG" 2>/dev/null
  if [ "$(wc -c < "$LOG" 2>/dev/null || echo 0)" -gt 262144 ]; then
    tail -n 1500 "$LOG" > "$LOG.tmp" 2>/dev/null && mv -f "$LOG.tmp" "$LOG"
  fi
}

# Read a key from $STATE/installed.meta.
meta_get() {
  [ -f "$STATE/installed.meta" ] || return 0
  sed -n "s/^$1=//p" "$STATE/installed.meta" 2>/dev/null | head -n 1
}

# ISO-8601 UTC timestamp -> epoch seconds.
# Fractional seconds ("...:00.000Z") are dropped; the time is parsed as UTC.
epoch_of_iso() {
  _iso=$(printf '%s' "$1" | sed 's/\.[0-9]*Z$/Z/')
  TZ=UTC date -u -D "%Y-%m-%dT%H:%M:%SZ" -d "$_iso" +%s 2>/dev/null
}

app_installed() {
  # </dev/null: cmd/pm reads stdin, which breaks when called inside a while-read loop.
  pm list packages </dev/null 2>/dev/null | grep -qx "package:$CHECKER_PKG"
}

# Is the screen actually on? Used to avoid launching the checker while the
# phone is in a pocket / locked (no point, and it would fight the keyguard).
screen_awake() {
  dumpsys power </dev/null 2>/dev/null | grep -q 'mWakefulness=Awake'
}
