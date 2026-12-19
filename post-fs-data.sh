#!/system/bin/sh
# PI Keeper - early stage: make sure the prop-spoof switch is off before zygote/GMS start.
MODDIR=${0%/*}
. "$MODDIR/scripts/common.sh"
. "$MODDIR/scripts/guard.sh"

guard_spoof
