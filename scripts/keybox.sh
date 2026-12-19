#!/system/bin/sh
# PI Keeper - keybox maintenance.
#
# Sources a fresh RKP keybox from the Specter catalog (rawbin.dpejoh.com),
# skips entries Google already revoked or soft-banned, decodes the payload,
# checks the leaf serial against Google's attestation revocation list, installs
# it into Tricky Store, and verifies the Play Integrity verdict afterwards.
# If the new keybox does not restore MEETS_DEVICE_INTEGRITY the previous one is
# put back.

CATALOG_URL=https://rawbin.dpejoh.com/catalog
KEY_URL=https://rawbin.dpejoh.com/key
CRL_URL=https://android.googleapis.com/attestation/status
UA='Mozilla/5.0 (Linux; Android 17) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/140.0.0.0 Mobile Safari/537.36'

# Specter payloads are base64 with a shuffled alphabet.
SHUF='1dgWnocayqxU3r6vA5lCIPYfHmkV08b4tz+KMsp2NQ9LRXihODwSj7BEFJ/ZuGTe'
STD='ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/'

WORK=$STATE/work
mkdir -p "$WORK" 2>/dev/null

# Minimal downloader: curl, then wget, then busybox wget.
download() {
  rm -f "$2"
  if command -v curl >/dev/null 2>&1; then
    curl -fsSL -A "$UA" --connect-timeout 15 --max-time 60 -o "$2" "$1" </dev/null 2>/dev/null && [ -s "$2" ] && return 0
  fi
  if command -v wget >/dev/null 2>&1; then
    wget -q -T 30 -U "$UA" -O "$2" "$1" </dev/null 2>/dev/null && [ -s "$2" ] && return 0
  fi
  if [ -x /data/adb/magisk/busybox ]; then
    /data/adb/magisk/busybox wget -q -T 30 -O "$2" --header="User-Agent: $UA" "$1" </dev/null 2>/dev/null && [ -s "$2" ] && return 0
  fi
  return 1
}

# Serial of the leaf (first) certificate in a keybox file.
keybox_serial() {
  sed -n '/<Certificate format="pem">/,/<\/Certificate>/{p;/<\/Certificate>/q;}' "$1" 2>/dev/null \
    | sed 's/<[^>]*>//g; s/-----[A-Z ]*-----//g' \
    | tr -d '[:space:]' \
    | base64 -d 2>/dev/null \
    | od -An -v -tx1 2>/dev/null \
    | tr -d ' \n' \
    | awk -f "$MODDIR/scripts/leafserial.awk" 2>/dev/null
}

# Catalog entries (revoked=false, softbanned=false, rkp=true) as
# "source|version|expires_at|serial".
catalog_entries() {
  tr -d '\r\n' < "$1" 2>/dev/null | sed 's/"\([A-Za-z_]*\)" *: */"\1":/g; s/} *, *{/}\n{/g' | awk '
    function fld(s, key,   p, t) {
      p = index(s, "\"" key "\":\"")
      if (p == 0) return ""
      t = substr(s, p + length(key) + 4)
      p = index(t, "\"")
      if (p == 0) return ""
      return substr(t, 1, p - 1)
    }
    /"revoked":false/ && /"softbanned":false/ && /"rkp":true/ {
      printf "%s|%s|%s|%s\n", fld($0, "source"), fld($0, "version"), fld($0, "expires_at"), fld($0, "serial")
    }'
}

# Shuffled base64 payload -> keybox xml.
decode_payload() {
  tr "$SHUF" "$STD" < "$1" | tr -d '\r\n ' > "$WORK/payload.b64"
  base64 -d "$WORK/payload.b64" > "$2" 2>/dev/null
  [ -s "$2" ] && grep -q '<Certificate' "$2"
}

