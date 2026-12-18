#!/system/bin/sh
# Dynamic frequency, game unlock, anti-lag, and >=40°C thermal daemon
# Strictly scoped to OnePlus Pad 2 (OPD2403 / OP5DAAL1 / project 23978 / SM8650).
#
# Usage:
#   dynfreqd.sh             Run continuous daemon loop
#   dynfreqd.sh --dry-run   Sample once and print decision JSON without writing sysfs
#   dynfreqd.sh --restore   Restore stock-like safe settings and exit

set -u

SCRIPT_DIR="$(cd "$(dirname "$0")" && pwd)"
MODDIR="$(cd "$SCRIPT_DIR/.." && pwd)"
. "$SCRIPT_DIR/device_guard.sh"

DRY_RUN=0
RESTORE_ONLY=0
case "${1:-}" in
    --dry-run) DRY_RUN=1 ;;
    --restore) RESTORE_ONLY=1 ;;
    "") ;;
    *) echo "Usage: $0 [--dry-run|--restore]" >&2; exit 2 ;;
esac

if ! check_target_device; then
    echo "opd2403_nexora: unsupported device ($DEVICE_DESC), exiting." >&2
    exit 1
fi

[ "$DRY_RUN" -eq 0 ] && { mkdir -p "$RUNTIME_DIR" 2>/dev/null || true; }

# Sysfs & proc paths (verified on OPD2403 OxygenOS 17 / kernel 6.1.157)
P0="/sys/devices/system/cpu/cpufreq/policy0"
P2="/sys/devices/system/cpu/cpufreq/policy2"
P5="/sys/devices/system/cpu/cpufreq/policy5"
P7="/sys/devices/system/cpu/cpufreq/policy7"
KGSL="/sys/class/kgsl/kgsl-3d0"
WALT="/proc/sys/walt"
CORE5="/sys/devices/system/cpu/cpu5/core_ctl"
CORE7="/sys/devices/system/cpu/cpu7/core_ctl"
TOP_APP_CTL="/dev/cpuctl/top-app"

# Thermal zone indices shift across boots — resolve once by exact sensor type.
TZ_SHELL_FRONT=""
TZ_SKIN_MSM=""
resolve_thermal_zones() {
    TZ_SHELL_FRONT=""
    TZ_SKIN_MSM=""
    for _z in /sys/class/thermal/thermal_zone*; do
        [ -r "$_z/type" ] || continue
        _zt=""
        read -r _zt < "$_z/type" 2>/dev/null || [ -n "$_zt" ] || continue
        case "$_zt" in
            shell_front) TZ_SHELL_FRONT="$_z/temp" ;;
            skin-msm-therm) TZ_SKIN_MSM="$_z/temp" ;;
        esac
    done
}
resolve_thermal_zones

# Safe defaults (overridden by config.conf)
MODE=auto
POLL_MS=800
HIGH_LOAD_PCT=70
LOW_LOAD_EXIT_PCT=55
EXIT_HOLD_TICKS=3
BURST_CORE_PCT=90
GPU_HIGH_LOAD_PCT=75
GPU_GAME_HEURISTIC=1
GPU_GAME_BUSY_PCT=75
GPU_GAME_HOLD_TICKS=6
GPU_GAME_MIN_CPU_PCT=30

AUTO_REFRESH_RATE=1
BATT_SAVE_REFRESH_HZ=60
COOL_REFRESH_HZ=60

CHG_HEAT_PROTECT=1
CHG_BATT_TEMP_MC=38000
NOTIFY_EVENTS=0
APP_PROF_CACHE=""
APP_PROF_MATCH=""
FG_EXCL=0

ECO_MAX_P0=1574400
ECO_MAX_P2=1824000
ECO_MAX_P5=1708800
ECO_MAX_P7=1824000
ECO_GPU_MAX_PWRLEVEL=7

SOFF_MAX_P0=1459200
SOFF_MAX_P2=1612800
SOFF_MAX_P5=1497600
SOFF_MAX_P7=1478400
SOFF_GPU_MAX_PWRLEVEL=10

BATT_SAVE_ENABLE=1
BATT_SAVE_PCT=19
BATT_SAVE_EXIT_PCT=23
BATT_SAVE_SKIP_CHARGING=1
BATT_SAVE_MAX_P0=1132800
BATT_SAVE_MAX_P2=1286400
BATT_SAVE_MAX_P5=1190400
BATT_SAVE_MAX_P7=1132800
BATT_SAVE_GPU_MAX_PWRLEVEL=10

IDLE_LOCK_BATT_SAVE_ENABLE=1
IDLE_LOCK_BATT_SAVE_MIN=20
DT2W_ECO_WAKE=1

BYPASS_CHARGE_ENABLE=1
BYPASS_CHARGE_PCT=80
BYPASS_CHARGE_EXIT_PCT=75

COOLDOWN_AUTO_EXIT_MC=0
COOL_MAX_P0=902400
COOL_MAX_P2=960000
COOL_MAX_P5=844800
COOL_MAX_P7=787200
COOL_GPU_MAX_PWRLEVEL=11

THROTTLE_T1_MC=40000
THROTTLE_T2_MC=42000
THROTTLE_T3_MC=44000
THROTTLE_T4_MC=46000
THROTTLE_HYST_MC=1500
SAFETY_SKIN_MSM_MC=50000
SAFETY_BATTERY_MC=45000

T1_MAX_P0=2035200
T1_MAX_P2=2764800
T1_MAX_P5=2630400
T1_MAX_P7=2803200
T1_GPU_MAX_PWRLEVEL=1

T2_MAX_P0=1804800
T2_MAX_P2=2380800
T2_MAX_P5=2246400
T2_MAX_P7=2380800
T2_GPU_MAX_PWRLEVEL=3

T3_MAX_P0=1574400
T3_MAX_P2=2035200
T3_MAX_P5=1920000
T3_MAX_P7=1939200
T3_GPU_MAX_PWRLEVEL=5

T4_MAX_P0=1248000
T4_MAX_P2=1612800
T4_MAX_P5=1497600
T4_MAX_P7=1478400
T4_GPU_MAX_PWRLEVEL=7

ENFORCE_HW_MIN=1
TUNE_SCHED=1
TUNE_INPUT_BOOST=1
LOG_LEVEL=1

# In-memory cached package lists (newline-delimited for zero-fork matching)
GAMES_CACHE=""
EXCL_CACHE=""
NL="
"

# Helper: log with simple 64KB cap
log_msg() {
    _lvl="$1"
    shift
    [ "$DRY_RUN" -eq 1 ] && return 0
    [ "$LOG_LEVEL" -lt "$_lvl" ] && return 0
    _ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo 0)"
    if [ -f "$LOG_FILE" ]; then
        _sz="$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)"
        if [ "$_sz" -gt 65536 ]; then
            mv -f "$LOG_FILE" "$LOG_FILE.old" 2>/dev/null || : > "$LOG_FILE"
        fi
    fi
    printf '%s [%s] %s\n' "$_ts" "$_lvl" "$*" >> "$LOG_FILE" 2>/dev/null || true
}

# Helper: integer sanity clamp
clamp_int() {
    _v="$1"; _lo="$2"; _hi="$3"; _def="$4"
    case "$_v" in
        ''|*[!0-9]*) printf '%s' "$_def"; return ;;
    esac
    [ "$_v" -lt "$_lo" ] && _v="$_lo"
    [ "$_v" -gt "$_hi" ] && _v="$_hi"
    printf '%s' "$_v"
}

load_list_file() {
    _file="$1"
    _out="$NL"
    [ -r "$_file" ] || { printf '%s' "$NL"; return; }
    while IFS= read -r _line || [ -n "$_line" ]; do
        # Strip CR and comments/whitespace
        _line="${_line%
}"
        _line="${_line%%#*}"
        # Trim leading/trailing spaces & tabs
        _line="${_line#"${_line%%[! 	]*}"}"
        _line="${_line%"${_line##*[! 	]}"}"
        [ -n "$_line" ] && _out="${_out}${_line}${NL}"
    done < "$_file"
    printf '%s' "$_out"
}

