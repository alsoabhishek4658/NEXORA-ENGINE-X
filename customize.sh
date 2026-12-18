#!/system/bin/sh
# KernelSU / Magisk installer script — strictly locked to OnePlus Pad 2 (OPD2403).

SKIPUNZIP=0

. "$MODPATH/common/device_guard.sh"

ui_print "***********************************************"
ui_print "          NEXORA ENGINE X  v3.0.0              "
ui_print "  Intelligent performance. Effortless control. "
ui_print "  OnePlus Pad 2 / SM8650 (project 23978) only  "
ui_print "***********************************************"

if ! check_target_device; then
    ui_print "! UNSUPPORTED DEVICE: $DEVICE_DESC"
    ui_print "! This module is strictly locked to OnePlus Pad 2"
    ui_print "! (model=OPD2403 / device=OP5DAAL1 / prj=23978 / SM8650)."
    abort "! Installation aborted for hardware safety."
fi

ui_print "- Verified target device: $DEVICE_DESC"

# Seamless upgrade from legacy module ID (opd2403_dynfreq_thermal -> opd2403_nexora)
mkdir -p "$STATE_DIR" "$RUNTIME_DIR"
if [ -d "$LEGACY_STATE_DIR" ] && [ ! -f "$CONFIG_FILE" ]; then
    ui_print "- Migrating settings from Pad2 Flux Engine ($LEGACY_STATE_DIR)..."
    for _mf in config.conf games.list exclude_games.list app_profiles.list; do
        [ -f "$LEGACY_STATE_DIR/$_mf" ] && cp -f "$LEGACY_STATE_DIR/$_mf" "$STATE_DIR/$_mf"
    done
    [ -f "$LEGACY_STATE_DIR/runtime/stats.dat" ] && cp -f "$LEGACY_STATE_DIR/runtime/stats.dat" "$RUNTIME_DIR/stats.dat"
fi

# Stop and retire legacy opd2403_dynfreq_thermal module if still present so only one daemon runs
OLD_MOD="/data/adb/modules/opd2403_dynfreq_thermal"
if [ -d "$OLD_MOD" ]; then
    if [ -f "$LEGACY_STATE_DIR/runtime/dynfreqd.pid" ]; then
        _opid="$(read_line "$LEGACY_STATE_DIR/runtime/dynfreqd.pid")"
        [ -n "$_opid" ] && [ -d "/proc/$_opid" ] && kill -TERM "$_opid" 2>/dev/null || true
    fi
    touch "$OLD_MOD/remove" "$OLD_MOD/disable" 2>/dev/null || true
    ui_print "- Marked legacy opd2403_dynfreq_thermal for removal on reboot"
fi

# Seed persistent config & lists without overwriting existing user edits.
if [ ! -f "$CONFIG_FILE" ]; then
    cp -f "$MODPATH/common/config.conf" "$CONFIG_FILE"
    ui_print "- Installed default config: $CONFIG_FILE"
else
    _added=0
    while IFS= read -r _line || [ -n "$_line" ]; do
        case "$_line" in
            [A-Z0-9_]*=*)
                _k="${_line%%=*}"
                if ! grep -q "^${_k}=" "$CONFIG_FILE" 2>/dev/null; then
                    [ "$_added" -eq 0 ] && printf '\n# Added by upgrade v3.0.0\n' >> "$CONFIG_FILE"
                    printf '%s\n' "$_line" >> "$CONFIG_FILE"
                    _added=$(( _added + 1 ))
                fi
            ;;
        esac
    done < "$MODPATH/common/config.conf"
    # Fix old v1.x/v2.0 GPU heuristic defaults if untouched
    sed -i 's/^GPU_GAME_BUSY_PCT=55$/GPU_GAME_BUSY_PCT=75/; s/^GPU_GAME_HOLD_TICKS=4$/GPU_GAME_HOLD_TICKS=6/; s/^GPU_HIGH_LOAD_PCT=65$/GPU_HIGH_LOAD_PCT=75/' "$CONFIG_FILE" 2>/dev/null || true
    ui_print "- Kept existing config ($CONFIG_FILE); added $_added new key(s)"
