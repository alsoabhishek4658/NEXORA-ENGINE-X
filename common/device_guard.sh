#!/system/bin/sh
# Device guard & verified SM8650 (OPD2403 / OP5DAAL1 / project 23978) constants.

EXPECTED_MODEL="OPD2403"
EXPECTED_DEVICE="OP5DAAL1"
EXPECTED_PRJ="23978"
EXPECTED_SOC="SM8650"
EXPECTED_PLATFORM="pineapple"
EXPECTED_THERMAL_XML_VER="2024112101"

# Persistent state lives outside $MODDIR so config & lists survive updates.
LEGACY_STATE_DIR="/data/adb/opd2403_dynfreq"
STATE_DIR="/data/adb/opd2403_nexora"
RUNTIME_DIR="$STATE_DIR/runtime"
CONFIG_FILE="$STATE_DIR/config.conf"
GAMES_FILE="$STATE_DIR/games.list"
EXCLUDE_FILE="$STATE_DIR/exclude_games.list"
APP_PROFILES_FILE="$STATE_DIR/app_profiles.list"
PID_FILE="$RUNTIME_DIR/dynfreqd.pid"
STATUS_FILE="$RUNTIME_DIR/status.json"
STATS_FILE="$RUNTIME_DIR/stats.dat"
RESET_STATS_FLAG="$RUNTIME_DIR/reset_stats"
RELOAD_FLAG="$RUNTIME_DIR/reload"
LOG_FILE="$RUNTIME_DIR/dynfreqd.log"

# Verified OPD2403 SM8650 hardware frequency bounds (kHz for CPU, pwrlevel/Hz for GPU).
HW_MIN_P0=364800
HW_MAX_P0=2265600
HW_MIN_P2=499200
HW_MAX_P2=3148800
HW_MIN_P5=499200
HW_MAX_P5=2956800
HW_MIN_P7=480000
HW_MAX_P7=3302400

# Adreno 750: pwrlevel 0 = 903 MHz (highest), pwrlevel 11 = 231 MHz (lowest)
GPU_MIN_PWRLEVEL=11
GPU_MAX_PWRLEVEL=0
GPU_HW_MIN_HZ=231000000
GPU_HW_MAX_HZ=903000000

read_line() {
    _rl_val=""
    [ -r "$1" ] || { printf '%s' ""; return 1; }
    read -r _rl_val < "$1" || [ -n "$_rl_val" ] || { printf '%s' ""; return 1; }
    printf '%s' "$_rl_val"
}

check_target_device() {
    _model="$(getprop ro.product.model 2>/dev/null)"
    _device="$(getprop ro.product.device 2>/dev/null)"
    _soc="$(getprop ro.soc.model 2>/dev/null)"
    _plat="$(getprop ro.board.platform 2>/dev/null)"
    _prj="$(read_line /proc/oplusVersion/prjName)"

    DEVICE_DESC="model=$_model device=$_device prj=$_prj soc=$_soc platform=$_plat"

    # Match exact SoC/platform AND at least one OPD2403 identity marker.
    if [ "$_soc" != "$EXPECTED_SOC" ] && [ "$_plat" != "$EXPECTED_PLATFORM" ]; then
        return 1
    fi
    if [ "$_model" = "$EXPECTED_MODEL" ] || [ "$_device" = "$EXPECTED_DEVICE" ] || [ "$_prj" = "$EXPECTED_PRJ" ]; then
        # Verify expected 4-cluster SM8650 layout exists.
        if [ -d /sys/devices/system/cpu/cpufreq/policy0 ] && \
           [ -d /sys/devices/system/cpu/cpufreq/policy2 ] && \
           [ -d /sys/devices/system/cpu/cpufreq/policy5 ] && \
           [ -d /sys/devices/system/cpu/cpufreq/policy7 ]; then
            return 0
        fi
    fi
    return 1
}