load_config() {
    # Safe key=value parser (never executes arbitrary shell code from config.conf).
    if [ -r "$CONFIG_FILE" ]; then
        while IFS= read -r _line || [ -n "$_line" ]; do
            _line="${_line%
}"
            _line="${_line#"${_line%%[! 	]*}"}"
            case "$_line" in ''|'#'*) continue ;; esac
            _k="${_line%%=*}"
            _v="${_line#*=}"
            _v="${_v%%#*}"
            _v="${_v%"${_v##*[! 	]}"}"
            _v="${_v#"${_v%%[! 	]*}"}"
            case "$_k" in
                MODE)
                    case "$_v" in auto|eco|perf|gaming|batt_save|cooldown|stock) MODE="$_v" ;; esac ;;
                POLL_MS) POLL_MS="$(clamp_int "$_v" 400 5000 800)" ;;
                HIGH_LOAD_PCT) HIGH_LOAD_PCT="$(clamp_int "$_v" 20 99 70)" ;;
                LOW_LOAD_EXIT_PCT) LOW_LOAD_EXIT_PCT="$(clamp_int "$_v" 10 95 55)" ;;
                EXIT_HOLD_TICKS) EXIT_HOLD_TICKS="$(clamp_int "$_v" 1 20 3)" ;;
                BURST_CORE_PCT) BURST_CORE_PCT="$(clamp_int "$_v" 50 101 90)" ;;
                GPU_HIGH_LOAD_PCT) GPU_HIGH_LOAD_PCT="$(clamp_int "$_v" 20 100 75)" ;;
                GPU_GAME_HEURISTIC) GPU_GAME_HEURISTIC="$(clamp_int "$_v" 0 1 1)" ;;
                GPU_GAME_BUSY_PCT) GPU_GAME_BUSY_PCT="$(clamp_int "$_v" 20 100 75)" ;;
                GPU_GAME_HOLD_TICKS) GPU_GAME_HOLD_TICKS="$(clamp_int "$_v" 1 20 6)" ;;
                GPU_GAME_MIN_CPU_PCT) GPU_GAME_MIN_CPU_PCT="$(clamp_int "$_v" 0 100 30)" ;;
                AUTO_REFRESH_RATE) AUTO_REFRESH_RATE="$(clamp_int "$_v" 0 1 1)" ;;
                BATT_SAVE_REFRESH_HZ) BATT_SAVE_REFRESH_HZ="$(clamp_int "$_v" 30 144 60)" ;;
                COOL_REFRESH_HZ) COOL_REFRESH_HZ="$(clamp_int "$_v" 30 144 60)" ;;
                CHG_HEAT_PROTECT) CHG_HEAT_PROTECT="$(clamp_int "$_v" 0 1 1)" ;;
                CHG_BATT_TEMP_MC) CHG_BATT_TEMP_MC="$(clamp_int "$_v" 32000 45000 38000)" ;;
                NOTIFY_EVENTS) NOTIFY_EVENTS="$(clamp_int "$_v" 0 1 0)" ;;
                ECO_MAX_P0) ECO_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1574400)" ;;
                ECO_MAX_P2) ECO_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 1824000)" ;;
                ECO_MAX_P5) ECO_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 1708800)" ;;
                ECO_MAX_P7) ECO_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 1824000)" ;;
                ECO_GPU_MAX_PWRLEVEL) ECO_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 7)" ;;
                SOFF_MAX_P0) SOFF_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1459200)" ;;
                SOFF_MAX_P2) SOFF_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 1612800)" ;;
                SOFF_MAX_P5) SOFF_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 1497600)" ;;
                SOFF_MAX_P7) SOFF_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 1478400)" ;;
                SOFF_GPU_MAX_PWRLEVEL) SOFF_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 10)" ;;
                BATT_SAVE_ENABLE) BATT_SAVE_ENABLE="$(clamp_int "$_v" 0 1 1)" ;;
                BATT_SAVE_PCT) BATT_SAVE_PCT="$(clamp_int "$_v" 1 80 19)" ;;
                BATT_SAVE_EXIT_PCT) BATT_SAVE_EXIT_PCT="$(clamp_int "$_v" 2 95 23)" ;;
                BATT_SAVE_SKIP_CHARGING) BATT_SAVE_SKIP_CHARGING="$(clamp_int "$_v" 0 1 1)" ;;
                BATT_SAVE_MAX_P0) BATT_SAVE_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1132800)" ;;
                BATT_SAVE_MAX_P2) BATT_SAVE_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 1286400)" ;;
                BATT_SAVE_MAX_P5) BATT_SAVE_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 1190400)" ;;
                BATT_SAVE_MAX_P7) BATT_SAVE_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 1132800)" ;;
                BATT_SAVE_GPU_MAX_PWRLEVEL) BATT_SAVE_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 10)" ;;
                IDLE_LOCK_BATT_SAVE_ENABLE) IDLE_LOCK_BATT_SAVE_ENABLE="$(clamp_int "$_v" 0 1 1)" ;;
                IDLE_LOCK_BATT_SAVE_MIN) IDLE_LOCK_BATT_SAVE_MIN="$(clamp_int "$_v" 1 180 20)" ;;
                DT2W_ECO_WAKE) DT2W_ECO_WAKE="$(clamp_int "$_v" 0 1 1)" ;;
                BYPASS_CHARGE_ENABLE) BYPASS_CHARGE_ENABLE="$(clamp_int "$_v" 0 1 1)" ;;
                BYPASS_CHARGE_PCT) BYPASS_CHARGE_PCT="$(clamp_int "$_v" 40 100 80)" ;;
                BYPASS_CHARGE_EXIT_PCT) BYPASS_CHARGE_EXIT_PCT="$(clamp_int "$_v" 30 98 75)" ;;
                COOLDOWN_AUTO_EXIT_MC) COOLDOWN_AUTO_EXIT_MC="$(clamp_int "$_v" 0 45000 0)" ;;
                COOL_MAX_P0) COOL_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 902400)" ;;
                COOL_MAX_P2) COOL_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 960000)" ;;
                COOL_MAX_P5) COOL_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 844800)" ;;
                COOL_MAX_P7) COOL_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 787200)" ;;
                COOL_GPU_MAX_PWRLEVEL) COOL_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 11)" ;;
                THROTTLE_T1_MC) THROTTLE_T1_MC="$(clamp_int "$_v" 35000 50000 40000)" ;;
                THROTTLE_T2_MC) THROTTLE_T2_MC="$(clamp_int "$_v" 36000 52000 42000)" ;;
                THROTTLE_T3_MC) THROTTLE_T3_MC="$(clamp_int "$_v" 38000 54000 44000)" ;;
                THROTTLE_T4_MC) THROTTLE_T4_MC="$(clamp_int "$_v" 40000 56000 46000)" ;;
                THROTTLE_HYST_MC) THROTTLE_HYST_MC="$(clamp_int "$_v" 500 5000 1500)" ;;
                SAFETY_SKIN_MSM_MC) SAFETY_SKIN_MSM_MC="$(clamp_int "$_v" 42000 60000 50000)" ;;
                SAFETY_BATTERY_MC) SAFETY_BATTERY_MC="$(clamp_int "$_v" 38000 55000 45000)" ;;
                T1_MAX_P0) T1_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 2035200)" ;;
                T1_MAX_P2) T1_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 2764800)" ;;
                T1_MAX_P5) T1_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 2630400)" ;;
                T1_MAX_P7) T1_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 2803200)" ;;
                T1_GPU_MAX_PWRLEVEL) T1_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 1)" ;;
                T2_MAX_P0) T2_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1804800)" ;;
                T2_MAX_P2) T2_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 2380800)" ;;
                T2_MAX_P5) T2_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 2246400)" ;;
                T2_MAX_P7) T2_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 2380800)" ;;
                T2_GPU_MAX_PWRLEVEL) T2_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 3)" ;;
                T3_MAX_P0) T3_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1574400)" ;;
                T3_MAX_P2) T3_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 2035200)" ;;
                T3_MAX_P5) T3_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 1920000)" ;;
                T3_MAX_P7) T3_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 1939200)" ;;
                T3_GPU_MAX_PWRLEVEL) T3_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 5)" ;;
                T4_MAX_P0) T4_MAX_P0="$(clamp_int "$_v" "$HW_MIN_P0" "$HW_MAX_P0" 1248000)" ;;
                T4_MAX_P2) T4_MAX_P2="$(clamp_int "$_v" "$HW_MIN_P2" "$HW_MAX_P2" 1612800)" ;;
                T4_MAX_P5) T4_MAX_P5="$(clamp_int "$_v" "$HW_MIN_P5" "$HW_MAX_P5" 1497600)" ;;
                T4_MAX_P7) T4_MAX_P7="$(clamp_int "$_v" "$HW_MIN_P7" "$HW_MAX_P7" 1478400)" ;;
                T4_GPU_MAX_PWRLEVEL) T4_GPU_MAX_PWRLEVEL="$(clamp_int "$_v" 0 11 7)" ;;
                ENFORCE_HW_MIN) ENFORCE_HW_MIN="$(clamp_int "$_v" 0 1 1)" ;;
                TUNE_SCHED) TUNE_SCHED="$(clamp_int "$_v" 0 1 1)" ;;
                TUNE_INPUT_BOOST) TUNE_INPUT_BOOST="$(clamp_int "$_v" 0 1 1)" ;;
                LOG_LEVEL) LOG_LEVEL="$(clamp_int "$_v" 0 2 1)" ;;
            esac
        done < "$CONFIG_FILE"
    fi

    # Keep hysteresis & thermal stages monotonic
    [ "$LOW_LOAD_EXIT_PCT" -ge "$HIGH_LOAD_PCT" ] && LOW_LOAD_EXIT_PCT=$(( HIGH_LOAD_PCT - 10 ))
    [ "$BATT_SAVE_EXIT_PCT" -le "$BATT_SAVE_PCT" ] && BATT_SAVE_EXIT_PCT=$(( BATT_SAVE_PCT + 3 ))
    [ "$BATT_SAVE_EXIT_PCT" -gt 95 ] && BATT_SAVE_EXIT_PCT=95
    [ "$BYPASS_CHARGE_EXIT_PCT" -ge "$BYPASS_CHARGE_PCT" ] && BYPASS_CHARGE_EXIT_PCT=$(( BYPASS_CHARGE_PCT - 5 ))
    [ "$BYPASS_CHARGE_EXIT_PCT" -lt 20 ] && BYPASS_CHARGE_EXIT_PCT=20
    [ "$THROTTLE_T2_MC" -le "$THROTTLE_T1_MC" ] && THROTTLE_T2_MC=$(( THROTTLE_T1_MC + 2000 ))
    [ "$THROTTLE_T3_MC" -le "$THROTTLE_T2_MC" ] && THROTTLE_T3_MC=$(( THROTTLE_T2_MC + 2000 ))
    [ "$THROTTLE_T4_MC" -le "$THROTTLE_T3_MC" ] && THROTTLE_T4_MC=$(( THROTTLE_T3_MC + 2000 ))

    # Convert POLL_MS -> decimal seconds for busybox sleep (zero fork string math)
    _sec=$(( POLL_MS / 1000 ))
    _ms=$(( POLL_MS % 1000 ))
    if [ "$_ms" -lt 10 ]; then
        SLEEP_S="${_sec}.00${_ms}"
    elif [ "$_ms" -lt 100 ]; then
        SLEEP_S="${_sec}.0${_ms}"
    else
        SLEEP_S="${_sec}.${_ms}"
    fi

    GAMES_CACHE="$(load_list_file "$GAMES_FILE")"
    EXCL_CACHE="$(load_list_file "$EXCLUDE_FILE")"
    APP_PROF_CACHE="$(load_list_file "$APP_PROFILES_FILE")"
    log_msg 1 "config loaded: mode=$MODE poll=${SLEEP_S}s high=${HIGH_LOAD_PCT}% gpu_game=${GPU_GAME_BUSY_PCT}%x${GPU_GAME_HOLD_TICKS}(cpu>=${GPU_GAME_MIN_CPU_PCT}%) auto_rr=$AUTO_REFRESH_RATE chg_hp=${CHG_HEAT_PROTECT}(${CHG_BATT_TEMP_MC}mC) bypass=${BYPASS_CHARGE_ENABLE}(>=${BYPASS_CHARGE_PCT}%/${BYPASS_CHARGE_EXIT_PCT}%) idle=${IDLE_LOCK_BATT_SAVE_ENABLE}(${IDLE_LOCK_BATT_SAVE_MIN}m)"
}

write_node() {
    _path="$1"
    _val="$2"
    [ "$DRY_RUN" -eq 1 ] && return 0
    [ -w "$_path" ] || return 0
    _cur=""
    read -r _cur < "$_path" 2>/dev/null || [ -n "$_cur" ] || true
    [ "$_cur" = "$_val" ] && return 0
    printf '%s' "$_val" > "$_path" 2>/dev/null || true
}

# Write min/max safely so min <= max always holds
write_freq_pair() {
    _dir="$1"
    _min="$2"
    _max="$3"
    if [ "$ENFORCE_HW_MIN" -eq 1 ]; then
        _cur_max=""
        read -r _cur_max < "$_dir/scaling_max_freq" 2>/dev/null || [ -n "$_cur_max" ] || _cur_max=0
        case "$_cur_max" in ''|*[!0-9]*) _cur_max=0 ;; esac
        if [ "$_max" -ge "$_cur_max" ]; then
            write_node "$_dir/scaling_max_freq" "$_max"
            write_node "$_dir/scaling_min_freq" "$_min"
        else
            write_node "$_dir/scaling_min_freq" "$_min"
            write_node "$_dir/scaling_max_freq" "$_max"
        fi
    else
        write_node "$_dir/scaling_max_freq" "$_max"
    fi
}