fi
if [ ! -f "$GAMES_FILE" ]; then
    cp -f "$MODPATH/config/games.list" "$GAMES_FILE"
    ui_print "- Installed default games list: $GAMES_FILE"
else
    ui_print "- Keeping existing games list: $GAMES_FILE"
fi
if [ ! -f "$EXCLUDE_FILE" ]; then
    cp -f "$MODPATH/config/exclude_games.list" "$EXCLUDE_FILE"
    ui_print "- Installed default exclude list: $EXCLUDE_FILE"
else
    # Ensure root WebUI & QS tile apps are excluded from GPU heuristic
    for _pkg in com.resukisu.resukisu io.github.a13e300.ksuwebui com.nexora.qstiles; do
        grep -qx "$_pkg" "$EXCLUDE_FILE" 2>/dev/null || printf '%s\n' "$_pkg" >> "$EXCLUDE_FILE"
    done
    ui_print "- Keeping existing exclude list (ensured WebUI & QS exclusions)"
fi
if [ ! -f "$APP_PROFILES_FILE" ]; then
    cp -f "$MODPATH/config/app_profiles.list" "$APP_PROFILES_FILE"
    ui_print "- Installed default app profiles: $APP_PROFILES_FILE"
else
    ui_print "- Keeping existing app profiles: $APP_PROFILES_FILE"
fi

# Verify stock thermal XML version for bind-mount compatibility.
if [ -r /odm/etc/temperature_profile/sys_thermal_control_config.xml ]; then
    if grep -q "<version>${EXPECTED_THERMAL_XML_VER}</version>" /odm/etc/temperature_profile/sys_thermal_control_config.xml 2>/dev/null; then
        ui_print "- Stock thermal XML v${EXPECTED_THERMAL_XML_VER} matched (bind-mount enabled)"
    else
        ui_print "! Note: OTA thermal XML version changed; bind-mount will be skipped safely"
        ui_print "! Dynamic 40°C daemon throttling remains fully active."
    fi
fi

# Optional companion Quick Settings Tiles APK (Nexora Cooldown & Nexora Profile)
QS_APK="$MODPATH/tools/NexoraQSTiles.apk"
if [ -f "$QS_APK" ]; then
    if pm install -r "$QS_APK" >/dev/null 2>&1; then
        ui_print "- Installed NEXORA Quick Settings Tiles companion app"
        ui_print "  Tip: Grant root to 'NEXORA Tiles' in ReSukiSU once,"
        ui_print "  then add Nexora Cooldown & Nexora Profile to Quick Settings."
    else
        ui_print "! Could not auto-install NexoraQSTiles.apk (install manually from tools/)"
    fi
fi

# Set permissions
set_perm_recursive "$MODPATH" 0 0 0755 0644
set_perm "$MODPATH/post-fs-data.sh" 0 0 0755
set_perm "$MODPATH/service.sh" 0 0 0755
set_perm "$MODPATH/action.sh" 0 0 0755
set_perm "$MODPATH/uninstall.sh" 0 0 0755
set_perm "$MODPATH/common/device_guard.sh" 0 0 0755
set_perm "$MODPATH/common/dynfreqd.sh" 0 0 0755
set_perm "$MODPATH/thermal/sys_thermal_control_config.xml" 0 0 0644
chcon u:object_r:vendor_configs_file:s0 "$MODPATH/thermal/sys_thermal_control_config.xml" 2>/dev/null || true

set_perm_recursive "$STATE_DIR" 0 0 0755 0644

ui_print "- Done! Reboot to apply thermal XML bind-mount and start NEXORA ENGINE X."
ui_print "- Live dashboard available in KernelSU / ReSukiSU WebUI."
