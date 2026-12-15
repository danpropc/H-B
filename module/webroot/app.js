(function () {
  'use strict';

  const MOD_DIR = window.KsuBridge.getModuleDir();
  const CLI = `sh "${MOD_DIR}/bin/cli.sh"`;

  const APPS = [
    { key: 'APP_TIKTOK', name: 'TikTok & TikTok Live', short: 'TT', color: '#111827', domains: 'tiktok.com, tiktokv.com, tiktokcdn.com, byteoversea.com' },
    { key: 'APP_YOUTUBE', name: 'YouTube & Shorts', short: 'YT', color: '#dc2626', domains: 'googlevideo.com, youtube.com, youtu.be, ytimg.com' },
    { key: 'APP_FACEBOOK', name: 'Facebook & Reels', short: 'FB', color: '#2563eb', domains: 'fbcdn.net, fb.watch, facebook.com, fbsbx.com' },
    { key: 'APP_INSTAGRAM', name: 'Instagram & Reels', short: 'IG', color: '#db2777', domains: 'instagram.com, cdninstagram.com, ig.me' },
    { key: 'APP_NETFLIX', name: 'Netflix', short: 'NF', color: '#b91c1c', domains: 'netflix.com, nflxvideo.net, nflxso.net' },
    { key: 'APP_TWITCH', name: 'Twitch Livestream', short: 'TW', color: '#7c3aed', domains: 'twitch.tv, ttvnw.net, jtvnw.net' },
    { key: 'APP_SHOPEE_LIVE', name: 'Shopee Live & Video', short: 'SP', color: '#ea580c', domains: 'livestream.shopee.vn, vod.susercontent.com' },
    { key: 'APP_BILIBILI', name: 'Bilibili & Douyin', short: 'BL', color: '#0284c7', domains: 'bilibili.com, bilivideo.com, douyin.com, douyinvod.com' },
  ];

  // Các chế độ cấu hình nhanh (giữ nguyên đầy đủ trên trang Tổng quan)
  const PROFILES = {
    saver: {
      ENABLED: 1,
      SPEED_LIMIT_ENABLED: 1,
      SPEED_LIMIT_SCOPE: 'per_device',
      DOWNLOAD_KBPS: 2048,
      UPLOAD_KBPS: 1024,
      THROTTLE_KBPS: 256,
      APP_TIKTOK: 'block',
      APP_YOUTUBE: 'block',
      APP_FACEBOOK: 'throttle',
      APP_INSTAGRAM: 'block',
      APP_NETFLIX: 'block',
      APP_TWITCH: 'block',
      APP_SHOPEE_LIVE: 'block',
      APP_BILIBILI: 'block',
    },
    balanced: {
      ENABLED: 1,
      SPEED_LIMIT_ENABLED: 1,
      SPEED_LIMIT_SCOPE: 'per_device',
      DOWNLOAD_KBPS: 5000,
      UPLOAD_KBPS: 2000,
      THROTTLE_KBPS: 300,
      APP_TIKTOK: 'block',
      APP_YOUTUBE: 'throttle',
      APP_FACEBOOK: 'allow',
      APP_INSTAGRAM: 'allow',
      APP_NETFLIX: 'block',
      APP_TWITCH: 'block',
      APP_SHOPEE_LIVE: 'allow',
      APP_BILIBILI: 'block',
    },
    video_only: {
      ENABLED: 1,
      SPEED_LIMIT_ENABLED: 0,
      DOWNLOAD_KBPS: 0,
      UPLOAD_KBPS: 0,
      THROTTLE_KBPS: 300,
      APP_TIKTOK: 'block',
      APP_YOUTUBE: 'block',
      APP_FACEBOOK: 'allow',
      APP_INSTAGRAM: 'block',
      APP_NETFLIX: 'block',
      APP_TWITCH: 'block',
      APP_SHOPEE_LIVE: 'block',
      APP_BILIBILI: 'block',
    },
    gentle: {
      ENABLED: 1,
      SPEED_LIMIT_ENABLED: 1,
      SPEED_LIMIT_SCOPE: 'per_device',
      DOWNLOAD_KBPS: 4096,
      UPLOAD_KBPS: 1536,
      THROTTLE_KBPS: 256,
      APP_TIKTOK: 'throttle',
      APP_YOUTUBE: 'throttle',
      APP_FACEBOOK: 'throttle',
      APP_INSTAGRAM: 'throttle',
      APP_NETFLIX: 'throttle',
      APP_TWITCH: 'throttle',
      APP_SHOPEE_LIVE: 'throttle',
      APP_BILIBILI: 'throttle',
    },
  };

  // Cấu hình nhanh Tối ưu Pin 24/7 & Thermal Guard 4 cấp (<38°C)
  const BAT_PRESETS = {
    balanced: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'balanced',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_REFRESH_60HZ: 0,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 0,
      BAT_HOTSPOT_SAVER: 1,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 0,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
      BAT_THERMAL_60HZ: 1,
    },
    extreme78: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'extreme',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_REFRESH_60HZ: 0,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 1,
      BAT_HOTSPOT_SAVER: 1,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 0,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
      BAT_THERMAL_60HZ: 1,
    },
    survival: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'extreme',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_REFRESH_60HZ: 1,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 1,
      BAT_HOTSPOT_SAVER: 1,
      BAT_ALWAYS_BATTERY_SAVER: 1,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 1,
      BAT_CHARGE_LIMIT_PCT: 80,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 37,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
      BAT_THERMAL_60HZ: 1,
    },
  };

  let serverData = null;
  let draftConfig = null;
  let dirty = false;
  let prevStats = null;
  let toastTimer = null;
  // Giữ trạng thái thanh trượt riêng của từng thiết bị (tránh bị reset khi poll 4s!)
  const clientDraftSliders = {};

  const $ = (id) => document.getElementById(id);

  function showToast(msg) {
    const el = $('toastEl');
    el.textContent = msg;
    el.classList.add('show');
    clearTimeout(toastTimer);
    toastTimer = setTimeout(() => el.classList.remove('show'), 2400);
  }

  window.addEventListener('hsg-toast', (e) => showToast(e.detail));

  function formatSpeed(kbps) {
    const n = Number(kbps) || 0;
    if (n <= 0) return 'Không giới hạn';
    if (n >= 1000) return `${(n / 1000).toFixed(n % 1000 === 0 ? 0 : 1)} Mbps`;
    return `${Math.round(n)} Kbps`;
  }

  function formatSpeedShort(kbps) {
    const n = Number(kbps) || 0;
    if (n <= 0) return '∞';
    if (n >= 1000) return `${(n / 1000).toFixed(n % 1000 === 0 ? 0 : 1)}M`;
    return `${Math.round(n)}K`;
  }

  function formatLiveRate(kbps) {
    const n = Number(kbps) || 0;
    if (n >= 1000) return `${(n / 1000).toFixed(2)} Mbps`;
    return `${Math.round(n)} Kbps`;
  }

  function utf8ToBase64(str) {
    const bytes = new TextEncoder().encode(str);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) {
      bin += String.fromCharCode(bytes[i]);
    }
    return btoa(bin);
  }

  function setDirty(flag) {
    dirty = flag;
    $('saveBar').classList.toggle('show', dirty);
  }

  function initTheme() {
    const saved = localStorage.getItem('hsg_theme');
    if (saved) {
      document.documentElement.setAttribute('data-theme', saved);
    } else if (window.matchMedia && window.matchMedia('(prefers-color-scheme: light)').matches) {
      document.documentElement.setAttribute('data-theme', 'light');
    }
    $('btnTheme').addEventListener('click', () => {
      const cur = document.documentElement.getAttribute('data-theme') === 'light' ? 'dark' : 'light';
      document.documentElement.setAttribute('data-theme', cur);
      localStorage.setItem('hsg_theme', cur);
    });
  }

  function initTabs() {
    const btns = document.querySelectorAll('.nav-btn');
    btns.forEach((btn) => {
      btn.addEventListener('click', () => {
        const target = btn.getAttribute('data-tab');
        btns.forEach((b) => b.classList.toggle('active', b === btn));
        document.querySelectorAll('.tab-panel').forEach((p) => {
          p.classList.toggle('active', p.id === `tab-${target}`);
        });
        if (target === 'devices') {
          fetchLogs();
        }
      });
    });
  }

  function renderAppCards() {
    const list = $('appList');
    list.innerHTML = '';
    APPS.forEach((app) => {
      const mode = (draftConfig && draftConfig[app.key]) || 'allow';
      const item = document.createElement('div');
      item.className = 'app-item';
      item.innerHTML = `
        <div class="app-top">
          <div class="app-badge" style="background:${app.color}">${app.short}</div>
          <div class="app-info">
            <div class="app-name">${app.name}</div>
            <div class="app-domains">${app.domains}</div>
          </div>
        </div>
        <div class="seg-control">
          <button class="seg-btn ${mode === 'allow' ? 'active-allow' : ''}" data-app="${app.key}" data-mode="allow">Cho phép</button>
          <button class="seg-btn ${mode === 'throttle' ? 'active-throttle' : ''}" data-app="${app.key}" data-mode="throttle">Bóp tốc</button>
          <button class="seg-btn ${mode === 'block' ? 'active-block' : ''}" data-app="${app.key}" data-mode="block">Chặn hẳn</button>
        </div>
      `;
      list.appendChild(item);
    });

    list.querySelectorAll('.seg-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (!draftConfig) return;
        const key = btn.getAttribute('data-app');
        const mode = btn.getAttribute('data-mode');
        draftConfig[key] = mode;
        setDirty(true);
        renderAppCards();
      });
    });
  }

  function renderCustomDomains() {
    if (!draftConfig) return;
    const cmode = draftConfig.CUSTOM_DOMAINS_MODE || 'block';
    $('btnCustomBlock').className = `seg-btn ${cmode === 'block' ? 'active-block' : ''}`;
    $('btnCustomThrottle').className = `seg-btn ${cmode === 'throttle' ? 'active-throttle' : ''}`;

    const container = $('customDomainTags');
    const domains = (draftConfig.CUSTOM_DOMAINS || '').split(',').filter(Boolean);
    container.innerHTML = '';
    if (domains.length === 0) {
      container.innerHTML = '<span style="font-size:12px;color:var(--text-muted);">Chưa có tên miền tùy chỉnh nào.</span>';
      return;
    }
    domains.forEach((d) => {
      const tag = document.createElement('span');
      tag.className = 'tag';
      const txt = document.createElement('span');
      txt.textContent = d;
      const rm = document.createElement('button');
      rm.type = 'button';
      rm.textContent = '×';
      rm.title = 'Xóa tên miền';
      rm.addEventListener('click', () => {
        const next = domains.filter((x) => x !== d);
        draftConfig.CUSTOM_DOMAINS = next.join(',');
        setDirty(true);
        renderCustomDomains();
      });
      tag.appendChild(txt);
      tag.appendChild(rm);
      container.appendChild(tag);
    });
  }

  function updateSpeedUI() {
    if (!draftConfig) return;
    const enabled = Number(draftConfig.SPEED_LIMIT_ENABLED) === 1;
    const scope = draftConfig.SPEED_LIMIT_SCOPE || 'per_device';

    $('cfgSpeedEnabled').checked = enabled;
    $('speedControlsWrap').style.opacity = enabled ? '1' : '0.45';
    $('speedControlsWrap').style.pointerEvents = enabled ? 'auto' : 'none';

    $('btnScopePerDevice').className = `seg-btn ${scope === 'per_device' ? 'active-allow' : ''}`;
    $('btnScopeShared').className = `seg-btn ${scope === 'shared' ? 'active-allow' : ''}`;
    $('scopeHint').textContent = scope === 'per_device'
      ? 'Mỗi thiết bị kết nối nhận riêng tối đa mức tốc độ bên dưới (có thể kéo thanh tốc độ riêng cho từng máy trong tab Thiết bị).'
      : 'Toàn bộ thiết bị kết nối chia chung tổng băng thông bên dưới (vẫn có thể kéo thanh tốc độ riêng cho từng máy trong tab Thiết bị).';

    const dl = Number(draftConfig.DOWNLOAD_KBPS) || 0;
    const ul = Number(draftConfig.UPLOAD_KBPS) || 0;
    const thr = Number(draftConfig.THROTTLE_KBPS) || 300;

    $('rangeDl').value = Math.min(50000, dl);
    $('rangeUl').value = Math.min(30000, ul);
    $('rangeThr').value = Math.min(2048, Math.max(64, thr));

    $('labelDlVal').textContent = formatSpeed(dl);
    $('labelUlVal').textContent = formatSpeed(ul);
    $('labelThrVal').textContent = formatSpeed(thr);

    document.querySelectorAll('.chip-row[data-target]').forEach((row) => {
      const target = row.getAttribute('data-target');
      if (target === 'charge' || target === 'maxtemp') return;
      const cur = target === 'dl' ? dl : target === 'ul' ? ul : thr;
      row.querySelectorAll('.chip').forEach((chip) => {
        chip.classList.toggle('active', Number(chip.getAttribute('data-val')) === cur);
      });
    });
  }

  function updateBatteryUI() {
    if (!draftConfig) return;
    const batOn = Number(draftConfig.BAT_OPT_ENABLED) === 1;
    const prof = draftConfig.BAT_PROFILE || 'extreme';
    const chgOn = Number(draftConfig.BAT_CHARGE_LIMIT_ENABLED) === 1;
    const chgPct = Number(draftConfig.BAT_CHARGE_LIMIT_PCT) || 80;
    const thOn = Number(draftConfig.BAT_THERMAL_GUARD) === 1;
    const maxTemp = Math.min(44, Math.max(35, Number(draftConfig.BAT_MAX_TEMP_C) || 38));
    const thPause = Number(draftConfig.BAT_THERMAL_PAUSE_CHARGE) === 1;
    const thKeep = Number(draftConfig.BAT_THERMAL_KEEP_CHARGING) !== 0;
    const th60 = Number(draftConfig.BAT_THERMAL_60HZ) === 1;

    $('cfgBatEnabled').checked = batOn;
    $('batControlsCard').style.opacity = batOn ? '1' : '0.45';
    $('batControlsCard').style.pointerEvents = batOn ? 'auto' : 'none';
    $('thermalGuardCard').style.opacity = batOn ? '1' : '0.45';
    $('thermalGuardCard').style.pointerEvents = batOn ? 'auto' : 'none';

    $('cfgThermalGuard').checked = thOn;
    $('cfgThermalPauseCharge').checked = thPause;
    $('cfgThermalKeepCharging').checked = thKeep;
    $('cfgThermal60Hz').checked = th60;
    $('thermalControlsWrap').style.opacity = thOn ? '1' : '0.45';
    $('thermalControlsWrap').style.pointerEvents = thOn ? 'auto' : 'none';
    $('rangeMaxTemp').value = maxTemp;
    $('labelMaxTemp').textContent = `${maxTemp}°C`;
    const l1 = (maxTemp - 2.5).toFixed(1);
    const l2 = (maxTemp - 1.5).toFixed(1);
    const l3 = (maxTemp - 0.5).toFixed(1);
    const l4 = (maxTemp + 1.2).toFixed(1);
    $('thermalThresholdHint').textContent = thKeep
      ? `Cấp 1 (${l1}°C): ~2A • Cấp 2 (${l2}°C): ~1.2A • Cấp 3 (${l3}°C): sạc duy trì ~0.5–0.6A (vẫn sạc, giữ <${maxTemp}°C) • Khẩn cấp: ${l4}°C.`
      : `Cấp 1 (${l1}°C): ~2A • Cấp 2 (${l2}°C): ~1.2A • Cấp 3 (${l3}°C): ngắt sạc cứng để hạ nhiệt nhanh.`;

    const tempRow = document.querySelector('.chip-row[data-target="maxtemp"]');
    if (tempRow) {
      tempRow.querySelectorAll('.chip').forEach((chip) => {
        chip.classList.toggle('active', Number(chip.getAttribute('data-val')) === maxTemp);
      });
    }

    $('btnBatBalanced').className = `seg-btn ${prof === 'balanced' ? 'active-allow' : ''}`;
    $('btnBatExtreme').className = `seg-btn ${prof === 'extreme' ? 'active-throttle' : ''}`;

    $('cfgBatDoze').checked = Number(draftConfig.BAT_AGGRESSIVE_DOZE) === 1;
    $('cfgBatScreenSleep').checked = Number(draftConfig.BAT_SCREEN_OFF_SLEEP) === 1;
    $('cfgBatCpuCap').checked = Number(draftConfig.BAT_CPU_POWER_CAP) === 1;
    $('cfgBatBgScan').checked = Number(draftConfig.BAT_DISABLE_BG_SCAN) === 1;
    $('cfgBat60Hz').checked = Number(draftConfig.BAT_REFRESH_60HZ) === 1;
    $('cfgBatAlwaysSaver').checked = Number(draftConfig.BAT_ALWAYS_BATTERY_SAVER) === 1;
    $('cfgBatStandby').checked = Number(draftConfig.BAT_APP_STANDBY_RESTRICT) === 1;
    $('cfgBatGmsDoze').checked = Number(draftConfig.BAT_GMS_DOZE) === 1;
    $('cfgBatHotspotSaver').checked = Number(draftConfig.BAT_HOTSPOT_SAVER) === 1;
    $('cfgBatChargeLimit').checked = chgOn;

    $('chargeLimitSliderWrap').style.opacity = chgOn ? '1' : '0.45';
    $('chargeLimitSliderWrap').style.pointerEvents = chgOn ? 'auto' : 'none';
    $('rangeChargePct').value = chgPct;
    $('labelChargePct').textContent = `${chgPct}%`;

    const chgRow = document.querySelector('.chip-row[data-target="charge"]');
    if (chgRow) {
      chgRow.querySelectorAll('.chip').forEach((chip) => {
        chip.classList.toggle('active', Number(chip.getAttribute('data-val')) === chgPct);
      });
    }

    // Live battery & 4-stage Thermal Guard telemetry
    const b = (serverData && serverData.battery) || {};
    const cap = Number(b.capacity) || 0;
    const temp = Number(b.temp_c) || 0;
    const curr = Number(b.current_ma) || 0;
    const volt = Number(b.voltage_mv) || 0;
    const thLvl = Number(b.thermal_level) || 0;

    $('batCapVal').textContent = `${cap}%`;
    $('batStatusVal').textContent = `Trạng thái: ${b.status || '--'}`;
    $('batTempVal').textContent = `${temp.toFixed(1)}°C`;
    $('batTempVal').style.color = (thLvl >= 4 || temp >= maxTemp + 0.5)
      ? 'var(--danger)'
      : (thLvl >= 1 || temp >= maxTemp - 2.0)
        ? 'var(--warn)'
        : 'var(--primary)';
    $('batTempHint').textContent = thLvl === 4
      ? 'Khẩn cấp Cấp 4 (Tạm ngắt sạc làm mát)'
      : thLvl === 3
        ? (thKeep ? `Sạc duy trì Cấp 3 (<${maxTemp}°C)` : 'Cấp 3 (Đã ngắt sạc + hạ sâu)')
        : thLvl === 2
          ? 'Hạ nhiệt Cấp 2 (Sạc chậm ~1.2A)'
          : thLvl === 1
            ? 'Chặn nóng sớm Cấp 1 (Giảm sạc ~2A)'
            : temp >= maxTemp
              ? `Vượt ngưỡng ${maxTemp}°C!`
              : `Mát mẻ (< ${maxTemp}°C)`;
    $('batCurrVal').textContent = `${curr > 0 ? '+' : ''}${curr} mA`;
    $('batVoltVal').textContent = `${volt} mV`;
    if (b.charge_paused) {
      $('batChargeCtrlState').textContent = 'Đang tạm ngắt sạc ✓';
    } else if (b.charge_ctrl_supported && b.charge_throttle_supported) {
      $('batChargeCtrlState').textContent = 'Hỗ trợ sạc duy trì & ngắt sạc ✓';
    } else if (b.charge_ctrl_supported) {
      $('batChargeCtrlState').textContent = 'Hỗ trợ ngắt sạc ✓';
    } else if (b.charge_throttle_supported) {
      $('batChargeCtrlState').textContent = 'Hỗ trợ sạc duy trì siêu mát ✓';
    } else {
      $('batChargeCtrlState').textContent = 'Kernel chưa mở node sạc';
    }

    const pTh = $('pillThermalState');
    if (!batOn || !thOn) {
      pTh.className = 'pill';
      pTh.innerHTML = '<span class="dot"></span> Khống chế nhiệt 24/7: Đang tắt';
    } else if (thLvl === 4) {
      pTh.className = 'pill danger';
      pTh.innerHTML = `<span class="dot"></span> Khẩn cấp • Cấp 4 (Tạm ngắt sạc đến &lt;${maxTemp}°C)`;
    } else if (thLvl === 3) {
      pTh.className = thKeep ? 'pill warn' : 'pill danger';
      pTh.innerHTML = thKeep
        ? `<span class="dot"></span> Sạc duy trì siêu mát • Cấp 3 (~0.5A, giữ &lt;${maxTemp}°C)`
        : `<span class="dot"></span> Bảo vệ &lt;${maxTemp}°C • Cấp 3 (Ngắt sạc + Hạ xung)`;
    } else if (thLvl === 2) {
      pTh.className = 'pill warn';
      pTh.innerHTML = '<span class="dot"></span> Hạ nhiệt mạnh • Cấp 2 (Sạc chậm ~1.2A + CPU/GPU)';
    } else if (thLvl === 1) {
      pTh.className = 'pill info';
      pTh.innerHTML = '<span class="dot"></span> Chặn nóng sớm • Cấp 1 (Giảm sạc ~2A)';
    } else {
      pTh.className = 'pill ok';
      pTh.innerHTML = `<span class="dot"></span> Trạng thái nhiệt 24/7: Mát • Cấp 0 (&lt; ${maxTemp}°C)`;
    }

    $('statDashBat').textContent = `${cap}% • ${temp.toFixed(1)}°C`;
    const pBat = $('pillBattery');
    const batTempClass = (thLvl >= 4 || temp >= maxTemp + 0.5)
      ? 'danger'
      : (thLvl >= 2 || temp >= maxTemp - 1.5)
        ? 'warn'
        : (batOn ? 'ok' : '');
    pBat.className = batTempClass ? `pill ${batTempClass}` : 'pill';
    if (batOn) {
      const thSuffix = thLvl > 0 ? ` • Cấp ${thLvl}` : '';
      pBat.innerHTML = `<span class="dot"></span> Pin 24/7: ${prof === 'extreme' ? 'Cực hạn' : 'Cân bằng'} (${temp.toFixed(1)}°C${thSuffix})`;
    } else {
      pBat.innerHTML = `<span class="dot"></span> Pin: Mặc định (${temp.toFixed(1)}°C)`;
    }
  }

  function renderDashboardAndSettings() {
    if (!serverData || !draftConfig) return;

    $('versionLabel').textContent = `KernelSU Module • v${serverData.version || '1.6.0'}`;
    $('cfgEnabled').checked = Number(draftConfig.ENABLED) === 1;

    const pHotspot = $('pillHotspot');
    if (serverData.hotspot_active) {
      pHotspot.className = 'pill ok';
      pHotspot.innerHTML = `<span class="dot"></span> Hotspot: ${escapeHtml(serverData.active_iface)}`;
    } else {
      pHotspot.className = 'pill warn';
      pHotspot.innerHTML = '<span class="dot"></span> Hotspot: Chưa bật';
    }

    const pDaemon = $('pillDaemon');
    pDaemon.className = serverData.daemon_running ? 'pill ok' : 'pill danger';
    const dModeLabel = serverData.daemon_mode === 'netlink_event' ? 'Netlink (0% CPU)' : 'Low-Power';
    pDaemon.innerHTML = `<span class="dot"></span> Daemon: ${serverData.daemon_running ? dModeLabel : 'Đã dừng'}`;

    const pRules = $('pillRules');
    if (Number(draftConfig.ENABLED) !== 1) {
      pRules.className = 'pill';
      pRules.innerHTML = '<span class="dot"></span> Quy tắc: Đã tắt';
    } else if (serverData.rules_active) {
      pRules.className = 'pill info';
      const dlMode = (serverData.tc_modes && serverData.tc_modes.dl) || 'auto';
      pRules.innerHTML = `<span class="dot"></span> Đang lọc (${escapeHtml(dlMode)})`;
    } else {
      pRules.className = 'pill warn';
      pRules.innerHTML = '<span class="dot"></span> Chờ bật Wi-Fi Hotspot';
    }

    const pAdblock = $('pillAdblock');
    const hostsCount = Number(serverData.hosts_count) || 0;
    pAdblock.title = '';
    if (Number(draftConfig.ADBLOCK_HOSTS_ENABLED) !== 1) {
      pAdblock.className = 'pill';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock DNS: Tắt';
    } else if (serverData.dnsmasq_running) {
      pAdblock.className = 'pill ok';
      pAdblock.innerHTML = `<span class="dot"></span> AdBlock :5354 (${hostsCount.toLocaleString()} hosts)`;
    } else if (serverData.capabilities && !serverData.capabilities.dnsmasq) {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> Thiếu dnsmasq';
    } else if (serverData.hotspot_active) {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock: Dự phòng iptables';
      if (serverData.dnsmasq_err) pAdblock.title = serverData.dnsmasq_err;
    } else {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock: Chờ Hotspot';
    }

    $('hostsInfoText').textContent = hostsCount > 0
      ? `Phát hiện ${hostsCount.toLocaleString()} tên miền chặn quảng cáo trong /system/etc/hosts (AdAway / Re-Malwack) — tự động chia sẻ qua dnsmasq (:5354).`
      : 'Mở rộng /system/etc/hosts (AdAway / Re-Malwack) & danh sách app bị chặn sang thiết bị Hotspot qua dnsmasq (:5354).';

    if (Number(draftConfig.ENABLED) !== 1) {
      $('heroSubtitle').textContent = 'Hotspot Guard đang tắt. Bật công tắc để tự động giới hạn khi phát Wi-Fi.';
    } else if (serverData.hotspot_active) {
      $('heroSubtitle').textContent = `Đang bảo vệ Wi-Fi Hotspot trên giao diện ${serverData.active_iface}.`;
    } else {
      $('heroSubtitle').textContent = 'Sẵn sàng (0% CPU nền) — tự động kích hoạt ngay khi bạn bật Điểm phát sóng Wi-Fi.';
    }

    const st = serverData.stats || {};
    if (prevStats && st.ts > prevStats.ts && serverData.hotspot_active) {
      const dt = st.ts - prevStats.ts;
      const dlKbps = Math.max(0, ((st.tx_bytes - prevStats.tx_bytes) * 8) / (dt * 1000));
      const ulKbps = Math.max(0, ((st.rx_bytes - prevStats.rx_bytes) * 8) / (dt * 1000));
      $('statDlSpeed').textContent = formatLiveRate(dlKbps);
      $('statUlSpeed').textContent = formatLiveRate(ulKbps);
    } else if (!serverData.hotspot_active) {
      $('statDlSpeed').textContent = '0 Kbps';
      $('statUlSpeed').textContent = '0 Kbps';
    }
    prevStats = { ...st };

    const scopeLabel = (draftConfig.SPEED_LIMIT_SCOPE || 'per_device') === 'per_device' ? 'mỗi máy' : 'tổng';
    $('statDlCap').textContent = Number(draftConfig.SPEED_LIMIT_ENABLED) === 1
      ? `Giới hạn (${scopeLabel}): ${formatSpeed(draftConfig.DOWNLOAD_KBPS)}`
      : 'Giới hạn: Đang tắt';
    $('statUlCap').textContent = Number(draftConfig.SPEED_LIMIT_ENABLED) === 1
      ? `Giới hạn (${scopeLabel}): ${formatSpeed(draftConfig.UPLOAD_KBPS)}`
      : 'Giới hạn: Đang tắt';

    $('statBlockedPkts').textContent = (st.blocked_pkts || 0).toLocaleString();
    const blockedCount = APPS.filter((a) => draftConfig[a.key] === 'block').length;
    const throttledCount = APPS.filter((a) => draftConfig[a.key] === 'throttle').length;
    $('statBlockedApps').textContent = `Chặn: ${blockedCount} • Bóp: ${throttledCount}`;
    $('statClientCount').textContent = `Thiết bị kết nối: ${(serverData.clients || []).length}`;

    // Interface selector
    const sel = $('cfgIface');
    const prevVal = draftConfig.HOTSPOT_IFACE || 'auto';
    const candidates = Array.from(new Set([...(serverData.candidate_ifaces || []), ...(serverData.active_iface ? [serverData.active_iface] : [])]));
    sel.innerHTML = '<option value="auto">Tự động phát hiện (Khuyên dùng)</option>';
    candidates.forEach((iface) => {
      const opt = document.createElement('option');
      opt.value = iface;
      opt.textContent = iface === serverData.active_iface ? `${iface} (Đang phát)` : iface;
      sel.appendChild(opt);
    });
    if (prevVal !== 'auto' && !candidates.includes(prevVal)) {
      const opt = document.createElement('option');
      opt.value = prevVal;
      opt.textContent = prevVal;
      sel.appendChild(opt);
    }
    sel.value = prevVal;

    // Capabilities pills
    const caps = serverData.capabilities || {};
    const capItems = [
      ['tc', 'Traffic Control (tc)'],
      ['connbytes', 'DPI siêu nhẹ (connbytes)'],
      ['dnsmasq', 'AdBlock Proxy (dnsmasq)'],
      ['conntrack', 'Conntrack Flush'],
      ['iptables', 'iptables'],
      ['ip6tables', 'IPv6 (ip6tables)'],
      ['string', 'Lọc tên miền (xt_string)'],
      ['connmark', 'Bóp app (connmark)'],
      ['hashlimit', 'Dự phòng hashlimit'],
      ['mac', 'Chặn MAC (xt_mac)'],
    ];
    const capWrap = $('capPills');
    capWrap.innerHTML = '';
    capItems.forEach(([k, label]) => {
      const span = document.createElement('span');
      span.className = `pill ${caps[k] ? 'ok' : 'warn'}`;
      span.textContent = `${caps[k] ? '✓' : '✕'} ${label}`;
      capWrap.appendChild(span);
    });

    // AdBlock & Advanced toggles
    $('cfgAdblockHosts').checked = Number(draftConfig.ADBLOCK_HOSTS_ENABLED) === 1;
    $('cfgBlockIpv6Dns').checked = Number(draftConfig.BLOCK_IPV6_DNS) === 1;
    const upSel = $('cfgUpstreamDns');
    const upVal = draftConfig.UPSTREAM_DNS || '1.1.1.1,8.8.8.8';
    if (!Array.from(upSel.options).some((o) => o.value === upVal)) {
      const opt = document.createElement('option');
      opt.value = upVal;
      opt.textContent = `Tùy chỉnh (${upVal})`;
      upSel.appendChild(opt);
    }
    upSel.value = upVal;

    $('cfgBlockQuic').checked = Number(draftConfig.BLOCK_QUIC) === 1;
    $('cfgBlockDot').checked = Number(draftConfig.BLOCK_DOT) === 1;
    $('cfgFilterIpv6').checked = Number(draftConfig.FILTER_IPV6) === 1;
    $('cfgDisableOffload').checked = Number(draftConfig.DISABLE_TETHER_OFFLOAD) === 1;
    $('cfgBlockLocal').checked = Number(draftConfig.BLOCK_LOCAL_APPS) === 1;

    updateSpeedUI();
    updateBatteryUI();
    renderAppCards();
    renderCustomDomains();
    renderClients();
  }

  function parseClientLimitsList(str) {
    return (str || '').split(',').filter(Boolean).map((entry) => {
      const [mac, dl, ul] = entry.split('|');
      return { mac, dl: Number(dl) || 0, ul: Number(ul) || 0 };
    }).filter((x) => x.mac);
  }

  function renderClients() {
    const wrap = $('clientList');
    const clients = (serverData && serverData.clients) || [];

    // Tránh vẽ lại DOM khi người dùng đang kéo thanh trượt trên thẻ thiết bị
    const activeEl = document.activeElement;
    if (activeEl && activeEl.tagName === 'INPUT' && activeEl.type === 'range' && wrap.contains(activeEl)) {
      return;
    }

    wrap.innerHTML = '';

    if (clients.length === 0) {
      wrap.innerHTML = `<div class="empty-state">${
        serverData && serverData.hotspot_active
          ? 'Chưa có thiết bị nào kết nối vào Wi-Fi Hotspot.'
          : 'Hãy bật Điểm phát sóng Wi-Fi trên điện thoại để điều chỉnh tốc độ từng thiết bị kết nối.'
      }</div>`;
    } else {
      clients.forEach((c) => {
        const defDl = Number((draftConfig && draftConfig.DOWNLOAD_KBPS) || 5000);
        const defUl = Number((draftConfig && draftConfig.UPLOAD_KBPS) || 2000);
        const savedDl = c.custom_limit ? Number(c.limit_dl) : defDl;
        const savedUl = c.custom_limit ? Number(c.limit_ul) : defUl;

        const draft = clientDraftSliders[c.mac];
        const curDl = draft ? draft.dl : savedDl;
        const curUl = draft ? draft.ul : savedUl;
        const hasPending = Boolean(draft && (draft.dl !== savedDl || draft.ul !== savedUl || !c.custom_limit));

        const div = document.createElement('div');
        div.className = 'client-item';

        let badge = '';
        if (c.blocked) {
          badge = '<span class="pill danger">Đã chặn mạng</span>';
        } else if (c.vip) {
          badge = '<span class="pill ok">VIP không giới hạn</span>';
        } else if (c.custom_limit) {
          badge = `<span class="pill info">Riêng: ↓${formatSpeedShort(c.limit_dl)} / ↑${formatSpeedShort(c.limit_ul)}</span>`;
        } else if (draftConfig && Number(draftConfig.SPEED_LIMIT_ENABLED) === 1) {
          badge = `<span class="pill">Mặc định: ↓${formatSpeedShort(defDl)} / ↑${formatSpeedShort(defUl)}</span>`;
        } else {
          badge = '<span class="pill">Không giới hạn</span>';
        }

        const sliderDisabled = c.blocked || c.vip;
        div.innerHTML = `
          <div class="client-head">
            <div>
              <div class="client-name">${escapeHtml(c.hostname || 'Thiết bị không rõ tên')}</div>
              <div class="client-meta">${escapeHtml(c.ip)} • ${escapeHtml(c.mac)}</div>
            </div>
            ${badge}
          </div>

          <!-- Thanh trượt điều chỉnh tốc độ trực tiếp cho máy này -->
          <div class="client-sliders ${sliderDisabled ? 'disabled' : ''}">
            <div class="mini-speed-row">
              <div class="mini-speed-head">
                <span>↓ Tải xuống riêng</span>
                <span class="mini-speed-val" data-dl-label>${formatSpeed(curDl)}</span>
              </div>
              <input type="range" data-dl-range min="0" max="30000" step="256" value="${Math.min(30000, curDl)}" />
              <div class="mini-chips" data-dl-chips>
                <button class="chip ${curDl === 512 ? 'active' : ''}" data-v="512">512K</button>
                <button class="chip ${curDl === 1024 ? 'active' : ''}" data-v="1024">1M</button>
                <button class="chip ${curDl === 2048 ? 'active' : ''}" data-v="2048">2M</button>
                <button class="chip ${curDl === 5000 ? 'active' : ''}" data-v="5000">5M</button>
                <button class="chip ${curDl === 10240 ? 'active' : ''}" data-v="10240">10M</button>
                <button class="chip ${curDl === 0 ? 'active' : ''}" data-v="0">∞</button>
              </div>
            </div>

            <div class="mini-speed-row">
              <div class="mini-speed-head">
                <span>↑ Tải lên riêng</span>
                <span class="mini-speed-val" data-ul-label>${formatSpeed(curUl)}</span>
              </div>
              <input type="range" data-ul-range min="0" max="20000" step="256" value="${Math.min(20000, curUl)}" />
              <div class="mini-chips" data-ul-chips>
                <button class="chip ${curUl === 512 ? 'active' : ''}" data-v="512">512K</button>
                <button class="chip ${curUl === 1024 ? 'active' : ''}" data-v="1024">1M</button>
                <button class="chip ${curUl === 2000 ? 'active' : ''}" data-v="2000">2M</button>
                <button class="chip ${curUl === 5120 ? 'active' : ''}" data-v="5120">5M</button>
                <button class="chip ${curUl === 0 ? 'active' : ''}" data-v="0">∞</button>
              </div>
            </div>
          </div>

          <div class="client-actions">
            <button class="btn btn-sm ${hasPending ? 'btn-primary' : ''}" data-apply-limit ${sliderDisabled ? 'disabled' : ''}>
              ${hasPending ? '✓ Áp dụng tốc độ' : 'Lưu tốc độ riêng'}
            </button>
            ${c.custom_limit ? '<button class="btn btn-sm btn-warn" data-clear-limit>Về mặc định</button>' : ''}
            <button class="btn btn-sm ${c.vip ? 'btn-primary' : ''}" data-cact="${c.vip ? 'unvip' : 'vip'}" data-mac="${escapeHtml(c.mac)}">
              ${c.vip ? '★ Bỏ VIP' : '☆ VIP'}
            </button>
            <button class="btn btn-sm ${c.blocked ? 'btn-warn' : 'btn-danger'}" data-cact="${c.blocked ? 'unblock' : 'block'}" data-mac="${escapeHtml(c.mac)}">
              ${c.blocked ? 'Mở chặn' : 'Chặn'}
            </button>
          </div>
        `;
        wrap.appendChild(div);

        // Bind inline sliders & chips cho đúng thiết bị này
        const dlRange = div.querySelector('[data-dl-range]');
        const ulRange = div.querySelector('[data-ul-range]');
        const dlLbl = div.querySelector('[data-dl-label]');
        const ulLbl = div.querySelector('[data-ul-label]');
        const applyBtn = div.querySelector('[data-apply-limit]');

        function syncCardDraft(newDl, newUl) {
          clientDraftSliders[c.mac] = { dl: newDl, ul: newUl };
          dlRange.value = Math.min(30000, newDl);
          ulRange.value = Math.min(20000, newUl);
          dlLbl.textContent = formatSpeed(newDl);
          ulLbl.textContent = formatSpeed(newUl);
          div.querySelectorAll('[data-dl-chips] .chip').forEach((ch) => {
            ch.classList.toggle('active', Number(ch.getAttribute('data-v')) === newDl);
          });
          div.querySelectorAll('[data-ul-chips] .chip').forEach((ch) => {
            ch.classList.toggle('active', Number(ch.getAttribute('data-v')) === newUl);
          });
          applyBtn.classList.add('btn-primary');
          applyBtn.textContent = '✓ Áp dụng tốc độ';
        }

        dlRange.addEventListener('input', () => {
          const cur = clientDraftSliders[c.mac] || { dl: savedDl, ul: savedUl };
          syncCardDraft(Number(dlRange.value), cur.ul);
        });

        ulRange.addEventListener('input', () => {
          const cur = clientDraftSliders[c.mac] || { dl: savedDl, ul: savedUl };
          syncCardDraft(cur.dl, Number(ulRange.value));
        });

        div.querySelectorAll('[data-dl-chips] .chip').forEach((ch) => {
          ch.addEventListener('click', () => {
            const cur = clientDraftSliders[c.mac] || { dl: savedDl, ul: savedUl };
            syncCardDraft(Number(ch.getAttribute('data-v')), cur.ul);
          });
        });

        div.querySelectorAll('[data-ul-chips] .chip').forEach((ch) => {
          ch.addEventListener('click', () => {
            const cur = clientDraftSliders[c.mac] || { dl: savedDl, ul: savedUl };
            syncCardDraft(cur.dl, Number(ch.getAttribute('data-v')));
          });
        });

        applyBtn.addEventListener('click', async () => {
          const cur = clientDraftSliders[c.mac] || { dl: savedDl, ul: savedUl };
          applyBtn.disabled = true;
          const res = await window.KsuBridge.exec(`${CLI} client-limit set ${c.mac} ${cur.dl} ${cur.ul}`);
          applyBtn.disabled = false;
          if (res.errno === 0) {
            delete clientDraftSliders[c.mac];
            window.KsuBridge.toast(`Đã đặt tốc độ ${c.hostname || c.mac}: ↓${formatSpeedShort(cur.dl)} / ↑${formatSpeedShort(cur.ul)}`);
            await fetchStatus(true);
            await fetchLogs();
          } else {
            showToast('Lỗi áp dụng tốc độ riêng');
          }
        });

        const clearBtn = div.querySelector('[data-clear-limit]');
        if (clearBtn) {
          clearBtn.addEventListener('click', async () => {
            clearBtn.disabled = true;
            const res = await window.KsuBridge.exec(`${CLI} client-limit clear ${c.mac}`);
            if (res.errno === 0) {
              delete clientDraftSliders[c.mac];
              window.KsuBridge.toast('Đã đưa thiết bị về tốc độ mặc định');
              await fetchStatus(true);
              await fetchLogs();
            } else {
              clearBtn.disabled = false;
              showToast('Lỗi gỡ tốc độ riêng');
            }
          });
        }
      });

      wrap.querySelectorAll('[data-cact]').forEach((btn) => {
        btn.addEventListener('click', async () => {
          const act = btn.getAttribute('data-cact');
          const mac = btn.getAttribute('data-mac');
          btn.disabled = true;
          const res = await window.KsuBridge.exec(`${CLI} client ${act} ${mac}`);
          if (res.errno === 0) {
            delete clientDraftSliders[mac];
            window.KsuBridge.toast('Đã cập nhật trạng thái thiết bị');
            await fetchStatus(true);
          } else {
            btn.disabled = false;
            showToast('Lỗi cập nhật thiết bị');
          }
        });
      });
    }

    // Managed MAC tags (Custom limits + VIP + Blocked)
    const blocked = (draftConfig && draftConfig.BLOCKED_MACS ? draftConfig.BLOCKED_MACS.split(',').filter(Boolean) : []);
    const vip = (draftConfig && draftConfig.WHITELIST_MACS ? draftConfig.WHITELIST_MACS.split(',').filter(Boolean) : []);
    const customLimits = parseClientLimitsList(draftConfig && draftConfig.CLIENT_LIMITS);
    const card = $('cardManagedMacs');
    const tags = $('managedMacTags');
    if (blocked.length === 0 && vip.length === 0 && customLimits.length === 0) {
      card.style.display = 'none';
    } else {
      card.style.display = 'block';
      tags.innerHTML = '';
      customLimits.forEach((item) => {
        const span = document.createElement('span');
        span.className = 'tag';
        const text = document.createElement('span');
        text.textContent = `[↓${formatSpeedShort(item.dl)}/↑${formatSpeedShort(item.ul)}] ${item.mac}`;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.textContent = '×';
        btn.title = 'Gỡ tốc độ riêng';
        btn.addEventListener('click', async () => {
          await window.KsuBridge.exec(`${CLI} client-limit clear ${item.mac}`);
          delete clientDraftSliders[item.mac];
          window.KsuBridge.toast(`Đã gỡ tốc độ riêng cho ${item.mac}`);
          await fetchStatus(true);
        });
        span.appendChild(text);
        span.appendChild(btn);
        tags.appendChild(span);
      });
      vip.forEach((m) => tags.appendChild(makeMacTag(m, 'VIP', 'unvip')));
      blocked.forEach((m) => tags.appendChild(makeMacTag(m, 'CHẶN', 'unblock')));
    }
  }

  function makeMacTag(mac, label, removeAction) {
    const span = document.createElement('span');
    span.className = 'tag';
    const text = document.createElement('span');
    text.textContent = `[${label}] ${mac}`;
    const btn = document.createElement('button');
    btn.type = 'button';
    btn.textContent = '×';
    btn.addEventListener('click', async () => {
      await window.KsuBridge.exec(`${CLI} client ${removeAction} ${mac}`);
      window.KsuBridge.toast(`Đã gỡ ${mac}`);
      await fetchStatus(true);
    });
    span.appendChild(text);
    span.appendChild(btn);
    return span;
  }

  function escapeHtml(s) {
    return String(s).replace(/[&<>"']/g, (ch) => ({
      '&': '&amp;', '<': '&lt;', '>': '&gt;', '"': '&quot;', "'": '&#39;',
    }[ch]));
  }

  async function fetchStatus(forceResetDraft) {
    const res = await window.KsuBridge.exec(`${CLI} status`);
    if (res.errno !== 0 || !res.stdout) {
      showToast('Không đọc được trạng thái module');
      return;
    }
    try {
      serverData = JSON.parse(res.stdout.trim());
      if (!draftConfig || forceResetDraft || !dirty) {
        draftConfig = { ...serverData.config };
        if (forceResetDraft) setDirty(false);
      }
      renderDashboardAndSettings();
    } catch (e) {
      showToast('Lỗi phân tích dữ liệu trạng thái');
    }
  }

  async function saveConfigNow() {
    if (!draftConfig) return;
    const lines = Object.entries(draftConfig).map(([k, v]) => `${k}=${v}`).join('\n') + '\n';
    const b64 = utf8ToBase64(lines);
    $('btnSave').disabled = true;
    $('btnSave').textContent = 'Đang áp dụng...';
    const res = await window.KsuBridge.exec(`${CLI} save-config ${b64}`);
    $('btnSave').disabled = false;
    $('btnSave').textContent = 'Lưu & Áp dụng';
    if (res.errno === 0) {
      setDirty(false);
      window.KsuBridge.toast('Đã lưu và áp dụng cấu hình!');
      await fetchStatus(true);
    } else {
      showToast(`Lỗi lưu cấu hình: ${res.stderr || 'Unknown'}`);
    }
  }

  async function fetchLogs() {
    const res = await window.KsuBridge.exec(`${CLI} logs`);
    $('logBox').textContent = (res.stdout || 'Chưa có nhật ký.').trim();
    $('logBox').scrollTop = $('logBox').scrollHeight;
  }

  function bindEvents() {
    $('cfgEnabled').addEventListener('change', async (e) => {
      if (!draftConfig) return;
      draftConfig.ENABLED = e.target.checked ? 1 : 0;
      await saveConfigNow();
    });

    $('btnRefresh').addEventListener('click', () => {
      fetchStatus(false);
      showToast('Đã làm mới trạng thái');
    });

    $('cfgIface').addEventListener('change', (e) => {
      if (!draftConfig) return;
      draftConfig.HOTSPOT_IFACE = e.target.value;
      setDirty(true);
    });

    // Quick Profiles (Tổng quan)
    document.querySelectorAll('.profile-btn[data-profile]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        if (!draftConfig) return;
        const p = PROFILES[btn.getAttribute('data-profile')];
        if (!p) return;
        Object.assign(draftConfig, p);
        renderDashboardAndSettings();
        await saveConfigNow();
      });
    });

    // Battery Quick Presets (Pin cực hạn)
    document.querySelectorAll('.profile-btn[data-bat-preset]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        if (!draftConfig) return;
        const p = BAT_PRESETS[btn.getAttribute('data-bat-preset')];
        if (!p) return;
        Object.assign(draftConfig, p);
        renderDashboardAndSettings();
        await saveConfigNow();
      });
    });

    $('btnRestoreBattery').addEventListener('click', async () => {
      if (!draftConfig) return;
      draftConfig.BAT_OPT_ENABLED = 0;
      draftConfig.BAT_REFRESH_60HZ = 0;
      draftConfig.BAT_CHARGE_LIMIT_ENABLED = 0;
      draftConfig.BAT_THERMAL_GUARD = 0;
      draftConfig.BAT_ALWAYS_BATTERY_SAVER = 0;
      draftConfig.BAT_SCREEN_OFF_SLEEP = 0;
      renderDashboardAndSettings();
      await saveConfigNow();
      await window.KsuBridge.exec(`${CLI} battery-restore`);
      window.KsuBridge.toast('Đã khôi phục toàn bộ thiết lập pin về gốc!');
    });

    // Speed controls
    $('cfgSpeedEnabled').addEventListener('change', (e) => {
      if (!draftConfig) return;
      draftConfig.SPEED_LIMIT_ENABLED = e.target.checked ? 1 : 0;
      setDirty(true);
      updateSpeedUI();
    });

    ['btnScopePerDevice', 'btnScopeShared'].forEach((id) => {
      $(id).addEventListener('click', () => {
        if (!draftConfig) return;
        draftConfig.SPEED_LIMIT_SCOPE = $(id).getAttribute('data-scope');
        setDirty(true);
        updateSpeedUI();
      });
    });

    $('rangeDl').addEventListener('input', (e) => {
      if (!draftConfig) return;
      draftConfig.DOWNLOAD_KBPS = Number(e.target.value);
      setDirty(true);
      updateSpeedUI();
    });

    $('rangeUl').addEventListener('input', (e) => {
      if (!draftConfig) return;
      draftConfig.UPLOAD_KBPS = Number(e.target.value);
      setDirty(true);
      updateSpeedUI();
    });

    $('rangeThr').addEventListener('input', (e) => {
      if (!draftConfig) return;
      draftConfig.THROTTLE_KBPS = Number(e.target.value);
      setDirty(true);
      updateSpeedUI();
    });

    $('rangeChargePct').addEventListener('input', (e) => {
      if (!draftConfig) return;
      draftConfig.BAT_CHARGE_LIMIT_PCT = Number(e.target.value);
      setDirty(true);
      updateBatteryUI();
    });

    $('rangeMaxTemp').addEventListener('input', (e) => {
      if (!draftConfig) return;
      draftConfig.BAT_MAX_TEMP_C = Number(e.target.value);
      setDirty(true);
      updateBatteryUI();
    });

    document.querySelectorAll('.chip-row[data-target] .chip').forEach((chip) => {
      chip.addEventListener('click', () => {
        if (!draftConfig) return;
        const target = chip.parentElement.getAttribute('data-target');
        const val = Number(chip.getAttribute('data-val'));
        if (target === 'dl') draftConfig.DOWNLOAD_KBPS = val;
        else if (target === 'ul') draftConfig.UPLOAD_KBPS = val;
        else if (target === 'thr') draftConfig.THROTTLE_KBPS = val;
        else if (target === 'charge') draftConfig.BAT_CHARGE_LIMIT_PCT = val;
        else if (target === 'maxtemp') draftConfig.BAT_MAX_TEMP_C = val;
        setDirty(true);
        updateSpeedUI();
        updateBatteryUI();
      });
    });

    // Battery switches & profile
    $('cfgBatEnabled').addEventListener('change', (e) => {
      if (!draftConfig) return;
      draftConfig.BAT_OPT_ENABLED = e.target.checked ? 1 : 0;
      setDirty(true);
      updateBatteryUI();
    });

    ['btnBatBalanced', 'btnBatExtreme'].forEach((id) => {
      $(id).addEventListener('click', () => {
        if (!draftConfig) return;
        draftConfig.BAT_PROFILE = $(id).getAttribute('data-bprof');
        setDirty(true);
        updateBatteryUI();
      });
    });

    const batToggleMap = [
      ['cfgBatDoze', 'BAT_AGGRESSIVE_DOZE'],
      ['cfgBatScreenSleep', 'BAT_SCREEN_OFF_SLEEP'],
      ['cfgBatCpuCap', 'BAT_CPU_POWER_CAP'],
      ['cfgBatBgScan', 'BAT_DISABLE_BG_SCAN'],
      ['cfgBat60Hz', 'BAT_REFRESH_60HZ'],
      ['cfgBatAlwaysSaver', 'BAT_ALWAYS_BATTERY_SAVER'],
      ['cfgBatStandby', 'BAT_APP_STANDBY_RESTRICT'],
      ['cfgBatGmsDoze', 'BAT_GMS_DOZE'],
      ['cfgBatHotspotSaver', 'BAT_HOTSPOT_SAVER'],
      ['cfgBatChargeLimit', 'BAT_CHARGE_LIMIT_ENABLED'],
      ['cfgThermalGuard', 'BAT_THERMAL_GUARD'],
      ['cfgThermalPauseCharge', 'BAT_THERMAL_PAUSE_CHARGE'],
      ['cfgThermalKeepCharging', 'BAT_THERMAL_KEEP_CHARGING'],
      ['cfgThermal60Hz', 'BAT_THERMAL_60HZ'],
    ];
    batToggleMap.forEach(([elId, key]) => {
      $(elId).addEventListener('change', (e) => {
        if (!draftConfig) return;
        draftConfig[key] = e.target.checked ? 1 : 0;
        setDirty(true);
        updateBatteryUI();
      });
    });

    // Custom domains
    ['btnCustomBlock', 'btnCustomThrottle'].forEach((id) => {
      $(id).addEventListener('click', () => {
        if (!draftConfig) return;
        draftConfig.CUSTOM_DOMAINS_MODE = $(id).getAttribute('data-cmode');
        setDirty(true);
        renderCustomDomains();
      });
    });

    function addCustomDomain() {
      if (!draftConfig) return;
      const raw = $('inputDomain').value.trim().toLowerCase();
      if (!raw) return;
      const cleaned = raw.replace(/^https?:\/\//, '').replace(/\/.*$/, '').replace(/[^a-z0-9.,_-]/g, '');
      const parts = cleaned.split(',').filter((x) => x.includes('.'));
      if (parts.length === 0) {
        showToast('Tên miền không hợp lệ (VD: vimeo.com)');
        return;
      }
      const existing = (draftConfig.CUSTOM_DOMAINS || '').split(',').filter(Boolean);
      const merged = Array.from(new Set([...existing, ...parts]));
      draftConfig.CUSTOM_DOMAINS = merged.join(',');
      $('inputDomain').value = '';
      setDirty(true);
      renderCustomDomains();
    }

    $('btnAddDomain').addEventListener('click', addCustomDomain);
    $('inputDomain').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        addCustomDomain();
      }
    });

    const advMap = [
      ['cfgAdblockHosts', 'ADBLOCK_HOSTS_ENABLED'],
      ['cfgBlockIpv6Dns', 'BLOCK_IPV6_DNS'],
      ['cfgBlockQuic', 'BLOCK_QUIC'],
      ['cfgBlockDot', 'BLOCK_DOT'],
      ['cfgFilterIpv6', 'FILTER_IPV6'],
      ['cfgDisableOffload', 'DISABLE_TETHER_OFFLOAD'],
      ['cfgBlockLocal', 'BLOCK_LOCAL_APPS'],
    ];
    advMap.forEach(([elId, key]) => {
      $(elId).addEventListener('change', (e) => {
        if (!draftConfig) return;
        draftConfig[key] = e.target.checked ? 1 : 0;
        setDirty(true);
      });
    });

    $('cfgUpstreamDns').addEventListener('change', (e) => {
      if (!draftConfig) return;
      draftConfig.UPSTREAM_DNS = e.target.value;
      setDirty(true);
    });

    $('btnSave').addEventListener('click', saveConfigNow);
    $('btnDiscard').addEventListener('click', () => {
      if (serverData) {
        draftConfig = { ...serverData.config };
        setDirty(false);
        renderDashboardAndSettings();
        showToast('Đã hủy các thay đổi');
      }
    });

    $('btnRefreshClients').addEventListener('click', () => {
      fetchStatus(false);
      showToast('Đã quét lại danh sách thiết bị');
    });

    $('btnReloadRules').addEventListener('click', async () => {
      await window.KsuBridge.exec(`${CLI} apply`);
      window.KsuBridge.toast('Đã nạp lại quy tắc');
      await fetchStatus(false);
      await fetchLogs();
    });

    $('btnRestartDaemon').addEventListener('click', async () => {
      await window.KsuBridge.exec(`${CLI} restart-daemon`);
      window.KsuBridge.toast('Đã khởi động lại Daemon');
      await fetchStatus(false);
      await fetchLogs();
    });

    $('btnRefreshLogs').addEventListener('click', fetchLogs);

    $('btnClearLogs').addEventListener('click', async () => {
      await window.KsuBridge.exec(`${CLI} clear-logs`);
      await fetchLogs();
      showToast('Đã xóa nhật ký');
    });
  }

  async function bootstrap() {
    window.KsuBridge.enableEdgeToEdge();
    if (!window.KsuBridge.isNative()) {
      $('demoBanner').classList.add('show');
    }
    initTheme();
    initTabs();
    bindEvents();
    await fetchStatus(true);
    await fetchLogs();

    setInterval(() => {
      if (!document.hidden) fetchStatus(false);
    }, 4000);
  }

  document.addEventListener('DOMContentLoaded', bootstrap);
})();