min_of() {
    if [ "$1" -le "$2" ]; then printf '%s' "$1"; else printf '%s' "$2"; fi
}

max_of() {
    if [ "$1" -ge "$2" ]; then printf '%s' "$1"; else printf '%s' "$2"; fi
}

pwr_to_hz() {
    case "$1" in
        0) printf '903000000' ;;
        1) printf '834000000' ;;
        2) printf '770000000' ;;
        3) printf '720000000' ;;
        4) printf '680000000' ;;
        5) printf '629000000' ;;
        6) printf '578000000' ;;
        7) printf '500000000' ;;
        8) printf '422000000' ;;
        9) printf '366000000' ;;
        10) printf '310000000' ;;
        *) printf '231000000' ;;
    esac
}

# Zero-fork screen state detection
read_screen_on() {
    _dpms=""
    if read -r _dpms < /sys/class/drm/card0-DSI-1/dpms 2>/dev/null || [ -n "$_dpms" ]; then
        [ "$_dpms" = "On" ] && { SCREEN_ON=1; return; }
        [ "$_dpms" = "Off" ] && { SCREEN_ON=0; return; }
    fi
    _bl=0
    if read -r _bl < /sys/class/backlight/panel0-backlight/brightness 2>/dev/null || [ -n "$_bl" ]; then
        case "$_bl" in ''|*[!0-9]*) SCREEN_ON=1 ;; *) [ "$_bl" -gt 0 ] && SCREEN_ON=1 || SCREEN_ON=0 ;; esac
        return
    fi
    SCREEN_ON=1
}

# Zero-fork GPU busy percentage (format: "31 %")
read_gpu_busy() {
    _gb=""
    read -r _gb < "$KGSL/gpu_busy_percentage" 2>/dev/null || [ -n "$_gb" ] || _gb=0
    _gb="${_gb%% *}"
    _gb="${_gb%\%}"
    case "$_gb" in ''|*[!0-9]*) GPU_BUSY=0 ;; *) GPU_BUSY="$_gb" ;; esac
}

# Zero-fork temperature sampling using verified real sensors (resolved dynamically by type!)
read_temps() {
    _st=""
    read -r _st < /proc/shell-temp 2>/dev/null || [ -n "$_st" ] || _st=""
    case "$_st" in ''|*[!0-9]*) SHELL_MC=0 ;; *)
        if [ "$_st" -ge 1000 ] && [ "$_st" -le 90000 ]; then SHELL_MC="$_st"; else SHELL_MC=0; fi
    ;; esac

    if [ "$SHELL_MC" -eq 0 ] && [ -n "$TZ_SHELL_FRONT" ]; then
        _sf=""
        read -r _sf < "$TZ_SHELL_FRONT" 2>/dev/null || [ -n "$_sf" ] || _sf=""
        case "$_sf" in ''|*[!0-9]*) _sf=0 ;; *)
            if [ "$_sf" -ge 1000 ] && [ "$_sf" -le 90000 ]; then SHELL_MC="$_sf"; fi
        ;; esac
    fi

    SKIN_MSM_MC=0
    if [ -n "$TZ_SKIN_MSM" ]; then
        _sm=""
        read -r _sm < "$TZ_SKIN_MSM" 2>/dev/null || [ -n "$_sm" ] || _sm=""
        case "$_sm" in ''|*[!0-9]*) SKIN_MSM_MC=0 ;; *)
            if [ "$_sm" -ge 1000 ] && [ "$_sm" -le 90000 ]; then SKIN_MSM_MC="$_sm"; fi
        ;; esac
    fi

    _bt=""
    read -r _bt < /sys/class/power_supply/battery/temp 2>/dev/null || [ -n "$_bt" ] || _bt=""
    case "$_bt" in ''|*[!0-9]*) BATT_MC=0 ;; *)
        if [ "$_bt" -ge 0 ] && [ "$_bt" -le 700 ]; then BATT_MC=$(( _bt * 100 )); else BATT_MC=0; fi
    ;; esac
}

# Zero-fork foreground & Oplus game detection
detect_foreground_and_game() {
    FG_PKG=""
    GAME_REASON=""
    GAME_ACTIVE=0

    # Signal 1: Oplus kernel game_opt game_pid
    _gp=""
    if read -r _gp < /proc/game_opt/game_pid 2>/dev/null || [ -n "$_gp" ]; then
        case "$_gp" in
            game_pid=-1*|'') ;;
            game_pid=*)
                _gpid="${_gp#game_pid=}"
                _gpid="${_gpid%% *}"
                case "$_gpid" in
                    ''|*[!0-9]*) ;;
                    *)
                        GAME_ACTIVE=1
                        GAME_REASON="game_opt"
                        read -r FG_PKG < "/proc/$_gpid/cmdline" 2>/dev/null || [ -n "$FG_PKG" ] || true
                        FG_PKG="${FG_PKG%%:*}"
                    ;;
                esac
            ;;
        esac
    fi

    # Signal 2: /proc/oplus_frame_boost/info (GAME FRAME GROUP & all MULTI FRAME GROUP[N] slots)
    if [ -r /proc/oplus_frame_boost/info ]; then
        _sec=""
        _mf_tgid=""
        _mf_last=""
        _gm_tgid=""
        _mf_game_pkg=""
        while IFS= read -r _ln || [ -n "$_ln" ]; do
            case "$_ln" in
                "---- GAME FRAME GROUP ----") _sec="game" ;;
                "---- MULTI FRAME GROUP["*) _sec="multi" ;;
                "---- "*) _sec="" ;;
                *"tgid="*)
                    _t="${_ln#*tgid=}"
                    _t="${_t%% *}"
                    case "$_t" in
                        ''|*[!0-9]*) ;;
                        *)
                            if [ "$_sec" = "game" ] && [ -z "$_gm_tgid" ]; then
                                _gm_tgid="$_t"
                            elif [ "$_sec" = "multi" ] && [ "$_t" != "$_mf_last" ]; then
                                _mf_last="$_t"
                                _mf_tgid="$_t"
                                if [ "$GAME_ACTIVE" -eq 0 ] && [ -z "$_mf_game_pkg" ]; then
                                    _cp=""
                                    read -r _cp < "/proc/$_t/cmdline" 2>/dev/null || [ -n "$_cp" ] || true
                                    _cp="${_cp%%:*}"
                                    case "$GAMES_CACHE" in
                                        *"${NL}${_cp}${NL}"*) _mf_game_pkg="$_cp" ;;
                                    esac
                                fi
                            fi
                        ;;
                    esac
                ;;
            esac
        done < /proc/oplus_frame_boost/info
        if [ -n "$_gm_tgid" ] && [ "$GAME_ACTIVE" -eq 0 ]; then
            GAME_ACTIVE=1
            GAME_REASON="frame_boost_game"
            read -r FG_PKG < "/proc/$_gm_tgid/cmdline" 2>/dev/null || [ -n "$FG_PKG" ] || true
            FG_PKG="${FG_PKG%%:*}"
        elif [ -n "$_mf_game_pkg" ] && [ "$GAME_ACTIVE" -eq 0 ]; then
            GAME_ACTIVE=1
            GAME_REASON="games_list"
            FG_PKG="$_mf_game_pkg"
        elif [ -z "$FG_PKG" ] && [ -n "$_mf_tgid" ]; then
            read -r FG_PKG < "/proc/$_mf_tgid/cmdline" 2>/dev/null || [ -n "$FG_PKG" ] || true
            FG_PKG="${FG_PKG%%:*}"
        fi
    fi

    # Signal 3: games.list match on resolved foreground package
    APP_PROF_MATCH=""
    if [ "$GAME_ACTIVE" -eq 0 ] && [ -n "$FG_PKG" ]; then
        case "$GAMES_CACHE" in
            *"${NL}${FG_PKG}${NL}"*)
                GAME_ACTIVE=1
                GAME_REASON="games_list"
            ;;
        esac
    fi

    # Per-app profile lookup (eco|perf|gaming|batt_save)
    if [ -n "$FG_PKG" ]; then
        case "$APP_PROF_CACHE" in
            *"${NL}${FG_PKG}="*)
                _apr="${APP_PROF_CACHE#*"${NL}${FG_PKG}="}"
                _apr="${_apr%%"${NL}"*}"
                case "$_apr" in
                    eco|perf|gaming|batt_save) APP_PROF_MATCH="$_apr" ;;
                esac
            ;;
        esac
    fi

    FG_EXCL=0
    if [ -n "$FG_PKG" ]; then
        case "$EXCL_CACHE" in
            *"${NL}${FG_PKG}${NL}"*) FG_EXCL=1 ;;
        esac
    fi

    # Signal 4: Sustained heavy 3D GPU heuristic (ignores excluded, pinned apps & low-CPU UI blur)
    if [ "$GAME_ACTIVE" -eq 0 ] && [ -z "$APP_PROF_MATCH" ] && [ "$GPU_GAME_HEURISTIC" -eq 1 ] && [ "$SCREEN_ON" -eq 1 ]; then
        if [ "$FG_EXCL" -eq 0 ] && [ "$GPU_BUSY" -ge "$GPU_GAME_BUSY_PCT" ] && [ "$CPU_LOAD" -ge "$GPU_GAME_MIN_CPU_PCT" ]; then
            GPU_GAME_TICKS=$(( GPU_GAME_TICKS + 1 ))
        else
            GPU_GAME_TICKS=0
        fi
        if [ "$GPU_GAME_TICKS" -ge "$GPU_GAME_HOLD_TICKS" ]; then
            GAME_ACTIVE=1
            GAME_REASON="gpu_heuristic"
        fi
    else
        GPU_GAME_TICKS=0
    fi
}

# Previous /proc/stat totals (aggregate + 8 cores)
PREV_TOT=0; PREV_IDL=0
P0_T=0; P0_I=0; P1_T=0; P1_I=0; P2_T=0; P2_I=0; P3_T=0; P3_I=0
P4_T=0; P4_I=0; P5_T=0; P5_I=0; P6_T=0; P6_I=0; P7_T=0; P7_I=0
CPU_LOAD=0
PEAK_BIG_CORE=0
BIG_CORES_BUSY=0
C0_L=0; C1_L=0; C2_L=0; C3_L=0; C4_L=0; C5_L=0; C6_L=0; C7_L=0

calc_pct() {
    _ct="$1"; _ci="$2"; _pt="$3"; _pi="$4"
    _dt=$(( _ct - _pt ))
    _di=$(( _ci - _pi ))
    if [ "$_pt" -eq 0 ] || [ "$_dt" -le 0 ]; then
        printf '0'
        return
    fi
    _db=$(( _dt - _di ))
    [ "$_db" -lt 0 ] && _db=0
    printf '%s' $(( _db * 100 / _dt ))
}

