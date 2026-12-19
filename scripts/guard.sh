#!/system/bin/sh
# PI Keeper - guard against Pixel prop spoofing.
#
# Play Integrity on Android 13+ binds the verdict to the hardware key
# attestation.  When the build fingerprint is spoofed to another device
# (Integrity Box ships a Pixel 6a Canary print in integrity.box.prop) while
# Tricky Store still attests the real device, Google refuses DEVICE/STRONG
# and only MEETS_BASIC_INTEGRITY is returned.  With the spoof switched off
# the build and the attestation agree and the verdict is 3/3.
#
# This keeps every spoof* switch zeroed in Integrity Box's prop file, even
# after the module rewrites or reinstalls it.

guard_spoof() {
  changed=0
  for f in "$IB_DIR/integrity.box.prop" "$IBU_DIR/integrity.box.prop"; do
    [ -f "$f" ] || continue
    if grep -qE '^spoof[A-Za-z0-9_]*=[[:space:]]*[^0[:space:]]' "$f"; then
      case "$f" in
        "$IBU_DIR"/*) bak=$STATE/integrity.box.prop.update.bak ;;
        *) bak=$STATE/integrity.box.prop.bak ;;
      esac
      cp -f "$f" "$bak" 2>/dev/null
      sed -i -E 's/^(spoof[A-Za-z0-9_]*)=.*/\1=0/' "$f"
      changed=1
      log "guard: spoof switches zeroed in $f"
    fi
  done
  # Make already running Google processes pick up the change.
  # (only after boot: at post-fs-data nothing is running and the sleep would
  # just delay the boot)
  if [ "$changed" = 1 ] && [ "$(getprop sys.boot_completed)" = 1 ] && [ -d /data/data/com.google.android.gms ]; then
    killall com.google.android.gms com.google.android.gms.unstable com.android.vending 2>/dev/null
    log "guard: restarted GMS/Play Store"
    sleep 3
  fi
  return 0
}
