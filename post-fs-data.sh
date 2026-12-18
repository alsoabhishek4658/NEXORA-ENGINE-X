#!/system/bin/sh
# Runs early before horae / system_server load sys_thermal_control_config.xml.
MODDIR="${0%/*}"
. "$MODDIR/common/device_guard.sh"

mkdir -p "$RUNTIME_DIR" 2>/dev/null || true

if ! check_target_device; then
    echo "post-fs-data: unsupported device ($DEVICE_DESC), skipping." >> "$LOG_FILE"
    exit 0
fi

TARGET_XML="/odm/etc/temperature_profile/sys_thermal_control_config.xml"
PATCHED_XML="$MODDIR/thermal/sys_thermal_control_config.xml"

if [ -f "$PATCHED_XML" ] && [ -f "$TARGET_XML" ]; then
    # Only bind-mount if the stock XML version matches what we patched (OTA-safe).
    if grep -q "<version>${EXPECTED_THERMAL_XML_VER}</version>" "$TARGET_XML" 2>/dev/null; then
        chcon u:object_r:vendor_configs_file:s0 "$PATCHED_XML" 2>/dev/null || true
        chmod 0644 "$PATCHED_XML" 2>/dev/null || true
        if mount -o bind "$PATCHED_XML" "$TARGET_XML" 2>/dev/null; then
            echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) [1] post-fs-data: bind-mounted OPD2403 thermal XML" >> "$LOG_FILE"
        else
            echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) [0] post-fs-data: bind-mount failed for $TARGET_XML" >> "$LOG_FILE"
        fi
    else
        echo "$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null) [0] post-fs-data: stock thermal XML version mismatch (OTA?), skipped bind-mount" >> "$LOG_FILE"
    fi
fi