read_cpu_load() {
    PEAK_BIG_CORE=0
    BIG_CORES_BUSY=0
    _n=0
    while read -r _tag _u _ni _sy _id _io _irq _sirq _st _rest; do
        case "$_tag" in
            cpu)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st ))
                _i=$(( _id + _io ))
                CPU_LOAD="$(calc_pct "$_t" "$_i" "$PREV_TOT" "$PREV_IDL")"
                PREV_TOT="$_t"; PREV_IDL="$_i"
                ;;
            cpu0)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C0_L="$(calc_pct "$_t" "$_i" "$P0_T" "$P0_I")"; P0_T="$_t"; P0_I="$_i" ;;
            cpu1)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C1_L="$(calc_pct "$_t" "$_i" "$P1_T" "$P1_I")"; P1_T="$_t"; P1_I="$_i" ;;
            cpu2)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C2_L="$(calc_pct "$_t" "$_i" "$P2_T" "$P2_I")"; P2_T="$_t"; P2_I="$_i"
                [ "$C2_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C2_L"
                [ "$C2_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            cpu3)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C3_L="$(calc_pct "$_t" "$_i" "$P3_T" "$P3_I")"; P3_T="$_t"; P3_I="$_i"
                [ "$C3_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C3_L"
                [ "$C3_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            cpu4)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C4_L="$(calc_pct "$_t" "$_i" "$P4_T" "$P4_I")"; P4_T="$_t"; P4_I="$_i"
                [ "$C4_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C4_L"
                [ "$C4_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            cpu5)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C5_L="$(calc_pct "$_t" "$_i" "$P5_T" "$P5_I")"; P5_T="$_t"; P5_I="$_i"
                [ "$C5_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C5_L"
                [ "$C5_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            cpu6)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C6_L="$(calc_pct "$_t" "$_i" "$P6_T" "$P6_I")"; P6_T="$_t"; P6_I="$_i"
                [ "$C6_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C6_L"
                [ "$C6_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            cpu7)
                _t=$(( _u + _ni + _sy + _id + _io + _irq + _sirq + _st )); _i=$(( _id + _io ))
                C7_L="$(calc_pct "$_t" "$_i" "$P7_T" "$P7_I")"; P7_T="$_t"; P7_I="$_i"
                [ "$C7_L" -gt "$PEAK_BIG_CORE" ] && PEAK_BIG_CORE="$C7_L"
                [ "$C7_L" -ge "$BURST_CORE_PCT" ] && BIG_CORES_BUSY=$(( BIG_CORES_BUSY + 1 )) ;;
            *) break ;;
        esac
        _n=$(( _n + 1 ))
        [ "$_n" -ge 9 ] && break
    done < /proc/stat
}

# Graduated thermal stage strictly after THROTTLE_T1_MC (40.0°C shell temp) with hysteresis
# Plus optional gentle T1 cap while charging if battery >= CHG_BATT_TEMP_MC (default 38.0°C)
TSTAGE=0
CHG_HEAT_ACTIVE=0
update_thermal_stage() {
    if [ "$CHG_HEAT_PROTECT" -eq 1 ] && { [ "$USB_ONLINE" -eq 1 ] || [ "$BATT_CHARGING" -eq 1 ]; }; then
        if [ "$BATT_MC" -ge "$CHG_BATT_TEMP_MC" ]; then
            CHG_HEAT_ACTIVE=1
        elif [ "$CHG_HEAT_ACTIVE" -eq 1 ] && [ "$BATT_MC" -le $(( CHG_BATT_TEMP_MC - 1500 )) ]; then
            CHG_HEAT_ACTIVE=0
        fi
    else
        CHG_HEAT_ACTIVE=0
    fi

    if [ "$SHELL_MC" -ge "$THROTTLE_T4_MC" ] || \
       [ "$SKIN_MSM_MC" -ge "$SAFETY_SKIN_MSM_MC" ] || \
       [ "$BATT_MC" -ge "$SAFETY_BATTERY_MC" ]; then
        TSTAGE=4
        return
    fi

    _target=0
    if [ "$SHELL_MC" -ge "$THROTTLE_T3_MC" ]; then
        _target=3
    elif [ "$SHELL_MC" -ge "$THROTTLE_T2_MC" ]; then
        _target=2
    elif [ "$SHELL_MC" -ge "$THROTTLE_T1_MC" ] || [ "$CHG_HEAT_ACTIVE" -eq 1 ]; then
        _target=1
    fi

    if [ "$_target" -ge "$TSTAGE" ]; then
        TSTAGE="$_target"
    else
        # Step down only when temp drops below threshold - hysteresis
        case "$TSTAGE" in
            4)
                if [ "$SHELL_MC" -le $(( THROTTLE_T4_MC - THROTTLE_HYST_MC )) ] && \
                   [ "$SKIN_MSM_MC" -le $(( SAFETY_SKIN_MSM_MC - 2000 )) ] && \
                   [ "$BATT_MC" -le $(( SAFETY_BATTERY_MC - 1500 )) ]; then
                    TSTAGE=3
                fi ;;
            3)
                [ "$SHELL_MC" -le $(( THROTTLE_T3_MC - THROTTLE_HYST_MC )) ] && TSTAGE=2 ;;
            2)
                [ "$SHELL_MC" -le $(( THROTTLE_T2_MC - THROTTLE_HYST_MC )) ] && TSTAGE=1 ;;
            1)
                if [ "$CHG_HEAT_ACTIVE" -eq 0 ] && [ "$SHELL_MC" -le $(( THROTTLE_T1_MC - THROTTLE_HYST_MC )) ]; then
                    TSTAGE=0
                fi ;;
        esac
    fi
}

# Battery, idle-lock, DT2W wake, and bypass charging state
MMI_CHG_NODE="/sys/class/oplus_chg/battery/mmi_charging_enable"
USB_ONLINE_NODE="/sys/class/power_supply/usb/online"
BATT_PCT=100
BATT_STATUS="Unknown"
BATT_CHARGING=0
USB_ONLINE=0
BATT_CURR_MA=0
BATT_SAVE_ACTIVE=0
BYPASS_ACTIVE=0
LAST_BYPASS_SYNC=""

NOW_UP=0
PREV_SCREEN_ON=1
LOCK_START_SEC=0
LOCKED_ELAPSED_SEC=0
IDLE_BATT_SAVE_ACTIVE=0
DT2W_WAKE_ECO_HOLD=0

read_uptime_sec() {
    _up=""
    read -r _up _rest < /proc/uptime 2>/dev/null || [ -n "$_up" ] || _up=""
    _up="${_up%%.*}"
    case "$_up" in ''|*[!0-9]*) ;; *) NOW_UP="$_up" ;; esac
}

read_battery() {
    _bc=""
    read -r _bc < /sys/class/power_supply/battery/capacity 2>/dev/null || [ -n "$_bc" ] || _bc=""
    case "$_bc" in ''|*[!0-9]*) ;; *) BATT_PCT="$_bc" ;; esac

    _bs=""
    read -r _bs < /sys/class/power_supply/battery/status 2>/dev/null || [ -n "$_bs" ] || _bs=""
    case "$_bs" in
        Charging|Full) BATT_STATUS="$_bs"; BATT_CHARGING=1 ;;
        Discharging|"Not charging") BATT_STATUS="$_bs"; BATT_CHARGING=0 ;;
        *) BATT_STATUS="${_bs:-Unknown}"; BATT_CHARGING=0 ;;
    esac

    _uo=""
    read -r _uo < "$USB_ONLINE_NODE" 2>/dev/null || [ -n "$_uo" ] || _uo=""
    case "$_uo" in
        1) USB_ONLINE=1 ;;
        *) USB_ONLINE=0 ;;
    esac

    _cn=""
    read -r _cn < /sys/class/power_supply/battery/current_now 2>/dev/null || [ -n "$_cn" ] || _cn=""
    case "$_cn" in
        ''|'-'|*[!0-9-]*) ;;
        *) BATT_CURR_MA="$_cn" ;;
    esac
}

update_idle_lock_state() {
    if [ "$SCREEN_ON" -eq 0 ]; then
        if [ "$PREV_SCREEN_ON" -eq 1 ] || [ "$LOCK_START_SEC" -eq 0 ]; then
            LOCK_START_SEC="$NOW_UP"
            IDLE_BATT_SAVE_ACTIVE=0
            DT2W_WAKE_ECO_HOLD=0
        fi
        LOCKED_ELAPSED_SEC=$(( NOW_UP - LOCK_START_SEC ))
        [ "$LOCKED_ELAPSED_SEC" -lt 0 ] && LOCKED_ELAPSED_SEC=0
        if [ "$IDLE_LOCK_BATT_SAVE_ENABLE" -eq 1 ] && \
           [ "$LOCKED_ELAPSED_SEC" -ge $(( IDLE_LOCK_BATT_SAVE_MIN * 60 )) ]; then
            if [ "$IDLE_BATT_SAVE_ACTIVE" -eq 0 ]; then
                IDLE_BATT_SAVE_ACTIVE=1
                log_msg 1 "idle-lock >= ${IDLE_LOCK_BATT_SAVE_MIN}m (${LOCKED_ELAPSED_SEC}s) -> activating battery conservation"
            fi
        else
            IDLE_BATT_SAVE_ACTIVE=0
        fi
    else
        if [ "$PREV_SCREEN_ON" -eq 0 ]; then
            _was_idle_bs="$IDLE_BATT_SAVE_ACTIVE"
            _was_locked_s="$LOCKED_ELAPSED_SEC"
            IDLE_BATT_SAVE_ACTIVE=0
            LOCK_START_SEC=0
            LOCKED_ELAPSED_SEC=0
            if [ "$DT2W_ECO_WAKE" -eq 1 ] && [ "$MODE" = "auto" ]; then
                DT2W_WAKE_ECO_HOLD=2
                LOW_HOLD=0
                if [ "$_was_idle_bs" -eq 1 ]; then
                    log_msg 1 "wake/DT2W after ${_was_locked_s}s idle-lock -> switching immediately to eco"
                fi
            fi
        fi
    fi
    PREV_SCREEN_ON="$SCREEN_ON"
}

update_batt_save() {
    if [ "$BATT_SAVE_ENABLE" -eq 0 ]; then
        BATT_SAVE_ACTIVE=0
        return
    fi
    if [ "$BATT_SAVE_SKIP_CHARGING" -eq 1 ] && { [ "$BATT_CHARGING" -eq 1 ] || [ "$USB_ONLINE" -eq 1 ]; }; then
        BATT_SAVE_ACTIVE=0
        return
    fi
    if [ "$BATT_PCT" -gt 0 ] && [ "$BATT_PCT" -le "$BATT_SAVE_PCT" ]; then
        BATT_SAVE_ACTIVE=1
    elif [ "$BATT_SAVE_ACTIVE" -eq 1 ] && [ "$BATT_PCT" -ge "$BATT_SAVE_EXIT_PCT" ]; then
        BATT_SAVE_ACTIVE=0
    fi
}