# Download the catalog if older than 6 hours.
catalog_refresh() {
  f=$STATE/catalog.json
  if [ -s "$f" ]; then
    age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
    [ "$age" -lt 21600 ] && return 0
  fi
  download "$CATALOG_URL" "$f.tmp" && mv -f "$f.tmp" "$f" && return 0
  [ -s "$f" ] && return 0
  return 1
}

# Download Google's attestation revocation list if older than 12 hours.
crl_refresh() {
  f=$STATE/crl.json
  if [ -s "$f" ]; then
    age=$(( $(date +%s) - $(stat -c %Y "$f" 2>/dev/null || echo 0) ))
    [ "$age" -lt 43200 ] && return 0
  fi
  download "$CRL_URL" "$f.tmp" && mv -f "$f.tmp" "$f" && return 0
  [ -s "$f" ] && return 0
  return 1
}

crl_has_serial() {
  [ -n "$1" ] || return 1
  [ -s "$STATE/crl.json" ] || return 1
  grep -qi "\"$1\"" "$STATE/crl.json" 2>/dev/null
}

# Restart Tricky Store: kill its java process and relaunch the module script
# (the module's own loop exits when the process is killed).
ts_restart() {
  p=$(pidof TrickyStore </dev/null 2>/dev/null)
  if [ -n "$p" ]; then kill $p 2>/dev/null; sleep 2; fi
  if ! pidof TrickyStore </dev/null >/dev/null 2>&1 && [ -f "$TS_MOD/service.sh" ]; then
    ( nohup sh "$TS_MOD/service.sh" </dev/null >/dev/null 2>&1 & )
    sleep 5
  fi
}

install_keybox() {
  # $1 file, $2 serial, $3 expires, $4 source, $5 version
  if ! { cp -f "$1" "$TS_KEYBOX.new" && chmod 600 "$TS_KEYBOX.new" && mv -f "$TS_KEYBOX.new" "$TS_KEYBOX"; }; then
    rm -f "$TS_KEYBOX.new" 2>/dev/null
    log "keybox install failed: cannot write $TS_KEYBOX"
    return 1
  fi
  rm -rf "$TS_DIR/key_db" 2>/dev/null
  mkdir -p "$TS_DIR/key_db" 2>/dev/null && chmod 700 "$TS_DIR/key_db"
  ts_restart
  printf 'serial=%s\nexpires=%s\nsource=%s\nversion=%s\ninstalled=%s\n' \
    "$2" "$3" "$4" "$5" "$(date +%s)" > "$STATE/installed.meta"
  log "keybox installed: $4/$5 serial=$2 expires=$3"
}

record_tried() {
  echo "$1" >> "$STATE/tried.txt"
  tail -n 200 "$STATE/tried.txt" > "$STATE/tried.tmp" 2>/dev/null && mv -f "$STATE/tried.tmp" "$STATE/tried.txt"
}

# Put the saved keybox and its metadata back.
rollback_keybox() {
  cp -f "$STATE/keybox.pre_rotate.xml" "$TS_KEYBOX" && chmod 600 "$TS_KEYBOX"
  if [ -f "$STATE/installed.meta.pre_rotate" ]; then
    cp -f "$STATE/installed.meta.pre_rotate" "$STATE/installed.meta"
  else
    rm -f "$STATE/installed.meta"
  fi
  rm -rf "$TS_DIR/key_db" 2>/dev/null
  mkdir -p "$TS_DIR/key_db" 2>/dev/null && chmod 700 "$TS_DIR/key_db"
  ts_restart
}

