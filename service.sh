#!/system/bin/sh
# Late-start service: waits for boot_completed and launches dynfreqd safely.
MODDIR="${0%/*}"
. "$MODDIR/common/device_guard.sh"

mkdir -p "$RUNTIME_DIR" 2>/dev/null || true

if ! check_target_device; then
    echo "service: unsupported device ($DEVICE_DESC), exiting." >> "$LOG_FILE"
    exit 0
fi

# Wait up to 90s for Android boot completion so Oplus HALs settle first.
_w=0
while [ "$(getprop sys.boot_completed 2>/dev/null)" != "1" ] && [ "$_w" -lt 45 ]; do
    sleep 2
    _w=$(( _w + 1 ))
done
sleep 5

# Ensure default state files exist even if state dir was wiped manually.
mkdir -p "$STATE_DIR" "$RUNTIME_DIR"
[ -f "$CONFIG_FILE" ] || cp -f "$MODDIR/common/config.conf" "$CONFIG_FILE"
[ -f "$GAMES_FILE" ] || cp -f "$MODDIR/config/games.list" "$GAMES_FILE"
[ -f "$EXCLUDE_FILE" ] || cp -f "$MODDIR/config/exclude_games.list" "$EXCLUDE_FILE"
[ -f "$APP_PROFILES_FILE" ] || cp -f "$MODDIR/config/app_profiles.list" "$APP_PROFILES_FILE"

# Prefer KernelSU/Magisk busybox ash for 64-bit arithmetic & zero-fork builtins.
SH_BIN="/system/bin/sh"
if [ -x /data/adb/ksu/bin/busybox ]; then
    SH_BIN="/data/adb/ksu/bin/busybox sh"
elif [ -x /data/adb/magisk/busybox ]; then
    SH_BIN="/data/adb/magisk/busybox sh"
fi

# Stop stale instance if PID matches dynfreqd
if [ -f "$PID_FILE" ]; then
    _old="$(read_line "$PID_FILE")"
    case "$_old" in
        ''|*[!0-9]*) ;;
        *)
            if [ -d "/proc/$_old" ]; then
                _cmd="$(read_line "/proc/$_old/cmdline")"
                case "$_cmd" in
                    *dynfreqd*) exit 0 ;;
                esac
            fi
        ;;
    esac
fi

nohup $SH_BIN "$MODDIR/common/dynfreqd.sh" >/dev/null 2>&1 &