update_bypass_charge() {
    # Only enable OxygenOS native bypass_charge_state=1 when actively bypassing on AC.
    # Writing 1 while unplugged or below threshold pops a bogus "Bypass Charging ON" notification on reboot.
    if [ "$BYPASS_CHARGE_ENABLE" -eq 0 ] || [ "$USB_ONLINE" -eq 0 ]; then
        if [ "$BYPASS_ACTIVE" -eq 1 ]; then
            BYPASS_ACTIVE=0
            write_node "$MMI_CHG_NODE" "1"
            if [ "$DRY_RUN" -eq 0 ]; then
                settings put system bypass_charge_state 0 >/dev/null 2>&1 || true
            fi
            LAST_BYPASS_SYNC="0"
            log_msg 1 "bypass charging off (enable=$BYPASS_CHARGE_ENABLE usb=$USB_ONLINE batt=${BATT_PCT}%)"
        else
            write_node "$MMI_CHG_NODE" "1"
            if [ "$DRY_RUN" -eq 0 ] && [ "$LAST_BYPASS_SYNC" != "0" ]; then
                settings put system bypass_charge_state 0 >/dev/null 2>&1 || true
                LAST_BYPASS_SYNC="0"
            fi
        fi
        return
    fi

    if [ "$BATT_PCT" -ge "$BYPASS_CHARGE_PCT" ]; then
        if [ "$BYPASS_ACTIVE" -eq 0 ]; then
            BYPASS_ACTIVE=1
            write_node "$MMI_CHG_NODE" "0"
            if [ "$DRY_RUN" -eq 0 ]; then
                settings put system bypass_charge_value "$BYPASS_CHARGE_PCT" >/dev/null 2>&1 || true
                settings put system bypass_charge_state 1 >/dev/null 2>&1 || true
                LAST_BYPASS_SYNC="1"
            fi
            log_msg 1 "bypass charging ENGAGED at ${BATT_PCT}% (target >=${BYPASS_CHARGE_PCT}%, running on AC)"
        else
            write_node "$MMI_CHG_NODE" "0"
        fi
    elif [ "$BYPASS_ACTIVE" -eq 1 ] && [ "$BATT_PCT" -le "$BYPASS_CHARGE_EXIT_PCT" ]; then
        BYPASS_ACTIVE=0
        write_node "$MMI_CHG_NODE" "1"
        if [ "$DRY_RUN" -eq 0 ]; then
            settings put system bypass_charge_state 0 >/dev/null 2>&1 || true
            LAST_BYPASS_SYNC="0"
        fi
        log_msg 1 "bypass charging resumed normal charge at ${BATT_PCT}% (<= ${BYPASS_CHARGE_EXIT_PCT}%)"
    fi
}

persist_mode_auto() {
    MODE="auto"
    [ "$DRY_RUN" -eq 1 ] && return 0
    if [ -r "$CONFIG_FILE" ]; then
        if grep -q "^MODE=" "$CONFIG_FILE" 2>/dev/null; then
            sed "s/^MODE=.*/MODE=auto/" "$CONFIG_FILE" > "$CONFIG_FILE.tmp" 2>/dev/null && \
                mv -f "$CONFIG_FILE.tmp" "$CONFIG_FILE" 2>/dev/null || rm -f "$CONFIG_FILE.tmp" 2>/dev/null
        else
            printf '\nMODE=auto\n' >> "$CONFIG_FILE" 2>/dev/null || true
        fi
    fi
    log_msg 1 "cooldown target reached (${SHELL_MC}mC <= ${COOLDOWN_AUTO_EXIT_MC}mC), returning to auto"
}

# Optional Android notification alerts (disabled by default: NOTIFY_EVENTS=0)
post_notify() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    [ "$NOTIFY_EVENTS" -eq 1 ] || return 0
    cmd notification post -t "NEXORA ENGINE X" nexora_event "$1" >/dev/null 2>&1 || \
        cmd notification post -t "$1" flux_event "$2" >/dev/null 2>&1 || true
}

# Read OxygenOS built-in 80% Charge Limit setting for smart WebUI warning
REG_CHG_EN=0
REG_CHG_LVL=80
read_reg_chg_prot() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    _re="$(settings get system regular_charge_protection_switch_state 2>/dev/null)"
    _rl="$(settings get system regular_charge_protection_open_power_level 2>/dev/null)"
    case "$_re" in 1) REG_CHG_EN=1 ;; *) REG_CHG_EN=0 ;; esac
    case "$_rl" in ''|*[!0-9]*) REG_CHG_LVL=80 ;; *) REG_CHG_LVL="$_rl" ;; esac
}

# Auto Refresh Rate Sync (drops peak_refresh_rate to 60Hz in batt_save/cooldown)
ORIG_RR_FILE="$RUNTIME_DIR/orig_peak_rr"
RR_APPLIED=""
update_refresh_rate() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    if [ "$AUTO_REFRESH_RATE" -eq 0 ] || [ "$MODE" = "stock" ]; then
        restore_refresh_rate
        return
    fi
    _want=""
    case "$PROFILE" in
        batt_save) _want="${BATT_SAVE_REFRESH_HZ}.0" ;;
        cooldown) _want="${COOL_REFRESH_HZ}.0" ;;
    esac
    if [ -n "$_want" ]; then
        if [ -z "$RR_APPLIED" ] && [ ! -f "$ORIG_RR_FILE" ]; then
            _cur_rr="$(settings get system peak_refresh_rate 2>/dev/null)"
            case "$_cur_rr" in ''|null) _cur_rr="null" ;; esac
            printf '%s' "$_cur_rr" > "$ORIG_RR_FILE" 2>/dev/null || true
        fi
        if [ "$RR_APPLIED" != "$_want" ]; then
            settings put system peak_refresh_rate "$_want" >/dev/null 2>&1 || true
            RR_APPLIED="$_want"
            log_msg 1 "auto refresh rate set to ${RR_APPLIED}Hz (profile=$PROFILE)"
        fi
    elif [ -n "$RR_APPLIED" ] || [ -f "$ORIG_RR_FILE" ]; then
        restore_refresh_rate
    fi
}

# Persistent Time-in-Mode counters (seconds)
ST_ECO=0; ST_PERF=0; ST_GAMING=0; ST_BATT_SAVE=0; ST_COOLDOWN=0; ST_SLEEP=0
LAST_STAT_UP=0
load_stats() {
    [ -r "$STATS_FILE" ] || return 0
    while IFS='=' read -r _sk _sv || [ -n "$_sk" ]; do
        case "$_sv" in ''|*[!0-9]*) continue ;; esac
        case "$_sk" in
            eco) ST_ECO="$_sv" ;;
            perf) ST_PERF="$_sv" ;;
            gaming) ST_GAMING="$_sv" ;;
            batt_save) ST_BATT_SAVE="$_sv" ;;
            cooldown) ST_COOLDOWN="$_sv" ;;
            screen_off) ST_SLEEP="$_sv" ;;
        esac
    done < "$STATS_FILE"
}
save_stats() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    _tmp="$STATS_FILE.tmp"
    {
        echo "eco=$ST_ECO"
        echo "perf=$ST_PERF"
        echo "gaming=$ST_GAMING"
        echo "batt_save=$ST_BATT_SAVE"
        echo "cooldown=$ST_COOLDOWN"
        echo "screen_off=$ST_SLEEP"
    } > "$_tmp" 2>/dev/null && mv -f "$_tmp" "$STATS_FILE" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
}
record_stats() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    if [ "$LAST_STAT_UP" -eq 0 ]; then
        LAST_STAT_UP="$NOW_UP"
        return
    fi
    _dt=$(( NOW_UP - LAST_STAT_UP ))
    LAST_STAT_UP="$NOW_UP"
    if [ "$_dt" -le 0 ] || [ "$_dt" -gt 300 ]; then
        return
    fi
    case "$PROFILE" in
        eco) ST_ECO=$(( ST_ECO + _dt )) ;;
        perf) ST_PERF=$(( ST_PERF + _dt )) ;;
        gaming) ST_GAMING=$(( ST_GAMING + _dt )) ;;
        batt_save) ST_BATT_SAVE=$(( ST_BATT_SAVE + _dt )) ;;
        cooldown) ST_COOLDOWN=$(( ST_COOLDOWN + _dt )) ;;
        screen_off) ST_SLEEP=$(( ST_SLEEP + _dt )) ;;
    esac
}

# Decide profile & effective frequencies
PROFILE="eco"
LOW_HOLD=0
GPU_GAME_TICKS=0
TG_P0="$ECO_MAX_P0"; TG_P2="$ECO_MAX_P2"; TG_P5="$ECO_MAX_P5"; TG_P7="$ECO_MAX_P7"; TG_GPU="$ECO_GPU_MAX_PWRLEVEL"