# Try fresh keyboxes until the verdict has DEVICE integrity again.
rotate_keybox() {
  log "rotate: starting"
  catalog_refresh || { log "rotate: catalog unavailable"; return 1; }
  crl_refresh
  catalog_entries "$STATE/catalog.json" > "$STATE/entries.txt"

  now=$(date +%s)
  : > "$STATE/cands.txt"
  while IFS='|' read -r src ver exp ser; do
    [ -n "$src" ] && [ -n "$ver" ] && [ -n "$exp" ] || continue
    e=$(epoch_of_iso "$exp")
    [ -n "$e" ] || continue
    [ $(( e - now )) -gt 86400 ] || continue
    grep -qxF "$ser" "$STATE/tried.txt" 2>/dev/null && continue
    printf '%s|%s|%s|%s|%s\n' "$e" "$src" "$ver" "$exp" "$ser" >> "$STATE/cands.txt"
  done < "$STATE/entries.txt"
  sort -t'|' -k1,1nr "$STATE/cands.txt" > "$STATE/cands.sorted.txt" 2>/dev/null

  # Keep the current keybox for rollback.
  rm -f "$STATE/keybox.pre_rotate.xml" "$STATE/installed.meta.pre_rotate"
  if [ -s "$TS_KEYBOX" ]; then cp -f "$TS_KEYBOX" "$STATE/keybox.pre_rotate.xml" 2>/dev/null; fi
  if [ -f "$STATE/installed.meta" ]; then cp -f "$STATE/installed.meta" "$STATE/installed.meta.pre_rotate" 2>/dev/null; fi
  touched=0

  cur_ser=$(keybox_serial "$TS_KEYBOX")
  date +%s > "$STATE/last_rotate"

  n=0
  while IFS='|' read -r e src ver exp ser; do
    [ -n "$src" ] || continue
    [ "$ser" = "$cur_ser" ] && continue
    n=$((n + 1))
    [ "$n" -le 5 ] || break
    if crl_has_serial "$ser"; then
      log "rotate: $src/$ver serial=$ser is revoked in CRL, skip"
      continue
    fi
    if ! download "$KEY_URL/$src/$ver" "$WORK/payload.raw"; then
      log "rotate: download failed for $src/$ver"
      continue
    fi
    if ! decode_payload "$WORK/payload.raw" "$WORK/keybox.xml"; then
      log "rotate: decode failed for $src/$ver"
      continue
    fi
    got=$(keybox_serial "$WORK/keybox.xml")
    if [ -n "$ser" ] && [ -n "$got" ] && [ "$got" != "$ser" ]; then
      log "rotate: serial mismatch $src/$ver got=$got want=$ser, skip"
      continue
    fi
    real=${got:-$ser}
    if crl_has_serial "$real"; then
      log "rotate: $src/$ver decoded serial=$real is revoked in CRL, skip"
      record_tried "$real"
      continue
    fi
    if grep -qxF "$real" "$STATE/tried.txt" 2>/dev/null; then
      continue
    fi
    touched=1
    if ! install_keybox "$WORK/keybox.xml" "$real" "$exp" "$src" "$ver"; then
      continue
    fi
    sleep 6

    if ! app_installed; then
      log "rotate: $src/$ver installed, no checker app to verify"
      return 0
    fi
    res=$(sh "$MODDIR/scripts/verify.sh" </dev/null)
    rc=$?
    if [ "$rc" = 2 ]; then
      log "rotate: $src/$ver installed, verification deferred (screen locked)"
      return 0
    fi
    if [ "$rc" = 0 ]; then
      date +%s > "$STATE/last_verify"
      log "rotate: OK with $src/$ver: $res"
      return 0
    fi
    if [ "$rc" != 3 ]; then
      # The checker itself failed (UI problem): says nothing about the keybox.
      log "rotate: $src/$ver verification inconclusive rc=$rc ($res), not blaming the keybox"
      break
    fi
    log "rotate: $src/$ver rejected by verdict ($res)"
    record_tried "$real"
  done < "$STATE/cands.sorted.txt"

  if [ "$touched" != 1 ]; then
    log "rotate: no usable candidate, keybox left untouched"
  elif [ -s "$STATE/keybox.pre_rotate.xml" ]; then
    rollback_keybox
    log "rotate: no candidate worked, previous keybox restored"
  else
    log "rotate: no candidate worked, nothing to restore"
  fi
  return 1
}

# Main periodic task (serialized with action.sh).
tick() {
  if ! pk_lock; then
    log "tick: another PI Keeper job is running, skipped"
    return 0
  fi
  _tick
  _r=$?
  pk_unlock
  return $_r
}

