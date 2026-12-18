<img width="3000" height="2120" alt="tuning1" src="https://github.com/user-attachments/assets/5bcd8292-c70c-4d86-a681-ae5c152c6df8" />
<img width="3000" height="2120" alt="tuning" src="https://github.com/user-attachments/assets/f729c32b-e352-4853-a465-bb7f7309ba39" />
<img width="3000" height="2120" alt="themes" src="https://github.com/user-attachments/assets/6a3ebe20-215b-494e-bb3d-554c54ead7a5" />
<img width="3000" height="2120" alt="home1" src="https://github.com/user-attachments/assets/0a03cbda-f96b-4136-962a-717fee197eaf" />
<img width="3000" height="2120" alt="home" src="https://github.com/user-attachments/assets/bbc0507d-548f-4b72-a37d-249491ba45d9" />
<img width="3000" height="2120" alt="games1" src="https://github.com/user-attachments/assets/8b98df4d-eacb-4c32-9c4b-5c3128f7a864" />
<img width="3000" height="2120" alt="games" src="https://github.com/user-attachments/assets/7c2d5b89-fd86-4bec-b393-e596d6214a24" />
<img width="3000" height="2120" alt="cooldown" src="https://github.com/user-attachments/assets/b605ab80-949f-4bab-a658-d5a6cbf76f52" />
<img width="3000" height="2120" alt="bypass1" src="https://github.com/user-attachments/assets/84a9cbde-1024-4508-92cc-7be8f773439b" />
<img width="3000" height="2120" alt="bypass" src="https://github.com/user-attachments/assets/0b996411-b6ce-4f05-821e-ebaea099a965" />

# NEXORA ENGINE X `v3.0.1`

**Intelligent performance. Effortless control.**  
*Made exclusively for OnePlus Pad 2 (`OPD2403` / `OP5DAAL1` / SM8650)* · Author: **GhÕsTRìdÊr**

> Safety note: Automatically refuses to install or run on any other phone or tablet.

🚀 NEXORA ENGINE X — SCREENSHOTS

Explore the NEXORA ENGINE X interface.

🏠 Home Dashboard

"Home" (home.jpg)

⚡ Cooldown

"Cooldown" (cooldown.jpg)

🚀 Bypass

"Bypass" (bypass.jpg)

🎮 Gaming Interface

"Games" (games.jpg)

🎨 Themes

"Themes" (themes.jpg)

⚙️ Performance Tuning

"Tuning" (tuning.jpg)

More Previews

"Home Preview" (home1.jpg)

"Bypass Preview" (bypass1.jpg)

"Gaming Preview" (games1.jpg)

"Tuning Preview" (tuning1.jpg)

## What It Does?

Think of **NEXORA ENGINE X** as an automatic gearbox, battery saver, and smart thermostat built specifically for your OnePlus Pad 2:

- **Smooth everyday use + better battery (Eco Mode):**
  During browsing, reading, chatting, or videos (CPU load below `70%`), every processor core rests at its lowest idle speed while keeping peak speeds efficient so battery lasts longer without random micro-lags.
- **Full power on demand (Performance Mode):**
  When workload hits `70%` or higher (or heavy multi-core bursts), all CPU cores and the GPU unlock full factory top speed (`2.27 / 3.15 / 2.96 / 3.30 GHz` CPU, `903 MHz` GPU).
- **Smart Gaming Turbo (Gaming Mode):**
  Automatically unlocks full power below `40°C` when a game opens (detected via OxygenOS game signals, your **Games Whitelist**, or a blur-safe 3D GPU heuristic requiring `>=75%` GPU and `>=30%` CPU for 6 ticks while skipping excluded apps).
- **Per-App Profiles:**
  Pin individual apps to `eco`, `perf`, `gaming`, or `batt_save` in **Games & Log → Per-App Profiles** (`package=mode`).
- **No early slowdown — heat control starts only after `40°C`:**
  Removes OnePlus's premature slowdowns below `40°C` surface temperature, then steps speeds smoothly at `40°C`, `42°C`, `44°C`, and `46°C`. Built-in chip emergency protection (`95–115°C`) is untouched.
- **Auto Battery Saver at `19%` (editable):**
  Switches to conservative speeds automatically at `<= 19%` (exits at `>= 23%` or when plugged in, toggleable).