decide_profile() {
    if [ "$MODE" = "cooldown" ] && [ "$COOLDOWN_AUTO_EXIT_MC" -gt 0 ] && \
       [ "$SHELL_MC" -gt 0 ] && [ "$SHELL_MC" -le "$COOLDOWN_AUTO_EXIT_MC" ]; then
        persist_mode_auto
    fi

    case "$MODE" in
        stock)
            PROFILE="stock"
            TG_P0="$HW_MAX_P0"; TG_P2="$HW_MAX_P2"; TG_P5="$HW_MAX_P5"; TG_P7="$HW_MAX_P7"; TG_GPU="$GPU_MAX_PWRLEVEL"
            return ;;
        eco)
            PROFILE="eco" ;;
        perf)
            PROFILE="perf" ;;
        gaming)
            PROFILE="gaming" ;;
        batt_save)
            PROFILE="batt_save" ;;
        cooldown)
            PROFILE="cooldown" ;;
        auto)
            if [ "$SCREEN_ON" -eq 0 ]; then
                if [ "$IDLE_BATT_SAVE_ACTIVE" -eq 1 ]; then
                    PROFILE="batt_save"
                else
                    PROFILE="screen_off"
                fi
                LOW_HOLD=0
            elif [ "$BATT_SAVE_ACTIVE" -eq 1 ]; then
                PROFILE="batt_save"
                LOW_HOLD=0
                DT2W_WAKE_ECO_HOLD=0
            elif [ "$DT2W_WAKE_ECO_HOLD" -gt 0 ] && [ "$GAME_ACTIVE" -eq 0 ]; then
                PROFILE="eco"
                DT2W_WAKE_ECO_HOLD=$(( DT2W_WAKE_ECO_HOLD - 1 ))
                LOW_HOLD=0
            elif [ "$GAME_ACTIVE" -eq 1 ] && [ "$GAME_REASON" != "gpu_heuristic" ]; then
                PROFILE="gaming"
                LOW_HOLD=0
                DT2W_WAKE_ECO_HOLD=0
            elif [ -n "$APP_PROF_MATCH" ]; then
                PROFILE="$APP_PROF_MATCH"
                LOW_HOLD=0
                DT2W_WAKE_ECO_HOLD=0
            elif [ "$GAME_ACTIVE" -eq 1 ]; then
                PROFILE="gaming"
                LOW_HOLD=0
                DT2W_WAKE_ECO_HOLD=0
            elif [ "$CPU_LOAD" -ge "$HIGH_LOAD_PCT" ] || [ "$BIG_CORES_BUSY" -ge 2 ] || { [ "$FG_EXCL" -eq 0 ] && [ "$GPU_BUSY" -ge "$GPU_HIGH_LOAD_PCT" ]; }; then
                PROFILE="perf"
                LOW_HOLD=0
            elif [ "$PROFILE" = "perf" ]; then
                if [ "$CPU_LOAD" -lt "$LOW_LOAD_EXIT_PCT" ] && [ "$GPU_BUSY" -lt 45 ] && [ "$BIG_CORES_BUSY" -lt 2 ]; then
                    LOW_HOLD=$(( LOW_HOLD + 1 ))
                    if [ "$LOW_HOLD" -ge "$EXIT_HOLD_TICKS" ]; then
                        PROFILE="eco"
                        LOW_HOLD=0
                    fi
                else
                    LOW_HOLD=0
                fi
            else
                PROFILE="eco"
                LOW_HOLD=0
            fi
            ;;
    esac

    case "$PROFILE" in
        screen_off)
            TG_P0="$SOFF_MAX_P0"; TG_P2="$SOFF_MAX_P2"; TG_P5="$SOFF_MAX_P5"; TG_P7="$SOFF_MAX_P7"; TG_GPU="$SOFF_GPU_MAX_PWRLEVEL"
            if [ "$BATT_SAVE_ACTIVE" -eq 1 ]; then
                TG_P0="$(min_of "$TG_P0" "$BATT_SAVE_MAX_P0")"
                TG_P2="$(min_of "$TG_P2" "$BATT_SAVE_MAX_P2")"
                TG_P5="$(min_of "$TG_P5" "$BATT_SAVE_MAX_P5")"
                TG_P7="$(min_of "$TG_P7" "$BATT_SAVE_MAX_P7")"
                TG_GPU="$(max_of "$TG_GPU" "$BATT_SAVE_GPU_MAX_PWRLEVEL")"
            fi ;;
        batt_save)
            TG_P0="$BATT_SAVE_MAX_P0"; TG_P2="$BATT_SAVE_MAX_P2"; TG_P5="$BATT_SAVE_MAX_P5"; TG_P7="$BATT_SAVE_MAX_P7"; TG_GPU="$BATT_SAVE_GPU_MAX_PWRLEVEL" ;;
        cooldown)
            TG_P0="$COOL_MAX_P0"; TG_P2="$COOL_MAX_P2"; TG_P5="$COOL_MAX_P5"; TG_P7="$COOL_MAX_P7"; TG_GPU="$COOL_GPU_MAX_PWRLEVEL" ;;
        eco)
            TG_P0="$ECO_MAX_P0"; TG_P2="$ECO_MAX_P2"; TG_P5="$ECO_MAX_P5"; TG_P7="$ECO_MAX_P7"; TG_GPU="$ECO_GPU_MAX_PWRLEVEL" ;;
        perf|gaming)
            TG_P0="$HW_MAX_P0"; TG_P2="$HW_MAX_P2"; TG_P5="$HW_MAX_P5"; TG_P7="$HW_MAX_P7"; TG_GPU="$GPU_MAX_PWRLEVEL" ;;
    esac

    # Apply graduated thermal ceiling strictly when TSTAGE >= 1 (>=40.0°C)
    case "$TSTAGE" in
        1)
            TG_P0="$(min_of "$TG_P0" "$T1_MAX_P0")"
            TG_P2="$(min_of "$TG_P2" "$T1_MAX_P2")"
            TG_P5="$(min_of "$TG_P5" "$T1_MAX_P5")"
            TG_P7="$(min_of "$TG_P7" "$T1_MAX_P7")"
            TG_GPU="$(max_of "$TG_GPU" "$T1_GPU_MAX_PWRLEVEL")" ;;
        2)
            TG_P0="$(min_of "$TG_P0" "$T2_MAX_P0")"
            TG_P2="$(min_of "$TG_P2" "$T2_MAX_P2")"
            TG_P5="$(min_of "$TG_P5" "$T2_MAX_P5")"
            TG_P7="$(min_of "$TG_P7" "$T2_MAX_P7")"
            TG_GPU="$(max_of "$TG_GPU" "$T2_GPU_MAX_PWRLEVEL")" ;;
        3)
            TG_P0="$(min_of "$TG_P0" "$T3_MAX_P0")"
            TG_P2="$(min_of "$TG_P2" "$T3_MAX_P2")"
            TG_P5="$(min_of "$TG_P5" "$T3_MAX_P5")"
            TG_P7="$(min_of "$TG_P7" "$T3_MAX_P7")"
            TG_GPU="$(max_of "$TG_GPU" "$T3_GPU_MAX_PWRLEVEL")" ;;
        4)
            TG_P0="$(min_of "$TG_P0" "$T4_MAX_P0")"
            TG_P2="$(min_of "$TG_P2" "$T4_MAX_P2")"
            TG_P5="$(min_of "$TG_P5" "$T4_MAX_P5")"
            TG_P7="$(min_of "$TG_P7" "$T4_MAX_P7")"
            TG_GPU="$(max_of "$TG_GPU" "$T4_GPU_MAX_PWRLEVEL")" ;;
    esac
}

# Tune a cluster's governor dynamically (supports both UAG and schedutil).
tune_cluster_gov() {
    _pol="$1"; _soft="$2"; _hload="$3"; _hfreq="$4"; _tl="$5"; _up="$6"; _dn="$7"; _srate="$8"
    if [ -d "$_pol/uag" ]; then
        write_node "$_pol/uag/soft_limit_freq" "$_soft"
        write_node "$_pol/uag/hispeed_load" "$_hload"
        write_node "$_pol/uag/hispeed_freq" "$_hfreq"
        write_node "$_pol/uag/target_loads" "$_tl"
        write_node "$_pol/uag/up_rate_limit_us" "$_up"
        write_node "$_pol/uag/down_rate_limit_us" "$_dn"
    elif [ -d "$_pol/schedutil" ]; then
        write_node "$_pol/schedutil/rate_limit_us" "$_srate"
    fi
}

apply_stock_defaults() {
    write_freq_pair "$P0" "$HW_MIN_P0" "$HW_MAX_P0"
    write_freq_pair "$P2" "$HW_MIN_P2" "$HW_MAX_P2"
    write_freq_pair "$P5" "$HW_MIN_P5" "$HW_MAX_P5"
    write_freq_pair "$P7" "$HW_MIN_P7" "$HW_MAX_P7"
    write_node "$WALT/sched_fmax_cap" "1804800	2707200	2707200	3187200"
    write_node "$WALT/sched_upmigrate" "95	95	95"
    write_node "$WALT/sched_downmigrate" "85	85	85"
    write_node "$WALT/input_boost/input_boost_freq" "1344000	0	0	0	0	0	0	0"
    write_node "$WALT/input_boost/input_boost_ms" "100"
    write_node "/sys/module/cpufreq_bouncing/parameters/enable" "1"
    write_node "/proc/game_opt/disable_cpufreq_limit" "0"
    write_node "$CORE5/min_cpus" "0"
    write_node "$CORE7/min_cpus" "0"
    write_node "$KGSL/min_pwrlevel" "$GPU_MIN_PWRLEVEL"
    write_node "$KGSL/max_pwrlevel" "$GPU_MAX_PWRLEVEL"
    write_node "$KGSL/devfreq/min_freq" "$GPU_HW_MIN_HZ"
    write_node "$KGSL/devfreq/max_freq" "$GPU_HW_MAX_HZ"
    write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
    write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
    tune_cluster_gov "$P0" "$HW_MAX_P0" "90" "1344000" "80" "1000" "1000" "1000"
    tune_cluster_gov "$P2" "$HW_MAX_P2" "90" "1612800" "80 2188800:95" "1000" "1000" "1000"
    tune_cluster_gov "$P5" "$HW_MAX_P5" "90" "1612800" "80 2188800:95" "1000" "1000" "1000"
    tune_cluster_gov "$P7" "$HW_MAX_P7" "90" "1478400" "80 2112000:95" "1000" "1000" "1000"
}

