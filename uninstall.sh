#!/system/bin/sh
# Clean uninstall: stop daemon, restore stock-like defaults, and remove state dir.
MODDIR="${0%/*}"
STATE_DIR="/data/adb/opd2403_nexora"
PID_FILE="$STATE_DIR/runtime/dynfreqd.pid"

if [ -f "$PID_FILE" ]; then
    _pid="$(cat "$PID_FILE" 2>/dev/null)"
    if [ -n "$_pid" ] && [ -d "/proc/$_pid" ]; then
        kill -TERM "$_pid" 2>/dev/null || true
        sleep 1
    fi
fi

if [ -f "$MODDIR/common/dynfreqd.sh" ]; then
    sh "$MODDIR/common/dynfreqd.sh" --restore 2>/dev/null || true
fi

# Always ensure charging & refresh rate are restored on uninstall.
[ -w /sys/class/oplus_chg/battery/mmi_charging_enable ] && printf '1' > /sys/class/oplus_chg/battery/mmi_charging_enable 2>/dev/null || true
settings put system bypass_charge_state 0 2>/dev/null || true
if [ -f "$STATE_DIR/runtime/orig_peak_rr" ]; then
    _orig_rr="$(cat "$STATE_DIR/runtime/orig_peak_rr" 2>/dev/null)"
    if [ -n "$_orig_rr" ] && [ "$_orig_rr" != "null" ]; then
        settings put system peak_refresh_rate "$_orig_rr" 2>/dev/null || true
    else
        settings delete system peak_refresh_rate 2>/dev/null || true
    fi
fi

pm uninstall com.nexora.qstiles >/dev/null 2>&1 || true
rm -rf "$STATE_DIR"
