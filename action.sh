#!/system/bin/sh
# NEXORA ENGINE X Action button & CLI shortcut:
#   action.sh [auto|eco|perf|gaming|batt_save|cooldown|stock|bypass_on|bypass_off|reset_stats|status]
MODDIR="${0%/*}"
. "$MODDIR/common/device_guard.sh"

echo "=== NEXORA ENGINE X v3.0.1 (OPD2403) ==="
if ! check_target_device; then
    echo "ERROR: Unsupported device ($DEVICE_DESC)"
    exit 1
fi

set_cfg_key() {
    _k="$1"; _v="$2"
    [ -f "$CONFIG_FILE" ] || cp -f "$MODDIR/common/config.conf" "$CONFIG_FILE"
    if grep -q "^${_k}=" "$CONFIG_FILE" 2>/dev/null; then
        sed -i "s/^${_k}=.*/${_k}=${_v}/" "$CONFIG_FILE"
    else
        printf '\n%s=%s\n' "$_k" "$_v" >> "$CONFIG_FILE"
    fi
    touch "$RELOAD_FLAG" 2>/dev/null || true
}

case "${1:-}" in
    auto|eco|perf|gaming|batt_save|cooldown|stock)
        set_cfg_key MODE "$1"
        echo "Mode switched to: $1"
        sleep 1
        ;;
    bypass_on)
        set_cfg_key BYPASS_CHARGE_ENABLE 1
        echo "Auto Bypass Charging: ENABLED"
        sleep 1
        ;;
    bypass_off)
        set_cfg_key BYPASS_CHARGE_ENABLE 0
        echo "Auto Bypass Charging: DISABLED"
        sleep 1
        ;;
    reset_stats)
        touch "$RESET_STATS_FLAG" 2>/dev/null || true
        echo "Time-in-mode stats reset requested."
        sleep 1
        ;;
    status|"") ;;
    *)
        echo "Usage: $0 [auto|eco|perf|gaming|batt_save|cooldown|stock|bypass_on|bypass_off|reset_stats|status]" >&2
        exit 2
        ;;
esac

_pid="$(read_line "$PID_FILE")"
if [ -n "$_pid" ] && [ -d "/proc/$_pid" ]; then
    echo "Daemon: RUNNING (pid=$_pid)"
    [ "${1:-}" = "" ] && touch "$RELOAD_FLAG" 2>/dev/null || true
else
    echo "Daemon: STOPPED — starting now..."
    sh "$MODDIR/service.sh" &
    sleep 2
fi

if mount | grep -q "sys_thermal_control_config.xml"; then
    echo "Thermal XML patch: MOUNTED"
else
    echo "Thermal XML patch: NOT MOUNTED (reboot or OTA version changed)"
fi

if [ -r "$STATUS_FILE" ]; then
    echo ""
    cat "$STATUS_FILE"
else
    sh "$MODDIR/common/dynfreqd.sh" --dry-run
fi
