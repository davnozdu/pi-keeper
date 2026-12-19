#!/system/bin/sh
# PI Keeper - run Play Integrity API Checker and report the verdict.
#
# stdout: one line, e.g. "MEETS_BASIC_INTEGRITY MEETS_DEVICE_INTEGRITY MEETS_STRONG_INTEGRITY"
# exit:   0 = MEETS_DEVICE_INTEGRITY present
#         3 = verdict returned but DEVICE integrity is missing
#         2 = could not run (screen locked, app not in front, app missing)
#         1 = error
#
# The checker is already in Tricky Store's target list, so it shows the same
# verdict any Play-Integrity-enforcing app gets.

MODDIR=${0%/*}
. "$MODDIR/common.sh"

UI1=/data/local/tmp/pi_keeper_ui1.xml
UI2=/data/local/tmp/pi_keeper_ui2.xml
UI3=/data/local/tmp/pi_keeper_ui3.xml

app_installed || exit 2

# Is the checker still the resumed activity?  (the user may have switched apps)
checker_on_top() {
  dumpsys activity activities </dev/null 2>/dev/null \
    | grep -m1 -E 'topResumedActivity|mResumedActivity|ResumedActivity' \
    | grep -q "$CHECKER_PKG"
}

# Tap the centre of the first node whose attributes match $2 in dump file $1.
tap_node() {
  b=$(tr '>' '\n' < "$1" 2>/dev/null | grep -E -m1 "$2" \
      | sed -n 's/.*bounds="\[\([0-9]*\),\([0-9]*\)\]\[\([0-9]*\),\([0-9]*\)\]".*/\1 \2 \3 \4/p')
  [ -n "$b" ] || return 1
  set -- $b
  checker_on_top || return 1
  input tap $(( ($1 + $3) / 2 )) $(( ($2 + $4) / 2 )) >/dev/null 2>&1
  return 0
}

am force-stop "$CHECKER_PKG" >/dev/null 2>&1
rm -f "$UI1" "$UI2" "$UI3"
am start -n "$CHECKER_PKG/.MainActivity" >/dev/null 2>&1
sleep 3

uiautomator dump "$UI1" >/dev/null 2>&1
if ! grep -q "$CHECKER_PKG" "$UI1" 2>/dev/null; then
  am force-stop "$CHECKER_PKG" >/dev/null 2>&1
  exit 2
fi

if ! tap_node "$UI1" 'text="CHECK"|content-desc="CHECK"'; then
  sleep 2
  uiautomator dump "$UI1" >/dev/null 2>&1
  if ! tap_node "$UI1" 'text="CHECK"|content-desc="CHECK"'; then
    am force-stop "$CHECKER_PKG" >/dev/null 2>&1
    exit 2
  fi
fi

sleep 9

uiautomator dump "$UI2" >/dev/null 2>&1
tap_node "$UI2" 'content-desc="Show JSON response"' || {
  am force-stop "$CHECKER_PKG" >/dev/null 2>&1
  exit 1
}

sleep 2
uiautomator dump "$UI3" >/dev/null 2>&1
verdict=$(grep -o 'MEETS_[A-Z_]*' "$UI3" 2>/dev/null | sort -u | tr '\n' ' ' | sed 's/ *$//')

checker_on_top && input keyevent KEYCODE_BACK >/dev/null 2>&1
am force-stop "$CHECKER_PKG" >/dev/null 2>&1

echo "$verdict"
case " $verdict " in
  *" MEETS_DEVICE_INTEGRITY "*) exit 0 ;;
esac
[ -n "$verdict" ] && exit 3
exit 1
