(() => {
  const STATE = "/data/adb/opd2403_nexora";
  const STATUS_PATH = `${STATE}/runtime/status.json`;
  const CFG_PATH = `${STATE}/config.conf`;
  const GAMES_PATH = `${STATE}/games.list`;
  const EXCL_PATH = `${STATE}/exclude_games.list`;
  const APP_PROF_PATH = `${STATE}/app_profiles.list`;
  const LOG_PATH = `${STATE}/runtime/dynfreqd.log`;
  const RELOAD_PATH = `${STATE}/runtime/reload`;
  const RESET_STATS_PATH = `${STATE}/runtime/reset_stats`;
  const THEME_KEY = "nexora_theme";
  const BLUR_KEY = "nexora_blur";

  const THEMES = {
    "liquid": { label: "Liquid Glass", dot: "dot-liquid" },
    "liquid-dark": { label: "Liquid Dark", dot: "dot-liquid-dark" },
    "coloros17": { label: "ColorOS 17", dot: "dot-coloros" },
    "coloros17-dark": { label: "ColorOS Dark", dot: "dot-coloros-dark" },
    "amoled": { label: "AMOLED", dot: "dot-amoled" },
    "minimal": { label: "Minimal", dot: "dot-minimal" },
  };

  const OPP_P0 = [364800,460800,556800,672000,787200,902400,1017600,1132800,1248000,1344000,1459200,1574400,1689600,1804800,1920000,2035200,2150400,2265600];
  const OPP_P2 = [499200,614400,729600,844800,960000,1075200,1190400,1286400,1401600,1497600,1612800,1708800,1824000,1920000,2035200,2131200,2188800,2246400,2323200,2380800,2438400,2515200,2572800,2630400,2707200,2764800,2841600,2899200,2956800,3014400,3072000,3148800];
  const OPP_P5 = [499200,614400,729600,844800,960000,1075200,1190400,1286400,1401600,1497600,1612800,1708800,1824000,1920000,2035200,2131200,2188800,2246400,2323200,2380800,2438400,2515200,2572800,2630400,2707200,2764800,2841600,2899200,2956800];
  const OPP_P7 = [480000,576000,672000,787200,902400,1017600,1132800,1248000,1363200,1478400,1593600,1708800,1824000,1939200,2035200,2112000,2169600,2246400,2304000,2380800,2438400,2496000,2553600,2630400,2688000,2745600,2803200,2880000,2937600,2995200,3052800,3110400,3187200,3244800,3302400];
  const GPU_LEVELS = [
    [11, "231 MHz"], [10, "310 MHz"], [9, "366 MHz"], [8, "422 MHz"],
    [7, "500 MHz"], [6, "578 MHz"], [5, "629 MHz"], [4, "680 MHz"],
    [3, "720 MHz"], [2, "770 MHz"], [1, "834 MHz"], [0, "903 MHz"],
  ];

  const HW_MAX = { p0: 2265600, p2: 3148800, p5: 2956800, p7: 3302400, gpu: 903000000 };

  const PICKER_META = {
    cfgCoolP0: { btn: "pickCoolP0", title: "Cooldown · Silver Max", sub: "Cores 0–1 (efficiency).", type: "cpu", list: OPP_P0, def: 902400 },
    cfgCoolP2: { btn: "pickCoolP2", title: "Cooldown · Gold Max", sub: "Cores 2–4 (balanced).", type: "cpu", list: OPP_P2, def: 960000 },
    cfgCoolP5: { btn: "pickCoolP5", title: "Cooldown · Titanium Max", sub: "Cores 5–6 (heavy).", type: "cpu", list: OPP_P5, def: 844800 },
    cfgCoolP7: { btn: "pickCoolP7", title: "Cooldown · Prime Max", sub: "Core 7 (turbo).", type: "cpu", list: OPP_P7, def: 787200 },
    cfgCoolGpu: { btn: "pickCoolGpu", title: "Cooldown · GPU Max", sub: "Adreno 750 graphics limit.", type: "gpu", list: GPU_LEVELS, def: 11 },
    cfgBattP0: { btn: "pickBattP0", title: "Battery Saver · Silver Max", sub: "Cores 0–1 (efficiency).", type: "cpu", list: OPP_P0, def: 1132800 },
    cfgBattP2: { btn: "pickBattP2", title: "Battery Saver · Gold Max", sub: "Cores 2–4 (balanced).", type: "cpu", list: OPP_P2, def: 1286400 },
    cfgBattP5: { btn: "pickBattP5", title: "Battery Saver · Titanium Max", sub: "Cores 5–6 (heavy).", type: "cpu", list: OPP_P5, def: 1190400 },
    cfgBattP7: { btn: "pickBattP7", title: "Battery Saver · Prime Max", sub: "Core 7 (turbo).", type: "cpu", list: OPP_P7, def: 1132800 },
    cfgBattGpu: { btn: "pickBattGpu", title: "Battery Saver · GPU Max", sub: "Adreno 750 graphics limit.", type: "gpu", list: GPU_LEVELS, def: 10 },
  };
  const pickerValues = {};
  Object.entries(PICKER_META).forEach(([k, m]) => { pickerValues[k] = String(m.def); });

  const PROFILE_COLORS = {
    eco: "#10b981", perf: "#0072ff", gaming: "#7c3aed",
    batt_save: "#d97706", cooldown: "#06b6d4", screen_off: "#64748b", stock: "#64748b",
  };
  const PROFILE_LABELS = {
    eco: "Eco (Balanced)", perf: "Performance", gaming: "Gaming Unlock",
    batt_save: "Battery Saver", cooldown: "Cooldown Active", screen_off: "Screen-Off Sleep", stock: "Stock Defaults",
  };

  let cbCounter = 0;
  let cfgRaw = "";
  let currentMode = "auto";
  let timer = null;
  let noticeTimer = null;
  let activePickerKey = null;
  let rawLogLines = [];
  let activeLogFilter = "all";
  let clusterRefs = null;
  let coreRefs = null;

  const $ = (id) => document.getElementById(id);

  function fmtMhz(val, div = 1000) {
    const n = Number(val || 0);
    return n > 0 ? `${Math.round(n / div)}` : "--";
  }

  function fmtDur(sec) {
    const s = Math.max(0, Math.round(Number(sec || 0)));
    if (s < 60) return `${s}s`;
    const m = Math.floor(s / 60);
    if (m < 60) return s % 60 ? `${m}m ${s % 60}s` : `${m}m`;
    const h = Math.floor(m / 60);
    return `${h}h ${m % 60}m`;
  }

  function friendlyApp(pkg) {
    if (!pkg || pkg === "none") return "None";
    const known = {
      "com.resukisu.resukisu": "ReSukiSU",
      "io.github.a13e300.ksuwebui": "KsuWebUI",
      "com.nexora.qstiles": "NEXORA Tiles",
      "com.agy": "Antigravity",
      "com.android.launcher": "Launcher",
      "com.oppo.launcher": "Launcher",
      "com.android.systemui": "System UI",
      "com.android.settings": "Settings",
      "com.google.android.youtube": "YouTube",
      "com.android.chrome": "Chrome",
    };
    if (known[pkg]) return known[pkg];
    const parts = pkg.split(".");
    const last = parts[parts.length - 1] || pkg;
    return last.charAt(0).toUpperCase() + last.slice(1);
  }

  function setPickerValue(key, val) {
    const meta = PICKER_META[key];
    if (!meta) return;
    const strVal = String(val ?? meta.def);
    pickerValues[key] = strVal;
    const btn = $(meta.btn);
    if (!btn) return;
    if (meta.type === "gpu") {
      const hit = meta.list.find(([lvl]) => String(lvl) === strVal);
      btn.textContent = hit ? `${hit[1]} (L${hit[0]})` : `L${strVal}`;
    } else {
      const n = Number(strVal);
      btn.textContent = n > 0 ? `${Math.round(n / 1000)} MHz` : "--";
    }
  }

  function openPicker(key) {
    const meta = PICKER_META[key];
    if (!meta) return;
    activePickerKey = key;
    $("pickerTitle").textContent = meta.title;
    $("pickerSub").textContent = meta.sub;
    const cur = pickerValues[key];
    const grid = $("pickerOptions");
    grid.innerHTML = "";
    meta.list.forEach((entry) => {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.className = "opt-pill";
      if (meta.type === "gpu") {
        const [lvl, label] = entry;
        btn.textContent = `${label} · L${lvl}`;
        if (String(lvl) === cur) btn.classList.add("active");
        btn.addEventListener("click", () => {
          setPickerValue(key, lvl);
          closePicker();
        });
      } else {
        btn.textContent = `${Math.round(entry / 1000)} MHz`;
        if (String(entry) === cur) btn.classList.add("active");
        btn.addEventListener("click", () => {
          setPickerValue(key, entry);
          closePicker();
        });
      }
      grid.appendChild(btn);
    });
    $("pickerBackdrop").classList.remove("hidden");
    const act = grid.querySelector(".opt-pill.active");
    if (act) setTimeout(() => act.scrollIntoView({ block: "center" }), 20);
  }

  function closePicker() {
    $("pickerBackdrop").classList.add("hidden");
    activePickerKey = null;
  }

  function initPickers() {
    Object.keys(PICKER_META).forEach((k) => {
      setPickerValue(k, PICKER_META[k].def);
      const btn = $(PICKER_META[k].btn);
      if (btn) btn.addEventListener("click", () => openPicker(k));
    });
    $("pickerCloseBtn").addEventListener("click", closePicker);
    $("pickerBackdrop").addEventListener("click", (e) => {
      if (e.target === $("pickerBackdrop")) closePicker();
    });
  }

  /* Custom anchored theme menu */
  function setMenuOpen(open) {
    const menu = $("themeMenu");
    const btn = $("themeBtn");
    menu.classList.toggle("hidden", !open);
    btn.setAttribute("aria-expanded", open ? "true" : "false");
  }

  function applyTheme(t) {
    const key = THEMES[t] ? t : "liquid";
    document.documentElement.setAttribute("data-theme", key);
    $("themeBtnLabel").textContent = THEMES[key].label;
    $("themeBtnSwatch").className = `theme-swatch ${THEMES[key].dot}`;
    document.querySelectorAll("[data-theme-opt]").forEach((el) => {
      const isAct = el.dataset.themeOpt === key;
      el.classList.toggle("active", isAct);
      if (el.getAttribute("role") === "menuitemradio") {
        el.setAttribute("aria-checked", isAct ? "true" : "false");
      }
    });
    try { localStorage.setItem(THEME_KEY, key); } catch (_) {}
  }

  function applyBlur(off) {
    document.documentElement.setAttribute("data-blur", off ? "off" : "on");
    $("cfgReduceBlur").checked = !!off;
    $("menuReduceBlur").checked = !!off;
    try { localStorage.setItem(BLUR_KEY, off ? "off" : "on"); } catch (_) {}
  }

  function initAppearance() {
    let t = "liquid", b = "on";
    try {
      t = localStorage.getItem(THEME_KEY) || localStorage.getItem("pad2_flux_theme") || "liquid";
      b = localStorage.getItem(BLUR_KEY) || localStorage.getItem("pad2_flux_blur") || "on";
    } catch (_) {}
    applyTheme(t);
    applyBlur(b === "off");

    $("themeBtn").addEventListener("click", (e) => {
      e.stopPropagation();
      const isOpen = !$("themeMenu").classList.contains("hidden");
      setMenuOpen(!isOpen);
    });
    document.querySelectorAll("[data-theme-opt]").forEach((el) => {
      el.addEventListener("click", () => {
        applyTheme(el.dataset.themeOpt);
        setMenuOpen(false);
      });
    });
    $("cfgReduceBlur").addEventListener("change", (e) => applyBlur(e.target.checked));
    $("menuReduceBlur").addEventListener("change", (e) => applyBlur(e.target.checked));

    document.addEventListener("click", (e) => {
      if (!$("themeWrap").contains(e.target)) setMenuOpen(false);
    });
    document.addEventListener("keydown", (e) => {
      if (e.key === "Escape") {
        setMenuOpen(false);
        if (activePickerKey) closePicker();
        closeHelp();
      }
    });
  }

  function initTabs() {
    document.querySelectorAll(".tab").forEach((btn) => {
      btn.addEventListener("click", () => {
        setMenuOpen(false);
        document.querySelectorAll(".tab").forEach((b) => {
          b.classList.remove("active");
          b.setAttribute("aria-selected", "false");
        });
        document.querySelectorAll(".tab-pane").forEach((p) => p.classList.remove("active"));
        btn.classList.add("active");
        btn.setAttribute("aria-selected", "true");
        $(`tab-${btn.dataset.tab}`).classList.add("active");
      });
    });
  }

  function initPresets() {
    document.querySelectorAll("[data-fill]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const el = document.querySelector(btn.dataset.fill);
        if (el) {
          el.value = btn.dataset.val;
          notify(`Set to ${btn.textContent} — tap Save below to apply`);
        }
      });
    });
    document.querySelectorAll("[data-bypass]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const tgt = Number(btn.dataset.bypass);
        $("cfgBypassPct").value = tgt;
        $("cfgBypassExitPct").value = Math.max(30, tgt - 5);
        notify(`Bypass target ${tgt}% (resume ${Math.max(30, tgt - 5)}%) — tap Save below`);
      });
    });
    document.querySelectorAll("[data-batt]").forEach((btn) => {
      btn.addEventListener("click", () => {
        const tgt = Number(btn.dataset.batt);
        $("cfgBattPct").value = tgt;
        $("cfgBattExitPct").value = Math.min(95, tgt + 4);
        notify(`Battery Saver ${tgt}% (exit ${Math.min(95, tgt + 4)}%) — tap Save below`);
      });
    });
    $("restoreTuningBtn").addEventListener("click", () => {
      $("cfgHighLoad").value = 70;
      $("cfgExitLoad").value = 55;
      $("cfgThrottleC").value = "40.0";
      $("cfgPollMs").value = 800;
      $("cfgGpuBusy").value = 75;
      $("cfgGpuMinCpu").value = 30;
      $("cfgHwMin").checked = true;
      $("cfgSched").checked = true;
      $("cfgInput").checked = true;
      $("cfgGpuHeur").checked = true;
      $("cfgNotify").checked = false;
      notify("Recommended defaults filled — tap Save Tuning & Reload");
    });
  }

  function notify(msg, isErr = false) {
    const el = $("notice");
    el.textContent = msg;
    el.className = isErr ? "notice err" : "notice";
    if (noticeTimer) clearTimeout(noticeTimer);
    noticeTimer = setTimeout(() => { el.className = "notice hidden"; }, 3400);
  }

  function ksuExec(cmd) {
    return new Promise((resolve, reject) => {
      if (typeof window.ksu === "undefined" || typeof window.ksu.exec !== "function") {
        reject(new Error("KernelSU WebUI API unavailable"));
        return;
      }
      const cb = `__ksu_cb_${Date.now()}_${++cbCounter}`;
      window[cb] = (errno, stdout, stderr) => {
        delete window[cb];
        resolve({ errno: Number(errno), stdout: stdout || "", stderr: stderr || "" });
      };
      try { window.ksu.exec(cmd, "{}", cb); }
      catch (e) { delete window[cb]; reject(e); }
    });
  }

  function toB64(str) {
    const bytes = new TextEncoder().encode(str);
    let bin = "";
    for (let i = 0; i < bytes.length; i++) bin += String.fromCharCode(bytes[i]);
    return btoa(bin);
  }

  function setActiveMode(mode) {
    currentMode = mode;
    document.querySelectorAll(".mode-btn").forEach((btn) => {
      btn.classList.toggle("active", btn.dataset.mode === mode);
    });
    const isCool = mode === "cooldown";
    $("cooldownQuickBtn").classList.toggle("active", isCool);
    $("cooldownQuickText").textContent = isCool ? "Stop Cooldown" : "Cooldown";
    $("cooldownToggleBtn").classList.toggle("active", isCool);
    $("cooldownToggleBtn").textContent = isCool ? "Stop" : "Start";
  }

  function initMeterDom() {
    const clusterMeta = [
      ["p0", "Efficiency", "Silver · A520", 1000, HW_MAX.p0],
      ["p2", "Balanced", "Gold · A720", 1000, HW_MAX.p2],
      ["p5", "Heavy", "Titanium · A720", 1000, HW_MAX.p5],
      ["p7", "Turbo", "Prime · X4", 1000, HW_MAX.p7],
      ["gpu", "Graphics", "Adreno 750", 1000000, HW_MAX.gpu],
    ];
    const cWrap = $("clusterRows");
    cWrap.innerHTML = "";
    clusterRefs = clusterMeta.map(([key, name, sub, div, hwMax]) => {
      const row = document.createElement("div");
      row.className = "cluster-row";
      row.innerHTML = `
        <div class="cluster-top">
          <span class="cluster-name">${name}<small>${sub}</small></span>
          <span class="cluster-freq tnum">-- / <b>--</b> / -- MHz</span>
        </div>
        <div class="c-track">
          <div class="c-cap" style="width:0%"></div>
          <div class="c-cur" style="width:0%"></div>
        </div>`;
      cWrap.appendChild(row);
      return {
        key, div, hwMax,
        freqEl: row.querySelector(".cluster-freq"),
        capEl: row.querySelector(".c-cap"),
        curEl: row.querySelector(".c-cur"),
      };
    });

    const coreWrap = $("coreBars");
    coreWrap.innerHTML = "";
    coreRefs = [];
    for (let i = 0; i < 8; i++) {
      const box = document.createElement("div");
      box.className = "core-box";
      box.innerHTML = `
        <div class="core-top"><span>Core ${i}</span><b class="tnum">0%</b></div>
        <div class="bar-bg"><div class="bar-fill" style="width:0%"></div></div>`;
      coreWrap.appendChild(box);
      coreRefs.push({
        pctEl: box.querySelector("b"),
        fillEl: box.querySelector(".bar-fill"),
      });
    }
  }

  function renderStats(stats) {
    const entries = [
      ["eco", "Eco"], ["perf", "Perf"], ["gaming", "Gaming"],
      ["batt_save", "Save"], ["cooldown", "Cool"], ["screen_off", "Sleep"],
    ];
    const total = entries.reduce((acc, [k]) => acc + Number((stats && stats[k]) || 0), 0);
    if (total <= 0) {
      $("statsBar").innerHTML = "";
      $("statsLegend").textContent = "Collecting time-in-mode data…";
      $("statsTotalSub").textContent = "How your tablet has spent its time since the last reset.";
      return;
    }
    $("statsTotalSub").textContent = `Tracked total: ${fmtDur(total)} since last reset.`;
    $("statsBar").innerHTML = entries.map(([k]) => {
      const pct = (Number(stats[k] || 0) * 100) / total;
      return pct > 0.2 ? `<div class="stat-seg" style="width:${pct.toFixed(2)}%;background:${PROFILE_COLORS[k]}"></div>` : "";
    }).join("");
    $("statsLegend").innerHTML = entries.map(([k, lbl]) => {
      const sec = Number(stats[k] || 0);
      const pct = Math.round((sec * 100) / total);
      return sec > 0 ? `<span><i class="stat-dot" style="background:${PROFILE_COLORS[k]}"></i>${lbl} <b>${fmtDur(sec)} (${pct}%)</b></span>` : "";
    }).filter(Boolean).join("");
  }

  function buildHeroSummary(s) {
    const prof = s.profile || "eco";
    const thC = (Number(s.throttle_start_mc || 40000) / 1000).toFixed(0);
    if (Number(s.chg_heat_active || 0)) return "Battery got warm while charging — using a gentle cooling limit to protect battery health.";
    if (Number(s.thermal_stage || 0) > 0) return `Surface rose past ${thC}°C — smoothly stepping speeds down (Stage T${s.thermal_stage}) to stay comfortable.`;
    if (prof === "cooldown") return "Ultra-low speeds and touch boost off so your tablet sheds heat quickly.";
    if (prof === "batt_save") {
      return Number(s.idle_batt_save_active || 0)
        ? `Tablet has been locked for ${s.idle_lock_min ?? 20}+ min — saving battery until you wake it.`
        : `Low battery (${s.batt_pct ?? "--"}%) — stretching remaining charge with lower speeds.`;
    }
    if (prof === "gaming") return "Game detected — full CPU & GPU power unlocked while surface stays under 40°C.";
    if (prof === "perf") return `Heavy workload detected (CPU ${s.cpu_load ?? 0}%) — full factory speed unlocked for smooth response.`;
    if (prof === "stock") return "Module limits are paused — OnePlus default behavior is active.";
    if (prof === "screen_off") return "Screen is off — processor resting at low standby limits.";
    if (s.app_profile) return `Custom rule active: ${friendlyApp(s.fg_pkg)} is pinned to ${s.app_profile}.`;
    return `Balanced for everyday use — cores rest low to save battery and boost automatically above ${s.high_load_pct ?? 70}% load.`;
  }

  function renderStatus(s) {
    const prof = s.profile || "eco";
    $("profileTitle").textContent = PROFILE_LABELS[prof] || prof;
    const col = PROFILE_COLORS[prof] || "#10b981";
    $("pulseDot").style.background = col;
    $("pulseDot").style.boxShadow = `0 0 0 5px ${col}33`;
    $("heroSummary").textContent = buildHeroSummary(s);

    const tBadge = $("thermalBadge");
    const tempIco = $("tempIco");
    const st = Number(s.thermal_stage || 0);
    const thC = (Number(s.throttle_start_mc || 40000) / 1000).toFixed(0);
    if (Number(s.chg_heat_active || 0)) {
      tBadge.textContent = "Charge Guard";
      tBadge.className = "pill pill-warm";
      tempIco.className = "t-ico ico-amber";
    } else if (st === 0) {
      tBadge.textContent = `Cool · <${thC}°C`;
      tBadge.className = "pill pill-cool";
      tempIco.className = "t-ico ico-emerald";
    } else if (st <= 2) {
      tBadge.textContent = `Warm · T${st}`;
      tBadge.className = "pill pill-warm";
      tempIco.className = "t-ico ico-amber";
    } else {
      tBadge.textContent = `Hot · T${st}`;
      tBadge.className = "pill pill-hot";
      tempIco.className = "t-ico ico-rose";
    }

    const rrBadge = $("rrBadge");
    if (s.rr_applied) {
      rrBadge.classList.remove("hidden");
      rrBadge.textContent = `${Math.round(Number(s.rr_applied))} Hz Saver`;
    } else {
      rrBadge.classList.add("hidden");
    }

    const bpActive = Number(s.bypass_active || 0) === 1;
    $("bypassBadge").classList.toggle("hidden", !bpActive);
    const bsActive = Number(s.batt_save_active || 0) === 1 || Number(s.idle_batt_save_active || 0) === 1 || prof === "batt_save";
    $("battBadge").classList.toggle("hidden", !bsActive);

    const modeName = s.mode ? s.mode.charAt(0).toUpperCase() + s.mode.slice(1).replace("_", " ") : "--";
    $("chipMode").textContent = `Mode: ${modeName}`;
    $("chipGame").textContent = s.game_active ? `Game: ${s.game_reason || "on"}` : "No game";
    $("chipApp").textContent = `App: ${friendlyApp(s.fg_pkg)}${s.app_profile ? ` (${s.app_profile})` : ""}`;
    $("pidTag").textContent = `PID ${s.pid ?? "--"}`;

    setActiveMode(s.mode || "auto");

    $("cpuLoad").textContent = `${s.cpu_load ?? "--"}%`;
    $("peakCore").textContent = `Fastest core: ${s.peak_big_core ?? "--"}%`;
    $("gpuBusy").textContent = `${s.gpu_busy ?? "--"}%`;
    $("gpuMaxSub").textContent = `Cap: ${s.live && s.live.gpu ? fmtMhz(s.live.gpu.max, 1000000) : "--"} MHz`;
    $("shellTemp").textContent = s.shell_mc ? `${(s.shell_mc / 1000).toFixed(1)}°C` : "--°C";
    $("skinSub").textContent = s.skin_msm_mc ? `Skin ${(s.skin_msm_mc / 1000).toFixed(1)}°C · Limit ${thC}°C` : `Limit ${thC}°C`;

    const battC = s.batt_mc ? `${(s.batt_mc / 1000).toFixed(1)}°C` : "--°C";
    $("battPct").textContent = `${s.batt_pct ?? "--"}%`;
    $("battSub").textContent = bpActive ? `Bypass AC · ${battC}` : `${s.batt_status || "--"} · ${battC}`;

    const bpState = bpActive ? "ACTIVE (running on charger)" : (Number(s.bypass_enable || 0) ? `Armed (starts at ${s.bypass_pct}%)` : "Off");
    $("bypassStatusLine").textContent = `USB: ${Number(s.usb_online || 0) ? "Plugged in" : "Unplugged"} · Flow: ${s.batt_curr_ma ?? 0} mA · ${bpState}`;

    const warnEl = $("regChgWarn");
    if (Number(s.reg_chg_en || 0) === 1 && Number(s.bypass_pct || 80) > Number(s.reg_chg_lvl || 80)) {
      warnEl.classList.remove("hidden");
      warnEl.textContent = `Heads up: OxygenOS Charge Limit is ON at ${s.reg_chg_lvl}%. It will stop charging before Bypass hits ${s.bypass_pct}%.`;
    } else {
      warnEl.classList.add("hidden");
    }

    const lockedS = Number(s.idle_locked_sec || 0);
    $("idleStatusLine").textContent = Number(s.screen_on ?? 1) === 1
      ? `Screen awake · Starts after ${s.idle_lock_min ?? 20} min locked · DT2W Eco: ${Number(s.dt2w_eco_wake ?? 1) ? "ON" : "OFF"}`
      : `Locked ${fmtDur(lockedS)} / ${s.idle_lock_min ?? 20}m${Number(s.idle_batt_save_active || 0) ? " · ACTIVE" : ""}`;

    renderStats(s.stats);

    if (!clusterRefs) initMeterDom();
    const live = s.live || {};
    clusterRefs.forEach((ref) => {
      const o = live[ref.key] || {};
      const cur = Number(o.cur || 0);
      const max = Number(o.max || 0);
      const capPct = Math.max(0, Math.min(100, (max * 100) / ref.hwMax));
      const curPct = Math.max(0, Math.min(100, (cur * 100) / ref.hwMax));
      ref.freqEl.innerHTML = `${fmtMhz(o.min, ref.div)} / <b>${fmtMhz(cur, ref.div)}</b> / ${fmtMhz(max, ref.div)} MHz`;
      ref.capEl.style.width = `${capPct.toFixed(1)}%`;
      ref.curEl.style.width = `${curPct.toFixed(1)}%`;
      ref.curEl.style.background = col;
    });

    const cores = Array.isArray(s.cores) ? s.cores : [0,0,0,0,0,0,0,0];
    coreRefs.forEach((ref, i) => {
      const v = Math.max(0, Math.min(100, Number(cores[i] || 0)));
      const c = v >= 85 ? "#e11d48" : v >= 70 ? "#f59e0b" : col;
      ref.pctEl.textContent = `${v}%`;
      ref.fillEl.style.width = `${v}%`;
      ref.fillEl.style.background = c;
    });
  }

  function renderLog() {
    if (!rawLogLines.length) {
      $("logView").textContent = "(no logs yet)";
      return;
    }
    let filtered = rawLogLines;
    if (activeLogFilter === "switch") {
      filtered = rawLogLines.filter((l) => l.includes("switch profile="));
    } else if (activeLogFilter === "thermal") {
      filtered = rawLogLines.filter((l) => /thermal|tstage=[1-9]|chg_ht=1|cooldown/i.test(l));
    } else if (activeLogFilter === "battery") {
      filtered = rawLogLines.filter((l) => /batt_save|bypass|bp=1|refresh rate/i.test(l));
    }
    $("logView").textContent = filtered.length ? filtered.join("\n") : `(no matching "${activeLogFilter}" entries in last 50 lines)`;
  }

  function initLogFilters() {
    document.querySelectorAll("[data-logf]").forEach((btn) => {
      btn.addEventListener("click", () => {
        activeLogFilter = btn.dataset.logf;
        document.querySelectorAll("[data-logf]").forEach((b) => b.classList.toggle("active", b === btn));
        renderLog();
      });
    });
  }

  function validateAppProfiles(text) {
    const bad = [];
    text.split(/\r?\n/).forEach((line, idx) => {
      const t = line.trim();
      if (!t || t.startsWith("#")) return;
      if (!/^[a-zA-Z0-9._-]+=(eco|perf|gaming|batt_save)$/.test(t)) {
        bad.push(`Line ${idx + 1}: "${t}"`);
      }
    });
    const warn = $("appProfWarn");
    if (bad.length) {
      warn.classList.remove("hidden");
      warn.textContent = `Check format (use package=eco|perf|gaming|batt_save): ${bad.slice(0, 2).join(", ")}${bad.length > 2 ? ` (+${bad.length - 2} more)` : ""}`;
    } else {
      warn.classList.add("hidden");
    }
    return bad.length === 0;
  }

  function parseCfg(text) {
    const map = {};
    text.split(/\r?\n/).forEach((line) => {
      const t = line.trim();
      if (!t || t.startsWith("#")) return;
      const idx = t.indexOf("=");
      if (idx > 0) map[t.slice(0, idx).trim()] = t.slice(idx + 1).trim();
    });
    return map;
  }
  function updateCfgKeys(text, updates) {
    const seen = new Set();
    const out = text.split(/\r?\n/).map((line) => {
      const m = line.match(/^([A-Z0-9_]+)=/);
      if (m && Object.prototype.hasOwnProperty.call(updates, m[1])) {
        seen.add(m[1]);
        return `${m[1]}=${updates[m[1]]}`;
      }
      return line;
    });
    Object.entries(updates).forEach(([k, v]) => { if (!seen.has(k)) out.push(`${k}=${v}`); });
    return out.join("\n").replace(/\n*$/, "\n");
  }
  async function saveTextFile(path, content, reload = true) {
    const b64 = toB64(content);
    const cmd = `mkdir -p '${STATE}/runtime' && printf '%s' '${b64}' | base64 -d > '${path}.tmp' && mv -f '${path}.tmp' '${path}' && chmod 0644 '${path}'` +
      (reload ? ` && touch '${RELOAD_PATH}'` : "");
    const res = await ksuExec(cmd);
    if (res.errno !== 0) throw new Error(res.stderr || `write failed (${res.errno})`);
  }
  async function saveUpdates(updates, msg) {
    const next = updateCfgKeys(cfgRaw, updates);
    await saveTextFile(CFG_PATH, next, true);
    cfgRaw = next;
    notify(msg);
    setTimeout(loadStatus, 900);
  }

  async function loadStatus() {
    try {
      const res = await ksuExec(`cat '${STATUS_PATH}' 2>/dev/null`);
      if (res.stdout.trim()) renderStatus(JSON.parse(res.stdout));
      const logRes = await ksuExec(`tail -n 50 '${LOG_PATH}' 2>/dev/null`);
      rawLogLines = logRes.stdout.trim() ? logRes.stdout.trim().split(/\r?\n/) : [];
      renderLog();
    } catch (e) {
      $("heroSummary").textContent = e.message;
    }
  }

  async function loadAllConfigs() {
    try {
      const cfgRes = await ksuExec(`cat '${CFG_PATH}' 2>/dev/null`);
      cfgRaw = cfgRes.stdout || "";
      const c = parseCfg(cfgRaw);
      setActiveMode(c.MODE || "auto");
      $("cfgHighLoad").value = c.HIGH_LOAD_PCT || 70;
      $("cfgExitLoad").value = c.LOW_LOAD_EXIT_PCT || 55;
      $("cfgThrottleC").value = (Number(c.THROTTLE_T1_MC || 40000) / 1000).toFixed(1);
      $("cfgPollMs").value = c.POLL_MS || 800;
      $("cfgGpuBusy").value = c.GPU_GAME_BUSY_PCT || 75;
      $("cfgGpuMinCpu").value = c.GPU_GAME_MIN_CPU_PCT ?? 30;
      $("cfgHwMin").checked = (c.ENFORCE_HW_MIN ?? "1") === "1";
      $("cfgSched").checked = (c.TUNE_SCHED ?? "1") === "1";
      $("cfgInput").checked = (c.TUNE_INPUT_BOOST ?? "1") === "1";
      $("cfgGpuHeur").checked = (c.GPU_GAME_HEURISTIC ?? "1") === "1";
      $("cfgNotify").checked = (c.NOTIFY_EVENTS ?? "0") === "1";

      $("cfgAutoRr").checked = (c.AUTO_REFRESH_RATE ?? "1") === "1";
      $("cfgBattRr").value = c.BATT_SAVE_REFRESH_HZ || 60;
      $("cfgChgHeat").checked = (c.CHG_HEAT_PROTECT ?? "1") === "1";
      $("cfgChgBattC").value = (Number(c.CHG_BATT_TEMP_MC || 38000) / 1000).toFixed(1);

      $("cfgBypassEnable").checked = (c.BYPASS_CHARGE_ENABLE ?? "1") === "1";
      $("cfgBypassPct").value = c.BYPASS_CHARGE_PCT || 80;
      $("cfgBypassExitPct").value = c.BYPASS_CHARGE_EXIT_PCT || 75;

      $("cfgIdleEnable").checked = (c.IDLE_LOCK_BATT_SAVE_ENABLE ?? "1") === "1";
      $("cfgIdleMin").value = c.IDLE_LOCK_BATT_SAVE_MIN || 20;
      $("cfgDt2wEco").checked = (c.DT2W_ECO_WAKE ?? "1") === "1";

      $("cfgBattEnable").checked = (c.BATT_SAVE_ENABLE ?? "1") === "1";
      $("cfgBattPct").value = c.BATT_SAVE_PCT || 19;
      $("cfgBattExitPct").value = c.BATT_SAVE_EXIT_PCT || 23;
      $("cfgBattSkipChg").checked = (c.BATT_SAVE_SKIP_CHARGING ?? "1") === "1";
      setPickerValue("cfgBattP0", c.BATT_SAVE_MAX_P0 || 1132800);
      setPickerValue("cfgBattP2", c.BATT_SAVE_MAX_P2 || 1286400);
      setPickerValue("cfgBattP5", c.BATT_SAVE_MAX_P5 || 1190400);
      setPickerValue("cfgBattP7", c.BATT_SAVE_MAX_P7 || 1132800);
      setPickerValue("cfgBattGpu", c.BATT_SAVE_GPU_MAX_PWRLEVEL ?? 10);

      $("cfgCoolExitC").value = (Number(c.COOLDOWN_AUTO_EXIT_MC || 0) / 1000).toFixed(1).replace(/\.0$/, "");
      setPickerValue("cfgCoolP0", c.COOL_MAX_P0 || 902400);
      setPickerValue("cfgCoolP2", c.COOL_MAX_P2 || 960000);
      setPickerValue("cfgCoolP5", c.COOL_MAX_P5 || 844800);
      setPickerValue("cfgCoolP7", c.COOL_MAX_P7 || 787200);
      setPickerValue("cfgCoolGpu", c.COOL_GPU_MAX_PWRLEVEL ?? 11);

      const [gR, eR, aR] = await Promise.all([
        ksuExec(`cat '${GAMES_PATH}' 2>/dev/null`),
        ksuExec(`cat '${EXCL_PATH}' 2>/dev/null`),
        ksuExec(`cat '${APP_PROF_PATH}' 2>/dev/null`),
      ]);
      $("gamesArea").value = gR.stdout || "";
      $("exclArea").value = eR.stdout || "";
      $("appProfArea").value = aR.stdout || "";
      validateAppProfiles($("appProfArea").value);
    } catch (e) {
      notify(e.message, true);
    }
  }

  async function setMode(mode) {
    try { await saveUpdates({ MODE: mode }, `Switched mode to ${mode.replace("_", " ")}`); setActiveMode(mode); }
    catch (e) { notify(e.message, true); }
  }

  document.querySelectorAll(".mode-btn").forEach((btn) => btn.addEventListener("click", () => setMode(btn.dataset.mode)));
  const toggleCooldown = () => setMode(currentMode === "cooldown" ? "auto" : "cooldown");
  $("cooldownQuickBtn").addEventListener("click", toggleCooldown);
  $("cooldownToggleBtn").addEventListener("click", toggleCooldown);

  $("resetStatsBtn").addEventListener("click", async () => {
    try { await ksuExec(`touch '${RESET_STATS_PATH}'`); notify("Resetting time-in-mode stats"); setTimeout(loadStatus, 900); }
    catch (e) { notify(e.message, true); }
  });

  $("saveCoolBtn").addEventListener("click", async () => {
    try {
      const exitC = Math.max(0, Number($("cfgCoolExitC").value || 0));
      await saveUpdates({
        COOLDOWN_AUTO_EXIT_MC: String(exitC > 0 ? Math.round(exitC * 1000) : 0),
        COOL_MAX_P0: pickerValues.cfgCoolP0, COOL_MAX_P2: pickerValues.cfgCoolP2,
        COOL_MAX_P5: pickerValues.cfgCoolP5, COOL_MAX_P7: pickerValues.cfgCoolP7,
        COOL_GPU_MAX_PWRLEVEL: pickerValues.cfgCoolGpu,
      }, "Saved cooldown settings");
    } catch (e) { notify(e.message, true); }
  });

  $("saveBypassBtn").addEventListener("click", async () => {
    try {
      await saveUpdates({
        BYPASS_CHARGE_ENABLE: $("cfgBypassEnable").checked ? "1" : "0",
        BYPASS_CHARGE_PCT: String(Math.round(Number($("cfgBypassPct").value || 80))),
        BYPASS_CHARGE_EXIT_PCT: String(Math.round(Number($("cfgBypassExitPct").value || 75))),
      }, "Saved auto bypass charging rules");
    } catch (e) { notify(e.message, true); }
  });

  $("saveSafetyBtn").addEventListener("click", async () => {
    try {
      const rr = String(Math.round(Number($("cfgBattRr").value || 60)));
      await saveUpdates({
        AUTO_REFRESH_RATE: $("cfgAutoRr").checked ? "1" : "0",
        BATT_SAVE_REFRESH_HZ: rr,
        COOL_REFRESH_HZ: rr,
        CHG_HEAT_PROTECT: $("cfgChgHeat").checked ? "1" : "0",
        CHG_BATT_TEMP_MC: String(Math.round(Number($("cfgChgBattC").value || 38) * 1000)),
      }, "Saved display & charge safety rules");
    } catch (e) { notify(e.message, true); }
  });

  $("saveIdleBtn").addEventListener("click", async () => {
    try {
      await saveUpdates({
        IDLE_LOCK_BATT_SAVE_ENABLE: $("cfgIdleEnable").checked ? "1" : "0",
        IDLE_LOCK_BATT_SAVE_MIN: String(Math.round(Number($("cfgIdleMin").value || 20))),
        DT2W_ECO_WAKE: $("cfgDt2wEco").checked ? "1" : "0",
      }, "Saved idle-lock & DT2W rules");
    } catch (e) { notify(e.message, true); }
  });

  $("saveBattBtn").addEventListener("click", async () => {
    try {
      await saveUpdates({
        BATT_SAVE_ENABLE: $("cfgBattEnable").checked ? "1" : "0",
        BATT_SAVE_PCT: String(Math.round(Number($("cfgBattPct").value || 19))),
        BATT_SAVE_EXIT_PCT: String(Math.round(Number($("cfgBattExitPct").value || 23))),
        BATT_SAVE_SKIP_CHARGING: $("cfgBattSkipChg").checked ? "1" : "0",
        BATT_SAVE_MAX_P0: pickerValues.cfgBattP0, BATT_SAVE_MAX_P2: pickerValues.cfgBattP2,
        BATT_SAVE_MAX_P5: pickerValues.cfgBattP5, BATT_SAVE_MAX_P7: pickerValues.cfgBattP7,
        BATT_SAVE_GPU_MAX_PWRLEVEL: pickerValues.cfgBattGpu,
      }, "Saved battery conservation limits");
    } catch (e) { notify(e.message, true); }
  });

  $("saveCfgBtn").addEventListener("click", async () => {
    try {
      const thMc = Math.round(Number($("cfgThrottleC").value || 40) * 1000);
      await saveUpdates({
        MODE: currentMode,
        HIGH_LOAD_PCT: String(Math.round(Number($("cfgHighLoad").value || 70))),
        LOW_LOAD_EXIT_PCT: String(Math.round(Number($("cfgExitLoad").value || 55))),
        POLL_MS: String(Math.round(Number($("cfgPollMs").value || 800))),
        GPU_GAME_BUSY_PCT: String(Math.round(Number($("cfgGpuBusy").value || 75))),
        GPU_GAME_MIN_CPU_PCT: String(Math.round(Number($("cfgGpuMinCpu").value || 30))),
        THROTTLE_T1_MC: String(thMc), THROTTLE_T2_MC: String(thMc + 2000),
        THROTTLE_T3_MC: String(thMc + 4000), THROTTLE_T4_MC: String(thMc + 6000),
        ENFORCE_HW_MIN: $("cfgHwMin").checked ? "1" : "0",
        TUNE_SCHED: $("cfgSched").checked ? "1" : "0",
        TUNE_INPUT_BOOST: $("cfgInput").checked ? "1" : "0",
        GPU_GAME_HEURISTIC: $("cfgGpuHeur").checked ? "1" : "0",
        NOTIFY_EVENTS: $("cfgNotify").checked ? "1" : "0",
      }, "Saved tuning & reloaded engine");
    } catch (e) { notify(e.message, true); }
  });

  $("appProfArea").addEventListener("input", (e) => validateAppProfiles(e.target.value));

  const bindListSave = (btnId, areaId, path, label, validator) => {
    $(btnId).addEventListener("click", async () => {
      try {
        const txt = $(areaId).value.replace(/\r\n/g, "\n").replace(/\n*$/, "\n");
        if (validator && !validator(txt)) {
          notify("Fix highlighted lines before saving", true);
          return;
        }
        await saveTextFile(path, txt, true);
        notify(`Saved ${label}`);
      } catch (e) { notify(e.message, true); }
    });
  };
  bindListSave("saveGamesBtn", "gamesArea", GAMES_PATH, "games list");
  bindListSave("saveExclBtn", "exclArea", EXCL_PATH, "excluded apps");
  const HELP_CONTENT = {
    guide: {
      title: "Welcome to NEXORA ENGINE X",
      what: "An automatic gearbox, battery saver, and smart thermostat made only for your OnePlus Pad 2. It saves battery when you are chilling and gives full power when you need it.",
      items: [
        "Leave mode on Auto — it handles light browsing, heavy apps, games, low battery, and heat automatically.",
        "Tap any '?' button on a card for a plain-English explanation of that feature.",
        "Use the two Quick Settings tiles (Nexora Cooldown & Nexora Profile) to control things right from your notification shade.",
        "Safety stays intact: emergency chip protection (95–115°C) is never touched."
      ],
      tip: "Never sure what to change? Keep Auto ON and tap the top-right theme menu to switch between Liquid Glass, Dark, or AMOLED."
    },
    hero: {
      title: "Active Profile Card",
      what: "Shows what NEXORA is doing right this second, why it picked that mode, and quick one-tap buttons.",
      items: [
        "Colored dot & big title tell you the live running state (Eco, Performance, Gaming, Battery Saver, or Cooldown).",
        "Pills on the right show heat status (<40°C means no slowdown), 60 Hz Saver, Bypass Power, or Battery Saver.",
        "Cooldown button quickly slows the tablet down to drop heat; Refresh reloads live data immediately."
      ],
      tip: "The app chip shows which app is currently in front — useful when testing Games Whitelist or Per-App Profiles."
    },
    metrics: {
      title: "Live Tablet Vitals",
      what: "Four quick numbers showing how hard your tablet is working and how warm or charged it is.",
      items: [
        "CPU Load: Overall processor work (above 70% triggers full Performance speed in Auto).",
        "GPU Busy: Graphics chip activity for games, video, and animations.",
        "Surface Temp: Tablet body temperature. NEXORA only begins slowing down after 40°C.",
        "Battery: Charge %, charging/discharging state (or Bypass AC), and battery cell temperature."
      ],
      tip: "Idle browsing normally stays under 40% CPU and 25–33°C surface temperature."
    },
    modes: {
      title: "Switch Mode",
      what: "Lets you either trust automatic control (Auto) or manually pick a specific speed & battery style.",
      items: [
        "Auto (Recommended): Switches smoothly by CPU load, games, idle lock, battery %, and heat.",
        "Eco: Caps peak speed lower for cooler temps and longer battery life.",
        "Perf / Gaming: Unlocks full factory speed (still obeys 40°C+ heat protection).",
        "Batt Save: Extra-gentle speeds + optional 60 Hz screen to stretch charge.",
        "Cooldown: Drops CPU & GPU very low to shed heat quickly.",
        "Stock: Pauses module limits and behaves like OnePlus defaults."
      ],
      tip: "Stay on Auto 95% of the time — only tap Cooldown or Gaming manually when you want an instant override."
    },
    tiles: {
      title: "Quick Settings Tiles (1-Tap)",
      what: "Two separate buttons in your top swipe-down shade so you don't even have to open this dashboard.",
      items: [
        "Nexora Cooldown (Snowflake): Tap once to cool down immediately; tap again to return to Auto.",
        "Nexora Profile (Bolt): Tap to open a floating dropdown menu showing all 7 profiles with short descriptions and an ACTIVE badge.",
        "Every tap posts a quick heads-up message telling you what changed in plain English.",
        "Long-press either tile anytime to open the Beginner Guide & one-tap tile adder."
      ],
      tip: "First time setup: open ReSukiSU → Superuser → turn ON root for 'NEXORA Tiles'. Then swipe down twice → Edit (pencil) → drag both tiles into your active Quick Settings!"
    },
    stats: {
      title: "Time in Mode",
      what: "Tracks how long your tablet has spent in each mode since the last reset.",
      items: [
        "Helps you confirm whether Eco and Sleep are doing their job while you browse and lock the tablet.",
        "Counters save automatically every ~28 seconds and survive daemon restarts.",
        "Tap Reset anytime to start a fresh test run."
      ],
      tip: "If Gaming % looks high while you aren't playing, add that app to Excluded Apps in the Games & Log tab."
    },
    clusters: {
      title: "Live Processor Speeds",
      what: "Your Snapdragon 8 Gen 3 groups its 8 CPU cores into 4 teams plus the Adreno 750 GPU.",
      items: [
        "First number = lowest idle speed (always allowed to rest low).",
        "Bold middle number = live speed right now.",
        "Last number = active maximum limit (tinted bar) compared to full factory max.",
        "Efficiency/Balanced handle light tasks; Heavy/Turbo kick in for demanding apps."
      ],
      tip: "Seeing the bright bar bounce low when idle is good — it means your tablet is saving battery!"
    },
    cores: {
      title: "Per-Core Activity",
      what: "Shows how busy each individual core (Core 0 to Core 7) is right now.",
      items: [
        "Cores 0–1 (Silver): Light everyday work.",
        "Cores 2–6 (Gold & Titanium): Medium-to-heavy multitasking and games.",
        "Core 7 (Prime): Burst speed for opening apps and heavy single-core tasks."
      ],
      tip: "Green/blue means relaxed, amber (70%+) means busy, red (85%+) means working near full capacity."
    },
    cooldown: {
      title: "Manual Cooldown Mode",
      what: "A panic-free cool-down button after heavy gaming, fast charging, or outdoor heat.",
      items: [
        "Caps all CPU cores to very low limits and locks GPU to 231 MHz (lowest speed).",
        "Turns off touch input boost and drops refresh rate to 60 Hz (if Auto 60 Hz is ON).",
        "Auto-Exit Target (°C): Set 0 to stop manually, or pick 32–36°C to return to Auto automatically once cooled."
      ],
      tip: "The tablet stays usable for reading or texting while cooling — tap Stop or the Cooldown QS tile when it feels cool again."
    },
    bypass: {
      title: "Auto Bypass Charging",
      what: "Once your battery hits your target %, your charger powers the tablet directly instead of pushing current into the battery cell.",
      items: [
        "Lowers battery heat and slows long-term battery wear while plugged in.",
        "Enable Bypass At (%): Target percentage where charging pauses (default 80%).",
        "Resume Charge At (%): Percentage where normal charging restarts if unplugged or drained (default 75%).",
        "If OxygenOS Charge Limit is enabled lower than your Bypass target, a warning appears automatically."
      ],
      tip: "Keep Bypass at 80% if you often game or work plugged in — it matches OxygenOS's built-in 80% Charge Limit."
    },
    safety: {
      title: "Display Refresh & Charge-Heat Safety",
      what: "Two extra protections that save battery and keep charging gentler on battery health.",
      items: [
        "Auto 60 Hz: Automatically lowers peak refresh rate during Battery Saver & Cooldown, then restores your original rate (like 144 Hz) when done.",
        "Fast-Charge Battery Heat Guard: If battery temperature reaches your trigger (default 38°C) while plugged in, applies a gentle cooling cap until it cools back down."
      ],
      tip: "If you prefer ultra-smooth 90 Hz even while saving battery, tap the 90 Hz quick chip and Save."
    },
    idle: {
      title: "Idle-Lock Battery Saver & DT2W",
      what: "Cuts background drain during long periods when your tablet sits locked, without feeling sluggish when you wake it.",
      items: [
        "After the screen stays off longer than your delay (default 20 min), NEXORA enters Battery Saver mode.",
        "Eco on Double-Tap Wake: Checks every second during sleep so waking the screen jumps straight back to smooth Eco mode."
      ],
      tip: "20 minutes is a great sweet spot — short breaks stay instant while overnight standby sips power."
    },
    battsave: {
      title: "Low Battery Conservation Mode",
      what: "Automatically stretches your final percentage when battery runs low in Auto mode.",
      items: [
        "Trigger Level (%): Switches ON at or below this level (default 19%).",
        "Exit Level (%): Turns OFF once recharged past this level (default 23%).",
        "Pause while charging: Lets the tablet run normally as soon as you plug in a charger."
      ],
      tip: "Raise Trigger Level to 25% or 30% on travel days when you won't have a charger nearby."
    },
    tuning: {
      title: "Load, GPU Detection & 40°C Guard",
      what: "Fine controls for how aggressively Auto mode boosts speed and when thermal protection begins.",
      items: [
        "Boost Above / Return Below: CPU % hysteresis (70% / 55% stops laggy bouncing).",
        "Heat Throttle Start: Surface temperature where gentle slowdown begins (40°C default).",
        "3D Game GPU Threshold + Min CPU: Requires heavy GPU AND real CPU load so blur UI or video players don't fake a game.",
        "Event Notifications: Optional Android status-bar alerts when Cooldown or Battery Saver turn on."
      ],
      tip: "Tap Defaults if you ever want to jump back to the tested safe settings, then tap Save Tuning & Reload."
    },
    appearance: {
      title: "Dashboard Appearance",
      what: "Lets you customize how this control panel looks and how much GPU blur it uses.",
      items: [
        "Liquid Glass / Liquid Dark: Soft frosted refractive glass with ambient glow.",
        "ColorOS 17 / ColorOS Dark: Clean aquamorphic styling matching OxygenOS.",
        "AMOLED / Minimal: Pure black or flat dark slate with zero blur.",
        "Reduce glass blur: Forces solid cards so opening this panel uses almost zero GPU."
      ],
      tip: "The exact same theme switcher and Reduce blur toggle are also inside the top-right menu button."
    },
    games: {
      title: "Gaming Whitelist",
      what: "List of game package names (one per line) that always get full CPU & GPU turbo below 40°C when opened in Auto mode.",
      items: [
        "Find a game's package name in App Info or in the 'App:' chip on Overview while running it.",
        "No reboot needed — tap Save Games List and the engine reloads immediately."
      ],
      tip: "Most popular games are already included or detected automatically, so only add games that don't trigger Gaming mode."
    },
    exclude: {
      title: "Excluded Apps",
      what: "Apps that should NEVER be mistaken for a 3D game by the automatic GPU game detector.",
      items: [
        "Great for WebUI managers, PDF/note readers, browsers, and streaming/video players.",
        "NEXORA Tiles, ReSukiSU, KsuWebUI, Settings, and System UI are already excluded by default."
      ],
      tip: "If an app keeps showing 'Game (gpu_heuristic)' in the log when it isn't a game, add its package name here."
    },
    profiles: {
      title: "Per-App Profiles",
      what: "Pin individual apps to your preferred mode automatically whenever you open them in Auto mode.",
      items: [
        "Format: package=mode (one per line).",
        "Allowed modes: eco, perf, gaming, or batt_save.",
        "Example: com.freenotes.freenotes=eco keeps note-taking cool and long-lasting."
      ],
      tip: "Don't worry about typos — NEXORA checks every line before saving and warns you if a format looks wrong."
    },
    log: {
      title: "Activity Log",
      what: "A live history showing the latest 50 decisions made by NEXORA ENGINE X.",
      items: [
        "Switches: Every time the engine moves between Eco, Perf, Gaming, Battery Saver, or Cooldown.",
        "Thermal: Heat throttling steps (T1–T4) or Charge-Heat Guard activations.",
        "Battery: Low-battery saver, bypass charging, and 60 Hz refresh-rate changes."
      ],
      tip: "Tap the filter pills (Switches, Thermal, Battery) to cut through clutter and check exactly what happened."
    }
  };

  function openHelp(key) {
    const h = HELP_CONTENT[key] || HELP_CONTENT.guide;
    $("helpTitle").textContent = h.title;
    $("helpWhat").textContent = h.what;
    $("helpList").innerHTML = h.items.map((txt) => `<li>${txt}</li>`).join("");
    $("helpTip").textContent = h.tip;
    $("helpBackdrop").classList.remove("hidden");
  }

  function closeHelp() {
    $("helpBackdrop").classList.add("hidden");
  }

  function initHelp() {
    document.querySelectorAll("[data-help]").forEach((btn) => {
      btn.addEventListener("click", (e) => {
        e.stopPropagation();
        setMenuOpen(false);
        openHelp(btn.dataset.help);
      });
    });
    $("helpCloseBtn").addEventListener("click", closeHelp);
    $("helpDoneBtn").addEventListener("click", closeHelp);
    $("helpBackdrop").addEventListener("click", (e) => {
      if (e.target === $("helpBackdrop")) closeHelp();
    });
  }

  bindListSave("saveAppProfBtn", "appProfArea", APP_PROF_PATH, "per-app profiles", validateAppProfiles);

  $("refreshBtn").addEventListener("click", () => { loadStatus(); loadAllConfigs(); notify("Refreshed live data"); });

  initAppearance();
  initTabs();
  initPresets();
  initPickers();
  initHelp();
  initMeterDom();
  initLogFilters();
  loadAllConfigs();
  loadStatus();
  timer = setInterval(loadStatus, 2000);
  window.addEventListener("beforeunload", () => timer && clearInterval(timer));
})();