apply_state() {
    _force_all="$1"
    if [ "$PROFILE" = "stock" ]; then
        [ "$_force_all" -eq 1 ] && apply_stock_defaults
        return
    fi

    # 1. Core CPU/GPU frequency range (min ALWAYS hardware least when ENFORCE_HW_MIN=1)
    write_freq_pair "$P0" "$HW_MIN_P0" "$TG_P0"
    write_freq_pair "$P2" "$HW_MIN_P2" "$TG_P2"
    write_freq_pair "$P5" "$HW_MIN_P5" "$TG_P5"
    write_freq_pair "$P7" "$HW_MIN_P7" "$TG_P7"

    _gpu_max_hz="$(pwr_to_hz "$TG_GPU")"
    write_node "$KGSL/min_pwrlevel" "$GPU_MIN_PWRLEVEL"
    write_node "$KGSL/max_pwrlevel" "$TG_GPU"
    write_node "$KGSL/devfreq/min_freq" "$GPU_HW_MIN_HZ"
    write_node "$KGSL/devfreq/max_freq" "$_gpu_max_hz"

    # WALT soft fmax cap & UAG soft limits across all 4 clusters (0=p0, 1=p2, 2=p5, 3=p7)
    write_node "$WALT/sched_fmax_cap" "$TG_P0	$TG_P2	$TG_P5	$TG_P7"
    write_node "$P0/uag/soft_limit_freq" "$TG_P0"
    write_node "$P2/uag/soft_limit_freq" "$TG_P2"
    write_node "$P5/uag/soft_limit_freq" "$TG_P5"
    write_node "$P7/uag/soft_limit_freq" "$TG_P7"

    # Safety thermal override toggles
    if [ "$TSTAGE" -eq 0 ] && [ "$PROFILE" = "gaming" ]; then
        write_node "/proc/game_opt/disable_cpufreq_limit" "1"
    else
        write_node "/proc/game_opt/disable_cpufreq_limit" "0"
    fi
    if [ "$TSTAGE" -eq 0 ] && [ "$PROFILE" != "batt_save" ] && [ "$PROFILE" != "cooldown" ]; then
        write_node "/sys/module/cpufreq_bouncing/parameters/enable" "0"
    else
        write_node "/sys/module/cpufreq_bouncing/parameters/enable" "1"
    fi

    [ "$_force_all" -eq 0 ] && return

    # 2. Scheduler, core_ctl, uclamp, governor, and input boost tuning (on profile transitions)
    case "$PROFILE" in
        screen_off)
            write_node "$CORE5/min_cpus" "0"
            write_node "$CORE7/min_cpus" "0"
            write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
            write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "95	95	95"
                write_node "$WALT/sched_downmigrate" "85	85	85"
                tune_cluster_gov "$P0" "$TG_P0" "95" "902400" "90" "4000" "500" "4000"
                tune_cluster_gov "$P2" "$TG_P2" "95" "1075200" "90" "4000" "500" "4000"
                tune_cluster_gov "$P5" "$TG_P5" "95" "1075200" "90" "4000" "500" "4000"
                tune_cluster_gov "$P7" "$TG_P7" "95" "1132800" "90 1478400:95" "4000" "500" "4000"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "0	0	0	0	0	0	0	0"
                write_node "$WALT/input_boost/input_boost_ms" "0"
            fi
            ;;
        batt_save)
            write_node "$CORE5/min_cpus" "0"
            write_node "$CORE7/min_cpus" "0"
            write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
            write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "98	98	98"
                write_node "$WALT/sched_downmigrate" "90	90	90"
                tune_cluster_gov "$P0" "$TG_P0" "95" "787200" "90" "4000" "500" "4000"
                tune_cluster_gov "$P2" "$TG_P2" "95" "960000" "90" "4000" "500" "4000"
                tune_cluster_gov "$P5" "$TG_P5" "95" "844800" "90" "4000" "500" "4000"
                tune_cluster_gov "$P7" "$TG_P7" "95" "787200" "90" "4000" "500" "4000"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "0	0	0	0	0	0	0	0"
                write_node "$WALT/input_boost/input_boost_ms" "0"
            fi
            ;;
        cooldown)
            write_node "$CORE5/min_cpus" "0"
            write_node "$CORE7/min_cpus" "0"
            write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
            write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "98	98	98"
                write_node "$WALT/sched_downmigrate" "90	90	90"
                tune_cluster_gov "$P0" "$TG_P0" "98" "556800" "95" "5000" "300" "5000"
                tune_cluster_gov "$P2" "$TG_P2" "98" "729600" "95" "5000" "300" "5000"
                tune_cluster_gov "$P5" "$TG_P5" "98" "614400" "95" "5000" "300" "5000"
                tune_cluster_gov "$P7" "$TG_P7" "98" "576000" "95" "5000" "300" "5000"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "0	0	0	0	0	0	0	0"
                write_node "$WALT/input_boost/input_boost_ms" "0"
            fi
            ;;
        eco)
            write_node "$CORE5/min_cpus" "0"
            write_node "$CORE7/min_cpus" "0"
            write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
            write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "75	80	85"
                write_node "$WALT/sched_downmigrate" "65	70	75"
                tune_cluster_gov "$P0" "$TG_P0" "85" "1132800" "80 1459200:90" "1500" "1000" "2000"
                tune_cluster_gov "$P2" "$TG_P2" "85" "1286400" "80 1612800:90" "1500" "1000" "2000"
                tune_cluster_gov "$P5" "$TG_P5" "85" "1286400" "80 1612800:90" "1500" "1000" "2000"
                tune_cluster_gov "$P7" "$TG_P7" "85" "1248000" "80 1824000:95" "1500" "1000" "2000"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "1459200	1459200	1190400	0	0	0	0	0"
                write_node "$WALT/input_boost/input_boost_ms" "80"
            fi
            ;;
        perf)
            write_node "$CORE5/min_cpus" "1"
            write_node "$CORE7/min_cpus" "0"
            if [ "$TSTAGE" -le 1 ]; then
                write_node "$TOP_APP_CTL/cpu.uclamp.min" "10.00"
                write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "1"
            else
                write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
                write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            fi
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "65	70	75"
                write_node "$WALT/sched_downmigrate" "55	60	65"
                tune_cluster_gov "$P0" "$TG_P0" "75" "1344000" "70 1459200:80 1804800:90" "1000" "2000" "1000"
                tune_cluster_gov "$P2" "$TG_P2" "75" "1612800" "70 1612800:80 2188800:90" "1000" "2000" "1000"
                tune_cluster_gov "$P5" "$TG_P5" "75" "1612800" "70 1612800:80 2188800:90" "1000" "2000" "1000"
                tune_cluster_gov "$P7" "$TG_P7" "75" "1478400" "70 1824000:80 2496000:90" "1000" "2000" "1000"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "1689600	1689600	1612800	1612800	0	0	0	0"
                write_node "$WALT/input_boost/input_boost_ms" "100"
            fi
            ;;
        gaming)
            if [ "$TSTAGE" -le 1 ]; then
                write_node "$CORE5/min_cpus" "2"
                write_node "$CORE7/min_cpus" "1"
                write_node "$TOP_APP_CTL/cpu.uclamp.min" "20.00"
                write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "1"
            else
                write_node "$CORE5/min_cpus" "0"
                write_node "$CORE7/min_cpus" "0"
                write_node "$TOP_APP_CTL/cpu.uclamp.min" "0.00"
                write_node "$TOP_APP_CTL/cpu.uclamp.latency_sensitive" "0"
            fi
            if [ "$TUNE_SCHED" -eq 1 ]; then
                write_node "$WALT/sched_upmigrate" "55	60	65"
                write_node "$WALT/sched_downmigrate" "45	50	55"
                tune_cluster_gov "$P0" "$TG_P0" "70" "1574400" "65 1459200:75 1920000:85" "500" "4000" "500"
                tune_cluster_gov "$P2" "$TG_P2" "70" "1824000" "65 1824000:75 2438400:85" "500" "4000" "500"
                tune_cluster_gov "$P5" "$TG_P5" "70" "1824000" "65 1824000:75 2438400:85" "500" "4000" "500"
                tune_cluster_gov "$P7" "$TG_P7" "70" "1708800" "65 1824000:75 2496000:85" "500" "4000" "500"
            fi
            if [ "$TUNE_INPUT_BOOST" -eq 1 ]; then
                write_node "$WALT/input_boost/input_boost_freq" "1804800	1804800	1824000	1824000	1824000	1708800	1708800	1478400"
                write_node "$WALT/input_boost/input_boost_ms" "120"
            fi
            ;;
    esac
}

json_escape() {
    _je="$1"
    case "$_je" in
        *\\*|*'"'*)
            _je_out=""
            while [ -n "$_je" ]; do
                _je_c="${_je%"${_je#?}"}"
                _je="${_je#?}"
                case "$_je_c" in
                    \\) _je_out="${_je_out}\\\\ " ; _je_out="${_je_out% }" ;;
                    '"') _je_out="${_je_out}\\\"" ;;
                    *) _je_out="${_je_out}${_je_c}" ;;
                esac
            done
            printf '%s' "$_je_out"
        ;;
        *) printf '%s' "$_je" ;;
    esac
}

build_status_json() {
    _p0_min="$(read_line "$P0/scaling_min_freq")"; _p0_max="$(read_line "$P0/scaling_max_freq")"; _p0_cur="$(read_line "$P0/scaling_cur_freq")"
    _p2_min="$(read_line "$P2/scaling_min_freq")"; _p2_max="$(read_line "$P2/scaling_max_freq")"; _p2_cur="$(read_line "$P2/scaling_cur_freq")"
    _p5_min="$(read_line "$P5/scaling_min_freq")"; _p5_max="$(read_line "$P5/scaling_max_freq")"; _p5_cur="$(read_line "$P5/scaling_cur_freq")"
    _p7_min="$(read_line "$P7/scaling_min_freq")"; _p7_max="$(read_line "$P7/scaling_max_freq")"; _p7_cur="$(read_line "$P7/scaling_cur_freq")"
    _g_cur="$(read_line "$KGSL/devfreq/cur_freq")"
    _g_max="$(read_line "$KGSL/devfreq/max_freq")"
    _g_min="$(read_line "$KGSL/devfreq/min_freq")"
    _safe_pkg="$(printf '%s' "$FG_PKG" | tr -cd 'A-Za-z0-9._-')"
    _now="$(date +%s 2>/dev/null || echo 0)"
    _pid="$$"
    [ "$DRY_RUN" -eq 1 ] && _pid="0"
    printf '{\n'
    printf '  "pid": %s,\n' "$_pid"
    printf '  "ts": %s,\n' "$_now"
    printf '  "device": "OPD2403",\n'
    printf '  "mode": "%s",\n' "$MODE"
    printf '  "profile": "%s",\n' "$PROFILE"
    printf '  "screen_on": %s,\n' "$SCREEN_ON"
    printf '  "game_active": %s,\n' "$GAME_ACTIVE"
    printf '  "game_reason": "%s",\n' "$GAME_REASON"
    printf '  "fg_pkg": "%s",\n' "$_safe_pkg"
    printf '  "cpu_load": %s,\n' "$CPU_LOAD"
    printf '  "cores": [%s,%s,%s,%s,%s,%s,%s,%s],\n' "$C0_L" "$C1_L" "$C2_L" "$C3_L" "$C4_L" "$C5_L" "$C6_L" "$C7_L"
    printf '  "peak_big_core": %s,\n' "$PEAK_BIG_CORE"
    printf '  "gpu_busy": %s,\n' "$GPU_BUSY"
    printf '  "shell_mc": %s,\n' "$SHELL_MC"
    printf '  "skin_msm_mc": %s,\n' "$SKIN_MSM_MC"
    printf '  "batt_mc": %s,\n' "$BATT_MC"
    printf '  "batt_pct": %s,\n' "$BATT_PCT"
    printf '  "batt_status": "%s",\n' "$BATT_STATUS"
    printf '  "batt_charging": %s,\n' "$BATT_CHARGING"
    printf '  "usb_online": %s,\n' "$USB_ONLINE"
    printf '  "batt_curr_ma": %s,\n' "$BATT_CURR_MA"
    printf '  "batt_save_active": %s,\n' "$BATT_SAVE_ACTIVE"
    printf '  "batt_save_pct": %s,\n' "$BATT_SAVE_PCT"
    printf '  "batt_save_exit_pct": %s,\n' "$BATT_SAVE_EXIT_PCT"
    printf '  "idle_lock_enable": %s,\n' "$IDLE_LOCK_BATT_SAVE_ENABLE"
    printf '  "idle_lock_min": %s,\n' "$IDLE_LOCK_BATT_SAVE_MIN"
    printf '  "idle_locked_sec": %s,\n' "$LOCKED_ELAPSED_SEC"
    printf '  "idle_batt_save_active": %s,\n' "$IDLE_BATT_SAVE_ACTIVE"
    printf '  "dt2w_eco_wake": %s,\n' "$DT2W_ECO_WAKE"
    printf '  "bypass_enable": %s,\n' "$BYPASS_CHARGE_ENABLE"
    printf '  "bypass_active": %s,\n' "$BYPASS_ACTIVE"
    printf '  "bypass_pct": %s,\n' "$BYPASS_CHARGE_PCT"
    printf '  "bypass_exit_pct": %s,\n' "$BYPASS_CHARGE_EXIT_PCT"
    printf '  "reg_chg_en": %s,\n' "$REG_CHG_EN"
    printf '  "reg_chg_lvl": %s,\n' "$REG_CHG_LVL"
    printf '  "chg_heat_protect": %s,\n' "$CHG_HEAT_PROTECT"
    printf '  "chg_batt_temp_mc": %s,\n' "$CHG_BATT_TEMP_MC"
    printf '  "chg_heat_active": %s,\n' "$CHG_HEAT_ACTIVE"
    printf '  "auto_rr": %s,\n' "$AUTO_REFRESH_RATE"
    printf '  "rr_applied": "%s",\n' "$RR_APPLIED"
    printf '  "notify_events": %s,\n' "$NOTIFY_EVENTS"
    printf '  "gpu_game_min_cpu_pct": %s,\n' "$GPU_GAME_MIN_CPU_PCT"
    printf '  "gpu_game_busy_pct": %s,\n' "$GPU_GAME_BUSY_PCT"
    printf '  "gpu_game_hold_ticks": %s,\n' "$GPU_GAME_HOLD_TICKS"
    printf '  "app_profile": "%s",\n' "$APP_PROF_MATCH"
    printf '  "stats": {"eco": %s, "perf": %s, "gaming": %s, "batt_save": %s, "cooldown": %s, "screen_off": %s},\n' "$ST_ECO" "$ST_PERF" "$ST_GAMING" "$ST_BATT_SAVE" "$ST_COOLDOWN" "$ST_SLEEP"
    printf '  "cooldown_auto_exit_mc": %s,\n' "$COOLDOWN_AUTO_EXIT_MC"
    printf '  "thermal_stage": %s,\n' "$TSTAGE"
    printf '  "throttle_start_mc": %s,\n' "$THROTTLE_T1_MC"
    printf '  "high_load_pct": %s,\n' "$HIGH_LOAD_PCT"
    printf '  "target": {"p0_max": %s, "p2_max": %s, "p5_max": %s, "p7_max": %s, "gpu_pwr": %s},\n' "$TG_P0" "$TG_P2" "$TG_P5" "$TG_P7" "$TG_GPU"
    printf '  "live": {\n'
    printf '    "p0": {"min": %s, "cur": %s, "max": %s},\n' "${_p0_min:-0}" "${_p0_cur:-0}" "${_p0_max:-0}"
    printf '    "p2": {"min": %s, "cur": %s, "max": %s},\n' "${_p2_min:-0}" "${_p2_cur:-0}" "${_p2_max:-0}"
    printf '    "p5": {"min": %s, "cur": %s, "max": %s},\n' "${_p5_min:-0}" "${_p5_cur:-0}" "${_p5_max:-0}"
    printf '    "p7": {"min": %s, "cur": %s, "max": %s},\n' "${_p7_min:-0}" "${_p7_cur:-0}" "${_p7_max:-0}"
    printf '    "gpu": {"min": %s, "cur": %s, "max": %s}\n' "${_g_min:-0}" "${_g_cur:-0}" "${_g_max:-0}"
    printf '  }\n'
    printf '}\n'
}