- **20-Minute Idle-Lock Battery Saver + Instant Eco on Double-Tap Wake:**
  Drops into deep Battery Conservation mode after `20 minutes` locked (editable). Waking the screen (including double-tap-to-wake) responds within `~1 second` and flips right back into smooth **Eco** mode.
- **Auto Refresh Rate Sync (`60 Hz` Saver):**
  Automatically lowers display peak refresh rate to `60 Hz` in **Battery Saver** and **Cooldown** modes, and restores your original rate (`144 Hz`) on exit.
- **Auto Bypass Charging at `80%` (editable):**
  Runs the tablet straight off your charger once battery reaches `80%` (`~0 mA` into the battery cell for less heat and less wear). Resumes normal charging when unplugged or at `<= 75%`. Warns automatically if OxygenOS's Charge Limit conflicts.
- **Fast-Charging Battery Heat Guard:**
  While charging, if battery temperature reaches `38.0°C` (editable), applies a gentle `T1` cap to stay gentler on battery health.
- **Manual Cooldown Mode — What It Actually Does:**
  1. Drops all CPU cores to ultra-low max speeds (`0.90 / 0.96 / 0.84 / 0.79 GHz`, editable).
  2. Locks the GPU to **`231 MHz`** (lowest clock) and disables touch input boost.
  3. Drops display peak refresh rate to **`60 Hz`** (when Auto Refresh Rate is on).
  4. Forces cores straight back to idle speeds between touches.
  5. Stays active until you tap **Stop** (or optionally exits back to `Auto` at a °C target you pick, e.g., `34°C`).
- **Quick Settings Tiles (1-Tap Companion App):**
  - **Nexora Cooldown** — tap once to cool down immediately; tap again to return to `Auto`.
  - **Nexora Profile** — tap to open a floating dropdown menu showing all 7 profiles (`Auto`, `Eco`, `Perf`, `Gaming`, `Batt Save`, `Cooldown`, `Stock`) with plain-English descriptions and an `ACTIVE` badge.
  - Shows a plain-English heads-up alert on every tap, and **long-pressing either tile** opens the Beginner Guide with one-tap **Add Tile** buttons.
  - First-time setup: open **ReSukiSU → Superuser**, toggle root **ON** for **`NEXORA Tiles`**, then swipe down twice → **Edit** → drag both tiles into your active Quick Settings (or tap **Add Tile** inside `NEXORA Tiles`).
- **Liquid Glass & ColorOS 17 WebUI + `?` Help Everywhere:**
  Open **ReSukiSU** or **KsuWebUI** for 6 themes (`Liquid Glass`, `Liquid Dark`, `ColorOS 17`, `ColorOS Dark`, `AMOLED`, `Minimal`), custom anchored menus & speed pickers (no WebView dropdown jumps), a **`?` plain-English Help Box on every card**, **Reduce blur** switch, visual speed bars, quick presets, readable **Time-in-Mode** durations, filtered activity logs, and editors for **Games**, **Excluded Apps**, and **Per-App Profiles**.

---

## Quick Terminal / Tasker Shortcuts

```sh
su -c "sh /data/adb/modules/opd2403_nexora/action.sh cooldown"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh batt_save"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh auto"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh bypass_on"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh bypass_off"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh reset_stats"
su -c "sh /data/adb/modules/opd2403_nexora/action.sh status"
```

---

## Technical Reference

- **Device lock:** `OPD2403` / `OP5DAAL1` / prj `23978`, SM8650 `pineapple`, 4 clusters (`policy0/2/5/7`), kernel `6.1.157`.
- **Module ID:** `opd2403_nexora` (auto-migrates config/lists/stats from legacy `opd2403_dynfreq_thermal` and retires it cleanly).
- **Persistent state:** `/data/adb/opd2403_nexora/` (`config.conf`, `games.list`, `exclude_games.list`, `app_profiles.list`, `runtime/status.json`, `runtime/stats.dat`, `runtime/dynfreqd.log`).
- **Companion APK:** `tools/NexoraQSTiles.apk` (`com.nexora.qstiles`).
- **Safety restoration:** Stopping, disabling, or uninstalling restores stock-like CPU/GPU/WALT/UAG defaults, `mmi_charging_enable=1`, `bypass_charge_state=0`, original `peak_refresh_rate`, and uninstalls `com.nexora.qstiles` on module removal.