_tick() {
  [ -d "$TS_DIR" ] || { return 0; }
  [ -s "$TS_KEYBOX" ] || { log "tick: no keybox at $TS_KEYBOX"; return 0; }

  now=$(date +%s)
  cur_ser=$(keybox_serial "$TS_KEYBOX")

  # Keybox replaced by someone else -> drop our metadata and force a verdict check.
  if [ "$cur_ser" != "$(meta_get serial)" ]; then
    if [ -n "$cur_ser" ]; then
      rm -f "$STATE/installed.meta"
      rm -f "$STATE/last_verify"
      log "tick: foreign keybox serial=$cur_ser detected"
    fi
  fi

  # Fill in expiry from the catalog by serial.
  if [ -z "$(meta_get expires)" ] && [ -n "$cur_ser" ] && catalog_refresh; then
    line=$(catalog_entries "$STATE/catalog.json" | awk -F'|' -v s="$cur_ser" '$4 == s { print; exit }')
    if [ -n "$line" ]; then
      printf '%s\n' "$line" | {
        IFS='|' read -r src ver exp ser
        printf 'serial=%s\nexpires=%s\nsource=%s\nversion=%s\n' "$ser" "$exp" "$src" "$ver" > "$STATE/installed.meta"
      }
      log "tick: catalog match for $cur_ser: $(meta_get source)/$(meta_get version) expires $(meta_get expires)"
    fi
  fi

  # Proactive rotation 48h before expiry, but only when the catalog has a
  # keybox that lives longer than the current one, and at most once per 6h.
  exp=$(meta_get expires)
  if [ -n "$exp" ] && catalog_refresh; then
    e=$(epoch_of_iso "$exp")
    if [ -n "$e" ] && [ $(( e - now )) -lt 172800 ]; then
      best=0
      while IFS='|' read -r src ver cexp cser; do
        [ -n "$cexp" ] || continue
        ce=$(epoch_of_iso "$cexp")
        [ -n "$ce" ] || continue
        grep -qxF "$cser" "$STATE/tried.txt" 2>/dev/null && continue
        [ "$ce" -gt "$best" ] && best=$ce
      done <<EOF
$(catalog_entries "$STATE/catalog.json")
EOF
      last_rot=$(cat "$STATE/last_rotate" 2>/dev/null || echo 0)
      if [ "$best" -gt $(( e + 3600 )) ] && [ $(( now - last_rot )) -gt 21600 ]; then
        log "tick: keybox expires at $exp and a newer one is available, rotating early"
        rotate_keybox
        return 0
      fi
    fi
  fi

  # Daily verdict check (after a failed attempt, retry at most every 6 h so a
  # hopeless situation does not wipe key_db and open the checker every hour).
  last=$(cat "$STATE/last_verify" 2>/dev/null || echo 0)
  last_fail=$(cat "$STATE/last_fail" 2>/dev/null || echo 0)
  if [ $(( now - last )) -gt 86400 ] && [ $(( now - last_fail )) -gt 21600 ]; then
    if ! app_installed; then
      log "tick: checker app missing, verdict check skipped"
      return 0
    fi
    if ! screen_awake; then
      # Wait for the next cycle: nothing to do while the display is off.
      return 0
    fi
    res=$(sh "$MODDIR/scripts/verify.sh" </dev/null)
    rc=$?
    case "$rc" in
      0) date +%s > "$STATE/last_verify"; rm -f "$STATE/last_fail"; log "tick: verdict OK ($res)" ;;
      2) log "tick: verdict check skipped (screen locked)" ;;
      3) log "tick: verdict lost ($res), rotating keybox"
         rotate_keybox || date +%s > "$STATE/last_fail" ;;
      *) log "tick: verdict check error rc=$rc ($res)"; date +%s > "$STATE/last_fail" ;;
    esac
  fi
  return 0
}