write_status_json() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    _tmp="$STATUS_FILE.tmp"
    build_status_json > "$_tmp" 2>/dev/null && mv -f "$_tmp" "$STATUS_FILE" 2>/dev/null || rm -f "$_tmp" 2>/dev/null
}

restore_charging() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    write_node "$MMI_CHG_NODE" "1"
    BYPASS_ACTIVE=0
}

restore_refresh_rate() {
    [ "$DRY_RUN" -eq 1 ] && return 0
    if [ -z "$RR_APPLIED" ] && [ ! -f "$ORIG_RR_FILE" ]; then
        return 0
    fi
    _orig=""
    [ -r "$ORIG_RR_FILE" ] && _orig="$(read_line "$ORIG_RR_FILE")"
    if [ -n "$_orig" ] && [ "$_orig" != "null" ]; then
        settings put system peak_refresh_rate "$_orig" >/dev/null 2>&1 || true
    else
        settings delete system peak_refresh_rate >/dev/null 2>&1 || true
    fi
    rm -f "$ORIG_RR_FILE" 2>/dev/null || true
    RR_APPLIED=""
    log_msg 1 "restored peak_refresh_rate=${_orig:-auto}"
}

if [ "$RESTORE_ONLY" -eq 1 ]; then
    apply_stock_defaults
    restore_charging
    restore_refresh_rate
    settings put system bypass_charge_state 0 >/dev/null 2>&1 || true
    log_msg 1 "restored stock-like defaults, charging, and refresh rate"
    exit 0
fi

load_config
load_stats
read_reg_chg_prot

if [ "$DRY_RUN" -eq 1 ]; then
    read_cpu_load
    sleep 0.25
    read_cpu_load
    read_screen_on
    read_uptime_sec
    read_gpu_busy
    read_temps
    read_battery
    detect_foreground_and_game
    update_thermal_stage
    update_idle_lock_state
    update_batt_save
    update_bypass_charge
    decide_profile
    build_status_json
    exit 0
fi

# Single-instance PID guard
if [ -f "$PID_FILE" ]; then
    _old="$(read_line "$PID_FILE")"
    case "$_old" in
        ''|*[!0-9]*) ;;
        *)
            if [ "$_old" != "$$" ] && [ -d "/proc/$_old" ]; then
                _cmd="$(read_line "/proc/$_old/cmdline")"
                case "$_cmd" in
                    *dynfreqd*)
                        log_msg 1 "already running (pid=$_old), exiting."
                        exit 0
                    ;;
                esac
            fi
        ;;
    esac
fi

echo "$$" > "$PID_FILE"
cleanup() {
    trap - EXIT INT TERM HUP
    save_stats
    apply_stock_defaults
    restore_charging
    restore_refresh_rate
    rm -f "$PID_FILE"
    log_msg 1 "daemon stopped (pid=$$), restored stock-like defaults, charging, and refresh rate"
    exit 0
}
trap cleanup EXIT INT TERM HUP

log_msg 1 "NEXORA ENGINE X v3.0.1 started (pid=$$) on OPD2403"

# Prime CPU baseline
read_cpu_load
read_screen_on
read_uptime_sec
PREV_SCREEN_ON="$SCREEN_ON"
LAST_STAT_UP="$NOW_UP"
[ "$SCREEN_ON" -eq 0 ] && LOCK_START_SEC="$NOW_UP"
LAST_KEY=""
LAST_TSTAGE=-1
TICK=0

while true; do
    if [ -f "$RELOAD_FLAG" ]; then
        rm -f "$RELOAD_FLAG" 2>/dev/null || true
        load_config
        read_reg_chg_prot
        LAST_KEY=""
        LAST_BYPASS_SYNC=""
    fi
    if [ -f "$RESET_STATS_FLAG" ]; then
        rm -f "$RESET_STATS_FLAG" 2>/dev/null || true
        ST_ECO=0; ST_PERF=0; ST_GAMING=0; ST_BATT_SAVE=0; ST_COOLDOWN=0; ST_SLEEP=0
        save_stats
        log_msg 1 "time-in-mode stats reset"
        write_status_json
    fi

    # Pause cleanly if module disabled via KernelSU/Magisk without reboot
    if [ -f "$MODDIR/disable" ]; then
        if [ "$LAST_KEY" != "disabled" ]; then
            save_stats
            apply_stock_defaults
            restore_charging
            restore_refresh_rate
            settings put system bypass_charge_state 0 >/dev/null 2>&1 || true
            LAST_KEY="disabled"
            log_msg 1 "module disable flag detected, restored stock defaults, charging & refresh rate"
        fi
        sleep 5
        continue
    fi

    read_screen_on
    read_uptime_sec
    read_cpu_load
    read_gpu_busy
    read_temps
    read_battery
    detect_foreground_and_game
    update_thermal_stage
    update_idle_lock_state
    update_batt_save
    update_bypass_charge
    decide_profile
    update_refresh_rate
    record_stats

    CUR_KEY="${PROFILE}:${TSTAGE}:${TG_P0}:${TG_P2}:${TG_P5}:${TG_P7}:${TG_GPU}:${BYPASS_ACTIVE}:${CHG_HEAT_ACTIVE}"
    if [ "$CUR_KEY" != "$LAST_KEY" ]; then
        _force_all=0
        _old_prof="${LAST_KEY%%:*}"
        if [ "$_old_prof" != "$PROFILE" ] || [ "$TSTAGE" -ne "$LAST_TSTAGE" ]; then
            _force_all=1
        fi
        apply_state "$_force_all"
        log_msg 1 "switch profile=$PROFILE mode=$MODE tstage=$TSTAGE chg_ht=$CHG_HEAT_ACTIVE batt=${BATT_PCT}%(${BATT_STATUS},usb=$USB_ONLINE,bp=$BYPASS_ACTIVE) locked=${LOCKED_ELAPSED_SEC}s rr=${RR_APPLIED:-orig} shell=${SHELL_MC}mC load=${CPU_LOAD}% gpu=${GPU_BUSY}% game=${GAME_ACTIVE}(${GAME_REASON:-none}) app_p=${APP_PROF_MATCH:-none} pkg=${FG_PKG:-none} max=${TG_P0}/${TG_P2}/${TG_P5}/${TG_P7} g_pwr=$TG_GPU"
        if [ "$_old_prof" != "$PROFILE" ]; then
            case "$PROFILE" in
                cooldown) post_notify "Cooldown Mode Active" "CPU/GPU capped ultra-low to shed heat quickly." ;;
                batt_save)
                    if [ "$IDLE_BATT_SAVE_ACTIVE" -eq 1 ]; then
                        post_notify "Idle Battery Saver" "Locked ${IDLE_LOCK_BATT_SAVE_MIN}+ min — conserving battery."
                    else
                        post_notify "Battery Saver Active" "Battery at ${BATT_PCT}% — stretching remaining runtime."
                    fi ;;
            esac
        fi
        LAST_KEY="$CUR_KEY"
        LAST_TSTAGE="$TSTAGE"
        write_status_json
    elif [ $(( TICK % 5 )) -eq 0 ]; then
        apply_state 0
        write_status_json
    fi

    [ $(( TICK % 35 )) -eq 0 ] && save_stats

    TICK=$(( TICK + 1 ))
    if [ "$SCREEN_ON" -eq 0 ]; then
        sleep 1
    else
        sleep "$SLEEP_S"
    fi
done
