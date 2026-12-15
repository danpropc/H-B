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

  // Các chế độ cấu hình nhanh (Trang Tổng quan)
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

  // Cấu hình nhanh Tối ưu Pin 24/7 & Thermal Guard 4 cấp (KHÔNG khóa 60Hz, giữ 120Hz/LTPO ColorOS 15)
  const BAT_PRESETS = {
    balanced: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'balanced',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 0,
      HOTSPOT_COOL_MODE: 1,
      BAT_HOTSPOT_SAVER: 0,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 0,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
    },
    extreme78: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'extreme',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 1,
      HOTSPOT_COOL_MODE: 1,
      BAT_HOTSPOT_SAVER: 0,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 0,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
    },
    survival: {
      BAT_OPT_ENABLED: 1,
      BAT_PROFILE: 'extreme',
      BAT_AGGRESSIVE_DOZE: 1,
      BAT_CPU_POWER_CAP: 1,
      BAT_DISABLE_BG_SCAN: 1,
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 1,
      HOTSPOT_COOL_MODE: 1,
      BAT_HOTSPOT_SAVER: 0,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 1,
      BAT_CHARGE_LIMIT_PCT: 80,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 37,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
    },
  };

  let serverData = null;
  let draftConfig = null;
  let dirty = false;
  let prevStats = null;
  let toastTimer = null;
  let editingAliasMac = null;
  let activeTab = 'dashboard';
  let isFetchingStatus = false;
  let isMutating = false;
  let pollTimer = null;
  const clientDraftSliders = {};
  const renderCache = {
    apps: '',
    adblock: '',
    custom: '',
    clients: '',
    ifaces: '',
    caps: '',
  };

  const $ = (id) => document.getElementById(id);

  function setApplyingUI(flag) {
    const el = $('applyingBadge');
    if (el) el.classList.toggle('show', Boolean(flag));
  }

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

  function formatTempC(val) {
    const n = Number(val);
    if (!Number.isFinite(n)) return '38';
    return Number.isInteger(n) ? String(n) : n.toFixed(1);
  }

  function clampSnapTemp(val) {
    const n = Number(val);
    if (!Number.isFinite(n)) return 38;
    const clamped = Math.min(45, Math.max(35, n));
    return Math.round(clamped * 2) / 2;
  }

  // Công thức nội suy tỷ lệ thuận giống hệt compute_thermal_thresholds() trong common.sh
  function computeScaledThresholds(targetC, hotspotChargingShift) {
    const effT = Math.max(330, Math.round(targetC * 10) - (hotspotChargingShift ? 10 : 0));
    const d1 = Math.floor((25 * effT + 190) / 380);
    const d2 = Math.floor((15 * effT + 190) / 380);
    const d3 = Math.floor((5 * effT + 190) / 380);
    const d4 = Math.floor((12 * effT + 190) / 380);
    return {
      eff: (effT / 10).toFixed(1),
      l1: ((effT - d1) / 10).toFixed(1),
      l2: ((effT - d2) / 10).toFixed(1),
      l3: ((effT - d3) / 10).toFixed(1),
      l4: ((effT + d4) / 10).toFixed(1),
    };
  }

  function utf8ToBase64(str) {
    const bytes = new TextEncoder().encode(str);
    let bin = '';
    for (let i = 0; i < bytes.length; i++) {
      bin += String.fromCharCode(bytes[i]);
    }
    return btoa(bin);
  }

  let currentInspectSection = 'summary';

  function setDirty(flag) {
    dirty = flag;
    $('saveBar').classList.toggle('show', dirty);
    document.body.classList.toggle('has-dirty', dirty);
  }

  async function copyTextToClipboard(text, okMsg) {
    const val = String(text || '').trim();
    if (!val) {
      showToast('Không có nội dung để sao chép');
      return;
    }
    try {
      if (navigator.clipboard && navigator.clipboard.writeText) {
        await navigator.clipboard.writeText(val);
        showToast(okMsg || 'Đã sao chép vào bộ nhớ tạm');
        return;
      }
    } catch (_) {}
    try {
      const ta = document.createElement('textarea');
      ta.value = val;
      ta.style.position = 'fixed';
      ta.style.opacity = '0';
      document.body.appendChild(ta);
      ta.select();
      document.execCommand('copy');
      document.body.removeChild(ta);
      showToast(okMsg || 'Đã sao chép vào bộ nhớ tạm');
    } catch (_) {
      showToast('Không thể sao chép trên WebView này');
    }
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

  function switchTab(target) {
    activeTab = target || 'dashboard';
    const btns = document.querySelectorAll('.nav-btn');
    btns.forEach((b) => b.classList.toggle('active', b.getAttribute('data-tab') === activeTab));
    document.querySelectorAll('.tab-panel').forEach((p) => {
      p.classList.toggle('active', p.id === `tab-${activeTab}`);
    });
    window.scrollTo({ top: 0, behavior: 'auto' });
    if (activeTab === 'devices') {
      fetchLogs();
    }
    schedulePoll();
  }

  function initTabs() {
    document.querySelectorAll('.nav-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        switchTab(btn.getAttribute('data-tab'));
      });
    });

    document.querySelectorAll('[data-jump-tab]').forEach((el) => {
      el.addEventListener('click', () => {
        switchTab(el.getAttribute('data-jump-tab'));
      });
      el.addEventListener('keydown', (e) => {
        if (e.key === 'Enter' || e.key === ' ') {
          e.preventDefault();
          switchTab(el.getAttribute('data-jump-tab'));
        }
      });
    });
  }

  function renderAppCards() {
    const list = $('appList');
    const sig = APPS.map((a) => `${a.key}:${(draftConfig && draftConfig[a.key]) || 'allow'}`).join('|');
    if (sig === renderCache.apps) return;
    renderCache.apps = sig;

    const frag = document.createDocumentFragment();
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
      frag.appendChild(item);
    });
    list.innerHTML = '';
    list.appendChild(frag);

    list.querySelectorAll('.seg-btn').forEach((btn) => {
      btn.addEventListener('click', () => {
        if (!draftConfig) return;
        const key = btn.getAttribute('data-app');
        const mode = btn.getAttribute('data-mode');
        if (draftConfig[key] === mode) return;
        draftConfig[key] = mode;
        setDirty(true);
        renderAppCards();
      });
    });
  }

  function renderAdblockCustomDomains() {
    const container = $('adblockDomainList');
    if (!container || !serverData || !serverData.config) return;
    const enRaw = serverData.config.ADBLOCK_CUSTOM_DOMAINS || '';
    const disRaw = serverData.config.ADBLOCK_CUSTOM_DISABLED || '';
    const sig = `${enRaw}||${disRaw}`;
    if (sig === renderCache.adblock) return;
    renderCache.adblock = sig;

    const enabledList = enRaw.split(',').filter(Boolean);
    const disabledList = disRaw.split(',').filter(Boolean);

    const items = [
      ...enabledList.map((d) => ({ domain: d, enabled: true })),
      ...disabledList.filter((d) => !enabledList.includes(d)).map((d) => ({ domain: d, enabled: false })),
    ];

    container.innerHTML = '';
    if (items.length === 0) {
      container.innerHTML = '<span style="font-size:12px;color:var(--text-muted);">Chưa có trang web chặn tùy biến nào. Nhập tên miền phía trên để chặn tức thì trên cả máy chính &amp; Hotspot.</span>';
      return;
    }

    const frag = document.createDocumentFragment();
    items.forEach(({ domain, enabled }) => {
      const row = document.createElement('div');
      row.className = `domain-row ${enabled ? '' : 'paused'}`;
      row.innerHTML = `
        <span class="domain-name">${escapeHtml(domain)}</span>
        <div class="domain-row-actions">
          <label class="switch switch-sm" title="${enabled ? 'Đang chặn — chạm để tạm tắt' : 'Đang tạm tắt — chạm để bật chặn'}">
            <input type="checkbox" ${enabled ? 'checked' : ''} data-toggle-dom="${escapeHtml(domain)}" />
            <span class="switch-slider"></span>
          </label>
          <button type="button" class="btn btn-sm btn-danger" style="padding:3px 8px;" data-rm-dom="${escapeHtml(domain)}" title="Xóa tên miền">×</button>
        </div>
      `;
      frag.appendChild(row);
    });
    container.appendChild(frag);

    container.querySelectorAll('[data-toggle-dom]').forEach((inp) => {
      inp.addEventListener('change', async () => {
        const dom = inp.getAttribute('data-toggle-dom');
        inp.disabled = true;
        setApplyingUI(true);
        const res = await window.KsuBridge.exec(`${CLI} adblock-domain toggle ${dom}`);
        if (res.errno === 0) {
          renderCache.adblock = '';
          window.KsuBridge.toast(`Đã ${inp.checked ? 'bật chặn' : 'tạm tắt'}: ${dom}`);
          await fetchStatus(false);
        } else {
          inp.disabled = false;
          setApplyingUI(false);
          showToast('Lỗi cập nhật tên miền chặn');
        }
      });
    });

    container.querySelectorAll('[data-rm-dom]').forEach((btn) => {
      btn.addEventListener('click', async () => {
        const dom = btn.getAttribute('data-rm-dom');
        btn.disabled = true;
        setApplyingUI(true);
        const res = await window.KsuBridge.exec(`${CLI} adblock-domain remove ${dom}`);
        if (res.errno === 0) {
          renderCache.adblock = '';
          window.KsuBridge.toast(`Đã xóa khỏi danh sách chặn: ${dom}`);
          await fetchStatus(false);
        } else {
          btn.disabled = false;
          setApplyingUI(false);
          showToast('Lỗi xóa tên miền chặn');
        }
      });
    });
  }

  function renderCustomDomains() {
    if (!draftConfig) return;
    const cmode = draftConfig.CUSTOM_DOMAINS_MODE || 'block';
    const raw = draftConfig.CUSTOM_DOMAINS || '';
    const sig = `${cmode}||${raw}`;
    if (sig === renderCache.custom) return;
    renderCache.custom = sig;

    $('btnCustomBlock').className = `seg-btn ${cmode === 'block' ? 'active-block' : ''}`;
    $('btnCustomThrottle').className = `seg-btn ${cmode === 'throttle' ? 'active-throttle' : ''}`;

    const container = $('customDomainTags');
    const domains = raw.split(',').filter(Boolean);
    container.innerHTML = '';
    if (domains.length === 0) {
      container.innerHTML = '<span style="font-size:12px;color:var(--text-muted);">Chưa có tên miền Hotspot tùy chỉnh nào.</span>';
      return;
    }
    const frag = document.createDocumentFragment();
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
      frag.appendChild(tag);
    });
    container.appendChild(frag);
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
      ? 'Mỗi thiết bị kết nối nhận riêng tối đa mức tốc độ bên dưới (có thể đặt tên & chỉnh tốc độ riêng trong tab Thiết bị).'
      : 'Toàn bộ thiết bị kết nối chia chung tổng băng thông bên dưới (vẫn có thể chỉnh tốc độ riêng cho từng máy trong tab Thiết bị).';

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
    const maxTemp = clampSnapTemp(draftConfig.BAT_MAX_TEMP_C || 38);
    const thPause = Number(draftConfig.BAT_THERMAL_PAUSE_CHARGE) === 1;
    const thKeep = Number(draftConfig.BAT_THERMAL_KEEP_CHARGING) !== 0;
    const hsCool = Number(draftConfig.HOTSPOT_COOL_MODE) !== 0;

    $('cfgBatEnabled').checked = batOn;
    $('batControlsCard').style.opacity = batOn ? '1' : '0.45';
    $('batControlsCard').style.pointerEvents = batOn ? 'auto' : 'none';
    $('thermalGuardCard').style.opacity = batOn ? '1' : '0.45';
    $('thermalGuardCard').style.pointerEvents = batOn ? 'auto' : 'none';

    $('cfgThermalGuard').checked = thOn;
    $('cfgThermalPauseCharge').checked = thPause;
    $('cfgThermalKeepCharging').checked = thKeep;
    $('cfgHotspotCoolMode').checked = hsCool;
    $('thermalControlsWrap').style.opacity = thOn ? '1' : '0.45';
    $('thermalControlsWrap').style.pointerEvents = thOn ? 'auto' : 'none';

    const numInp = $('inputMaxTemp');
    if (document.activeElement !== numInp) {
      numInp.value = formatTempC(maxTemp);
      numInp.classList.remove('invalid');
      $('tempValidationMsg').classList.remove('show');
    }
    $('rangeMaxTemp').value = maxTemp;

    const b = (serverData && serverData.battery) || {};
    const hsChgShift = Boolean(b.hotspot_charging_shift);
    const th = computeScaledThresholds(maxTemp, hsChgShift);
    const shiftNote = hsChgShift ? ' (Đang giảm sớm -1.0°C do vừa phát Wi-Fi vừa sạc)' : '';
    $('thermalThresholdHint').textContent = thKeep
      ? `Cấp 1 (${th.l1}°C): ~2A • Cấp 2 (${th.l2}°C): ~1.2A • Cấp 3 (${th.l3}°C): sạc duy trì ~0.5–0.6A • Khẩn cấp: ${th.l4}°C${shiftNote}.`
      : `Cấp 1 (${th.l1}°C): ~2A • Cấp 2 (${th.l2}°C): ~1.2A • Cấp 3 (${th.l3}°C): ngắt sạc cứng để hạ nhiệt nhanh${shiftNote}.`;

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

    // Live battery & Thermal Guard telemetry
    const cap = Number(b.capacity) || 0;
    const temp = Number(b.temp_c) || 0;
    const curr = Number(b.current_ma) || 0;
    const volt = Number(b.voltage_mv) || 0;
    const thLvl = Number(b.thermal_level) || 0;
    const effMax = Number(b.effective_max_temp_c) || maxTemp;

    $('batCapVal').textContent = `${cap}%`;
    $('batStatusVal').textContent = `Trạng thái: ${b.status || '--'}`;
    $('batTempVal').textContent = `${temp.toFixed(1)}°C`;
    $('batTempVal').style.color = (thLvl >= 4 || temp >= effMax + 0.5)
      ? 'var(--danger)'
      : (thLvl >= 1 || temp >= effMax - 2.0)
        ? 'var(--warn)'
        : 'var(--primary)';
    $('batTempHint').textContent = thLvl === 4
      ? 'Khẩn cấp Cấp 4 (Tạm ngắt sạc làm mát)'
      : thLvl === 3
        ? (thKeep ? `Sạc duy trì Cấp 3 (<${formatTempC(effMax)}°C)` : 'Cấp 3 (Đã ngắt sạc + hạ sâu)')
        : thLvl === 2
          ? 'Hạ nhiệt Cấp 2 (Sạc chậm ~1.2A)'
          : thLvl === 1
            ? 'Chặn nóng sớm Cấp 1 (Giảm sạc ~2A)'
            : temp >= effMax
              ? `Vượt ngưỡng ${formatTempC(effMax)}°C!`
              : `Mát mẻ (< ${formatTempC(effMax)}°C • 120Hz)`;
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
      pTh.innerHTML = `<span class="dot"></span> Khẩn cấp • Cấp 4 (Tạm ngắt sạc đến &lt;${formatTempC(effMax)}°C)`;
    } else if (thLvl === 3) {
      pTh.className = thKeep ? 'pill warn' : 'pill danger';
      pTh.innerHTML = thKeep
        ? `<span class="dot"></span> Sạc duy trì • Cấp 3 (~0.5A, giữ &lt;${formatTempC(effMax)}°C)`
        : `<span class="dot"></span> Bảo vệ &lt;${formatTempC(effMax)}°C • Cấp 3 (Ngắt sạc)`;
    } else if (thLvl === 2) {
      pTh.className = 'pill warn';
      pTh.innerHTML = '<span class="dot"></span> Hạ nhiệt mạnh • Cấp 2 (Sạc chậm ~1.2A + CPU/GPU)';
    } else if (thLvl === 1) {
      pTh.className = 'pill info';
      pTh.innerHTML = '<span class="dot"></span> Chặn nóng sớm • Cấp 1 (Giảm sạc ~2A)';
    } else {
      pTh.className = 'pill ok';
      const coolTag = b.hotspot_cool_active ? ' • Hotspot Cool' : '';
      pTh.innerHTML = `<span class="dot"></span> Mát • Cấp 0 (Mục tiêu ${formatTempC(effMax)}°C${coolTag})`;
    }

    $('statDashBat').textContent = `${cap}% • ${temp.toFixed(1)}°C`;
    const pBat = $('pillBattery');
    const batTempClass = (thLvl >= 4 || temp >= effMax + 0.5)
      ? 'danger'
      : (thLvl >= 2 || temp >= effMax - 1.5)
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

    $('versionLabel').textContent = `Hotspot and Battery manager • v${serverData.version || '2.0.2'}`;
    $('cfgEnabled').checked = Number(draftConfig.ENABLED) === 1;

    const pHotspot = $('pillHotspot');
    if (serverData.hotspot_active) {
      pHotspot.className = 'pill ok';
      const coolSuffix = serverData.battery && serverData.battery.hotspot_cool_active ? ' • Cool' : '';
      pHotspot.innerHTML = `<span class="dot"></span> Hotspot: ${escapeHtml(serverData.active_iface)}${coolSuffix}`;
    } else {
      pHotspot.className = 'pill warn';
      pHotspot.innerHTML = '<span class="dot"></span> Hotspot: Chưa bật';
    }

    const pDaemon = $('pillDaemon');
    pDaemon.className = serverData.daemon_running ? 'pill ok' : 'pill danger';
    const dModeLabel = serverData.daemon_mode === 'event_driven'
      ? 'Event-Driven (0% CPU)'
      : serverData.daemon_mode === 'netlink_event'
        ? 'Netlink (0% CPU)'
        : 'Low-Power';
    pDaemon.innerHTML = `<span class="dot"></span> Daemon: ${serverData.daemon_running ? dModeLabel : 'Đã dừng'}`;

    const pRules = $('pillRules');
    if (Number(draftConfig.ENABLED) !== 1) {
      pRules.className = 'pill';
      pRules.innerHTML = '<span class="dot"></span> Quy tắc: Đã tắt';
    } else if (serverData.rules_active) {
      pRules.className = 'pill info';
      const dlMode = (serverData.tc_modes && serverData.tc_modes.dl) || 'auto';
      pRules.innerHTML = `<span class="dot"></span> Fast-Path (${escapeHtml(dlMode)})`;
    } else {
      pRules.className = 'pill ok';
      pRules.innerHTML = '<span class="dot"></span> Sẵn sàng 24/7';
    }

    const pAdblock = $('pillAdblock');
    const hostsCount = Number(serverData.hosts_count) || 0;
    const baseCount = Number(serverData.base_adblock_count) || 0;
    const totalAds = hostsCount + baseCount;
    pAdblock.title = '';
    if (Number(draftConfig.ADBLOCK_LOCAL_ENABLED) !== 1 && Number(draftConfig.ADBLOCK_HOSTS_ENABLED) !== 1) {
      pAdblock.className = 'pill';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock: Tắt';
    } else if (serverData.private_dns_strict && Number(draftConfig.ADBLOCK_LOCAL_ENABLED) === 1 && !serverData.hotspot_active) {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock: Bị Private DNS chặn';
    } else if (serverData.dnsmasq_running) {
      pAdblock.className = 'pill ok';
      const scopeTag = serverData.adblock_local_active ? '24/7' : 'Hotspot';
      pAdblock.innerHTML = `<span class="dot"></span> AdBlock ${scopeTag} (${totalAds.toLocaleString()})`;
    } else if (serverData.capabilities && !serverData.capabilities.dnsmasq) {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> Thiếu dnsmasq';
    } else {
      pAdblock.className = 'pill warn';
      pAdblock.innerHTML = '<span class="dot"></span> AdBlock: Đang chờ';
      if (serverData.dnsmasq_err) pAdblock.title = serverData.dnsmasq_err;
    }

    const errBanner = $('dnsmasqErrBanner');
    if (errBanner) {
      const showDnsErr = !serverData.dnsmasq_running && Boolean(serverData.dnsmasq_err) && (Number(draftConfig.ADBLOCK_LOCAL_ENABLED) === 1 || Number(draftConfig.ADBLOCK_HOSTS_ENABLED) === 1);
      errBanner.classList.toggle('show', showDnsErr);
      if (showDnsErr) {
        errBanner.textContent = `⚠️ Lỗi dnsmasq (:5354): ${serverData.dnsmasq_err} — chạm "Đồng bộ" để thử khởi chạy lại hoặc mở tab Thiết bị → Chẩn đoán.`;
      }
    }

    const pdnsWarn = $('privateDnsWarn');
    if (pdnsWarn) {
      pdnsWarn.classList.toggle('show', Boolean(serverData.private_dns_strict) && Number(draftConfig.ADBLOCK_LOCAL_ENABLED) === 1);
    }

    $('hostsInfoText').textContent = `Tích hợp sẵn ${baseCount.toLocaleString()} tên miền QC + ${hostsCount.toLocaleString()} dòng /system/etc/hosts — chạy 24/7 trên máy chính & dùng chung Hotspot qua dnsmasq :5354.`;

    if (Number(draftConfig.ENABLED) !== 1) {
      $('heroSubtitle').textContent = 'H&B đang tắt. Bật công tắc để kích hoạt AdBlock 24/7 và bảo vệ Hotspot.';
    } else if (serverData.hotspot_active) {
      $('heroSubtitle').textContent = `Đang bảo vệ Wi-Fi Hotspot trên ${serverData.active_iface} (Fast-Path + Hotspot Cool Mode).`;
    } else if (serverData.adblock_local_active) {
      $('heroSubtitle').textContent = 'AdBlock 24/7 & Thermal Guard đang hoạt động nền (0% CPU) — sẵn sàng khi bật Hotspot.';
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
    const clientCnt = (serverData.clients || []).length;
    $('statClientCount').textContent = `Thiết bị kết nối: ${clientCnt}`;
    if ($('dashDeviceCountBadge')) {
      $('dashDeviceCountBadge').textContent = String(clientCnt);
    }
    const navBadge = $('navDevicesBadge');
    if (navBadge) {
      navBadge.textContent = String(clientCnt);
      navBadge.classList.toggle('show', clientCnt > 0);
    }

    // Poll interval slider
    const pollSec = Math.min(60, Math.max(4, Number(draftConfig.POLL_INTERVAL) || 10));
    if ($('rangePollInterval')) {
      $('rangePollInterval').value = pollSec;
      $('labelPollVal').textContent = `${pollSec}s`;
    }

    // Applying background indicator
    setApplyingUI(Boolean(serverData.applying) || isMutating);

    // Interface selector (chỉ dựng lại khi danh sách thay đổi và không đang mở dropdown)
    const sel = $('cfgIface');
    const prevVal = draftConfig.HOTSPOT_IFACE || 'auto';
    const candidates = Array.from(new Set([...(serverData.candidate_ifaces || []), ...(serverData.active_iface ? [serverData.active_iface] : [])]));
    const ifacesSig = `${candidates.join(',')}|${serverData.active_iface || ''}|${prevVal}`;
    if (ifacesSig !== renderCache.ifaces && document.activeElement !== sel) {
      renderCache.ifaces = ifacesSig;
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
    }

    // Capabilities pills (chỉ dựng lại khi thay đổi)
    const caps = serverData.capabilities || {};
    const capItems = [
      ['tc', 'Traffic Control (tc)'],
      ['connbytes', 'Fast-Path + DPI 5 gói'],
      ['dnsmasq', 'AdBlock Proxy (:5354)'],
      ['owner', 'Chống vòng lặp DNS (owner)'],
      ['inotifyd', 'Sự kiện inotifyd'],
      ['device_config', 'Android 15 Doze'],
      ['conntrack', 'Conntrack Flush'],
      ['iptables', 'iptables'],
      ['ip6tables', 'IPv6 (ip6tables)'],
      ['mac', 'Chặn MAC (xt_mac)'],
    ];
    const capsSig = capItems.map(([k]) => (caps[k] ? '1' : '0')).join('');
    if (capsSig !== renderCache.caps) {
      renderCache.caps = capsSig;
      const capWrap = $('capPills');
      const frag = document.createDocumentFragment();
      capItems.forEach(([k, label]) => {
        const span = document.createElement('span');
        span.className = `pill ${caps[k] ? 'ok' : 'warn'}`;
        span.textContent = `${caps[k] ? '✓' : '✕'} ${label}`;
        frag.appendChild(span);
      });
      capWrap.innerHTML = '';
      capWrap.appendChild(frag);
    }

    // AdBlock & Advanced toggles
    $('cfgAdblockLocal').checked = Number(draftConfig.ADBLOCK_LOCAL_ENABLED) === 1;
    $('cfgAdblockHosts').checked = Number(draftConfig.ADBLOCK_HOSTS_ENABLED) === 1;
    $('cfgBlockIpv6Dns').checked = Number(draftConfig.BLOCK_IPV6_DNS) === 1;
    const upSel = $('cfgUpstreamDns');
    const upVal = draftConfig.UPSTREAM_DNS || '1.1.1.1,8.8.8.8';
    const customOpt = upSel.querySelector('option[value="__custom__"]');
    if (!Array.from(upSel.options).some((o) => o.value === upVal)) {
      const opt = document.createElement('option');
      opt.value = upVal;
      opt.textContent = `Tùy chỉnh (${upVal})`;
      if (customOpt) upSel.insertBefore(opt, customOpt);
      else upSel.appendChild(opt);
    }
    if (document.activeElement !== upSel && (upSel.value !== '__custom__' || document.activeElement !== $('inputCustomDns'))) {
      upSel.value = upVal;
    }

    $('cfgBlockQuic').checked = Number(draftConfig.BLOCK_QUIC) === 1;
    $('cfgBlockDot').checked = Number(draftConfig.BLOCK_DOT) === 1;
    $('cfgFilterIpv6').checked = Number(draftConfig.FILTER_IPV6) === 1;
    $('cfgDisableOffload').checked = Number(draftConfig.DISABLE_TETHER_OFFLOAD) === 1;
    $('cfgBlockLocal').checked = Number(draftConfig.BLOCK_LOCAL_APPS) === 1;

    updateSpeedUI();
    updateBatteryUI();
    renderAppCards();
    renderAdblockCustomDomains();
    renderCustomDomains();
    renderClients(false);
  }

  function parseClientLimitsList(str) {
    return (str || '').split(',').filter(Boolean).map((entry) => {
      const [mac, dl, ul] = entry.split('|');
      return { mac, dl: Number(dl) || 0, ul: Number(ul) || 0 };
    }).filter((x) => x.mac);
  }

  function formatConnState(st) {
    if (st === 'REACHABLE') return { text: 'Đang hoạt động', cls: '' };
    if (st === 'DELAY' || st === 'PROBE') return { text: 'Đang kết nối', cls: '' };
    if (st === 'DHCP_LEASE') return { text: 'Cấp DHCP', cls: 'stale' };
    return { text: st || 'Đang chờ', cls: 'stale' };
  }

  function renderClients(forceRedraw) {
    const wrap = $('clientList');
    const clients = (serverData && serverData.clients) || [];
    const aliasesMap = (serverData && serverData.aliases) || {};

    // Tránh vẽ lại DOM khi người dùng đang kéo thanh trượt hoặc đang nhập tên gợi nhớ
    const activeEl = document.activeElement;
    if (!forceRedraw && activeEl && wrap.contains(activeEl) && (activeEl.tagName === 'INPUT')) {
      return;
    }

    const clientsSig = JSON.stringify({
      hs: Boolean(serverData && serverData.hotspot_active),
      edit: editingAliasMac || '',
      spOn: draftConfig ? Number(draftConfig.SPEED_LIMIT_ENABLED) : 0,
      dDl: draftConfig ? Number(draftConfig.DOWNLOAD_KBPS) : 0,
      dUl: draftConfig ? Number(draftConfig.UPLOAD_KBPS) : 0,
      blk: draftConfig ? draftConfig.BLOCKED_MACS || '' : '',
      vip: draftConfig ? draftConfig.WHITELIST_MACS || '' : '',
      lim: draftConfig ? draftConfig.CLIENT_LIMITS || '' : '',
      al: aliasesMap,
      cl: clients,
    });
    if (!forceRedraw && clientsSig === renderCache.clients) {
      return;
    }
    renderCache.clients = clientsSig;

    wrap.innerHTML = '';

    if (clients.length === 0) {
      wrap.innerHTML = `<div class="empty-state">${
        serverData && serverData.hotspot_active
          ? 'Chưa có thiết bị nào kết nối vào Wi-Fi Hotspot.'
          : 'Hãy bật Điểm phát sóng Wi-Fi trên điện thoại để quản lý, đặt tên gợi nhớ &amp; chỉnh tốc độ từng máy.'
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
        const isEditingAlias = editingAliasMac === c.mac;

        const displayTitle = c.alias || c.hostname || 'Thiết bị không rõ tên';
        const dhcpSub = c.alias
          ? `DHCP: ${c.hostname || 'Không rõ'} • `
          : '';
        const stInfo = formatConnState(c.state);

        const div = document.createElement('div');
        div.className = 'client-item';

        let badge = '';
        if (c.blocked) {
          badge = '<span class="pill danger">Đã chặn</span>';
        } else if (c.vip) {
          badge = '<span class="pill ok">VIP (∞)</span>';
        } else if (c.custom_limit) {
          badge = `<span class="pill info">Riêng: ↓${formatSpeedShort(c.limit_dl)} / ↑${formatSpeedShort(c.limit_ul)}</span>`;
        } else if (draftConfig && Number(draftConfig.SPEED_LIMIT_ENABLED) === 1) {
          badge = `<span class="pill">Mặc định: ↓${formatSpeedShort(defDl)} / ↑${formatSpeedShort(defUl)}</span>`;
        } else {
          badge = '<span class="pill">Không giới hạn</span>';
        }

        const sliderDisabled = c.blocked || c.vip;
        const limitEnabled = c.custom_limit || Boolean(draft);

        div.innerHTML = `
          <div class="client-head">
            <div style="min-width:0; flex:1;">
              <div class="client-title-row">
                <span class="client-name">${escapeHtml(displayTitle)}</span>
                ${c.alias ? '<span class="client-alias-badge">Tên gợi nhớ</span>' : ''}
              </div>
              <div class="client-meta">${escapeHtml(dhcpSub)}${escapeHtml(c.ip)} • ${escapeHtml(c.mac)}</div>
              <div class="client-meta"><span class="client-state-dot ${stInfo.cls}"></span>${escapeHtml(stInfo.text)}</div>
            </div>
            ${badge}
          </div>

          ${isEditingAlias ? `
            <div class="alias-editor">
              <input type="text" class="text-input" data-alias-input maxlength="48" placeholder="VD: iPad của tôi, Laptop làm việc..." value="${escapeHtml(c.alias || '')}" />
              <button type="button" class="btn btn-sm btn-primary" data-alias-save>Lưu tên</button>
              ${c.alias ? '<button type="button" class="btn btn-sm btn-danger" data-alias-clear>Xóa tên</button>' : ''}
              <button type="button" class="btn btn-sm" data-alias-cancel>Hủy</button>
            </div>
          ` : ''}

          <!-- Thanh trượt điều chỉnh tốc độ độc lập cho máy này -->
          <div class="client-sliders ${sliderDisabled ? 'disabled' : ''}">
            <div class="client-limit-toggle-row">
              <span style="font-size:12.5px; font-weight:600;">Giới hạn tốc độ riêng (tc HTB)</span>
              <label class="switch switch-sm">
                <input type="checkbox" data-limit-toggle ${limitEnabled ? 'checked' : ''} ${sliderDisabled ? 'disabled' : ''} />
                <span class="switch-slider"></span>
              </label>
            </div>

            <div data-sliders-body style="${limitEnabled ? '' : 'opacity:0.45; pointer-events:none;'} display:flex; flex-direction:column; gap:10px;">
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
          </div>

          <div class="client-actions">
            <button class="btn btn-sm" data-alias-edit>${c.alias ? '✏️ Đổi tên' : '✏️ Đặt tên'}</button>
            <button class="btn btn-sm ${hasPending ? 'btn-primary' : ''}" data-apply-limit ${sliderDisabled ? 'disabled' : ''}>
              ${hasPending ? '✓ Áp dụng tức thì' : 'Lưu tốc độ riêng'}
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

        // Bind Alias editor buttons
        const editBtn = div.querySelector('[data-alias-edit]');
        editBtn.addEventListener('click', () => {
          editingAliasMac = isEditingAlias ? null : c.mac;
          renderClients(true);
          if (editingAliasMac === c.mac) {
            const inp = wrap.querySelector('[data-alias-input]');
            if (inp) inp.focus();
          }
        });

        if (isEditingAlias) {
          const aliasInp = div.querySelector('[data-alias-input]');
          const saveAlias = async () => {
            const name = aliasInp.value.trim();
            if (!name) {
              await window.KsuBridge.exec(`${CLI} alias clear ${c.mac}`);
              window.KsuBridge.toast('Đã xóa tên gợi nhớ');
            } else {
              const b64 = utf8ToBase64(name);
              await window.KsuBridge.exec(`${CLI} alias set ${c.mac} ${b64}`);
              window.KsuBridge.toast(`Đã đặt tên: ${name}`);
            }
            editingAliasMac = null;
            await fetchStatus(false);
          };
          div.querySelector('[data-alias-save]').addEventListener('click', saveAlias);
          aliasInp.addEventListener('keydown', (e) => {
            if (e.key === 'Enter') {
              e.preventDefault();
              saveAlias();
            } else if (e.key === 'Escape') {
              editingAliasMac = null;
              renderClients(true);
            }
          });
          const clearAliasBtn = div.querySelector('[data-alias-clear]');
          if (clearAliasBtn) {
            clearAliasBtn.addEventListener('click', async () => {
              await window.KsuBridge.exec(`${CLI} alias clear ${c.mac}`);
              editingAliasMac = null;
              window.KsuBridge.toast('Đã xóa tên gợi nhớ');
              await fetchStatus(false);
            });
          }
          div.querySelector('[data-alias-cancel]').addEventListener('click', () => {
            editingAliasMac = null;
            renderClients(true);
          });
        }

        // Bind per-device speed limit toggle & sliders
        const limitToggle = div.querySelector('[data-limit-toggle]');
        const slidersBody = div.querySelector('[data-sliders-body]');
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
          applyBtn.textContent = '✓ Áp dụng tức thì';
        }

        limitToggle.addEventListener('change', async () => {
          if (limitToggle.checked) {
            slidersBody.style.opacity = '1';
            slidersBody.style.pointerEvents = 'auto';
            syncCardDraft(curDl, curUl);
          } else {
            delete clientDraftSliders[c.mac];
            if (c.custom_limit) {
              const res = await window.KsuBridge.exec(`${CLI} client-limit clear ${c.mac}`);
              if (res.errno === 0) {
                window.KsuBridge.toast('Đã tắt giới hạn riêng (về mặc định)');
                await fetchStatus(true);
              }
            } else {
              renderClients(true);
            }
          }
        });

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
            window.KsuBridge.toast(`Đã áp dụng tốc độ ${displayTitle}: ↓${formatSpeedShort(cur.dl)} / ↑${formatSpeedShort(cur.ul)}`);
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

    // Managed MAC tags (Saved Aliases + Custom limits + VIP + Blocked)
    const blocked = (draftConfig && draftConfig.BLOCKED_MACS ? draftConfig.BLOCKED_MACS.split(',').filter(Boolean) : []);
    const vip = (draftConfig && draftConfig.WHITELIST_MACS ? draftConfig.WHITELIST_MACS.split(',').filter(Boolean) : []);
    const customLimits = parseClientLimitsList(draftConfig && draftConfig.CLIENT_LIMITS);
    const aliasEntries = Object.entries(aliasesMap);
    const card = $('cardManagedMacs');
    const tags = $('managedMacTags');
    if (blocked.length === 0 && vip.length === 0 && customLimits.length === 0 && aliasEntries.length === 0) {
      card.style.display = 'none';
    } else {
      card.style.display = 'block';
      tags.innerHTML = '';
      aliasEntries.forEach(([mac, name]) => {
        const span = document.createElement('span');
        span.className = 'tag';
        const text = document.createElement('span');
        text.textContent = `[Tên: ${name}] ${mac}`;
        const btn = document.createElement('button');
        btn.type = 'button';
        btn.textContent = '×';
        btn.title = 'Xóa tên gợi nhớ';
        btn.addEventListener('click', async () => {
          await window.KsuBridge.exec(`${CLI} alias clear ${mac}`);
          window.KsuBridge.toast(`Đã xóa tên gợi nhớ ${name}`);
          await fetchStatus(false);
        });
        span.appendChild(text);
        span.appendChild(btn);
        tags.appendChild(span);
      });
      customLimits.forEach((item) => {
        const span = document.createElement('span');
        span.className = 'tag';
        const labelName = aliasesMap[item.mac] ? `${aliasesMap[item.mac]} (${item.mac})` : item.mac;
        const text = document.createElement('span');
        text.textContent = `[↓${formatSpeedShort(item.dl)}/↑${formatSpeedShort(item.ul)}] ${labelName}`;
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
      vip.forEach((m) => tags.appendChild(makeMacTag(m, 'VIP', 'unvip', aliasesMap[m])));
      blocked.forEach((m) => tags.appendChild(makeMacTag(m, 'CHẶN', 'unblock', aliasesMap[m])));
    }
  }

  function makeMacTag(mac, label, removeAction, aliasName) {
    const span = document.createElement('span');
    span.className = 'tag';
    const text = document.createElement('span');
    text.textContent = aliasName ? `[${label}] ${aliasName} (${mac})` : `[${label}] ${mac}`;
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

  function isUserInteracting() {
    const el = document.activeElement;
    if (!el) return false;
    const tag = el.tagName;
    return tag === 'INPUT' || tag === 'SELECT' || tag === 'TEXTAREA';
  }

  function schedulePoll(overrideMs) {
    if (pollTimer) {
      clearTimeout(pollTimer);
      pollTimer = null;
    }
    if (document.hidden) return;
    let delay = overrideMs;
    if (typeof delay !== 'number') {
      if (serverData && serverData.applying) {
        delay = 1200;
      } else if (activeTab === 'dashboard' || activeTab === 'devices' || activeTab === 'battery') {
        delay = 5000;
      } else {
        delay = 12000;
      }
    }
    pollTimer = setTimeout(async () => {
      pollTimer = null;
      if (document.hidden) return;
      if (isMutating || isUserInteracting()) {
        schedulePoll(2000);
        return;
      }
      await fetchStatus(false, true);
      schedulePoll();
    }, delay);
  }

  async function fetchStatus(forceResetDraft, silent) {
    if (isFetchingStatus) return;
    isFetchingStatus = true;
    try {
      const res = await window.KsuBridge.exec(`${CLI} status`);
      if (res.errno !== 0 || !res.stdout) {
        if (!silent) showToast('Không đọc được trạng thái module');
        return;
      }
      serverData = JSON.parse(res.stdout.trim());
      if (!draftConfig || forceResetDraft || !dirty) {
        draftConfig = { ...serverData.config };
        if (forceResetDraft) setDirty(false);
      }
      renderDashboardAndSettings();
      if (serverData && serverData.applying) {
        schedulePoll(1200);
      }
    } catch (e) {
      if (!silent) showToast('Lỗi phân tích dữ liệu trạng thái');
    } finally {
      isFetchingStatus = false;
    }
  }

  async function saveConfigNow() {
    if (!draftConfig || isMutating) return;
    // Validate nhiệt độ tối đa chặt chẽ 35 – 45°C trước khi lưu
    const rawT = Number(draftConfig.BAT_MAX_TEMP_C);
    if (!Number.isFinite(rawT) || rawT < 35 || rawT > 45) {
      showToast('Nhiệt độ tối đa phải nằm trong khoảng 35°C – 45°C!');
      return;
    }
    draftConfig.BAT_MAX_TEMP_C = clampSnapTemp(rawT);

    const lines = Object.entries(draftConfig).map(([k, v]) => `${k}=${v}`).join('\n') + '\n';
    const b64 = utf8ToBase64(lines);
    isMutating = true;
    setApplyingUI(true);
    $('btnSave').disabled = true;
    $('btnSave').textContent = 'Đang lưu...';
    const res = await window.KsuBridge.exec(`${CLI} save-config ${b64}`);
    isMutating = false;
    $('btnSave').disabled = false;
    $('btnSave').textContent = 'Lưu & Áp dụng';
    if (res.errno === 0) {
      if (serverData) {
        serverData.config = { ...draftConfig };
        serverData.applying = true;
      }
      setDirty(false);
      renderDashboardAndSettings();
      window.KsuBridge.toast('Đã lưu — đang áp dụng siêu tốc ở nền!');
      schedulePoll(500);
    } else {
      setApplyingUI(false);
      showToast(`Lỗi lưu cấu hình: ${res.stderr || 'Unknown'}`);
    }
  }

  async function fetchLogs() {
    const res = await window.KsuBridge.exec(`${CLI} logs`);
    const nextText = (res.stdout || 'Chưa có nhật ký.').trim();
    const box = $('logBox');
    if (box && box.textContent !== nextText) {
      box.textContent = nextText;
      box.scrollTop = box.scrollHeight;
    }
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

    // Battery Quick Presets (Pin cực hạn — giữ 120Hz)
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
      draftConfig.BAT_CHARGE_LIMIT_ENABLED = 0;
      draftConfig.BAT_THERMAL_GUARD = 0;
      draftConfig.HOTSPOT_COOL_MODE = 0;
      draftConfig.BAT_HOTSPOT_SAVER = 0;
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

    // Thermal Guard: Numeric input + Slider bidirectional sync with strict 35–45°C validation
    $('rangeMaxTemp').addEventListener('input', (e) => {
      if (!draftConfig) return;
      const v = clampSnapTemp(e.target.value);
      draftConfig.BAT_MAX_TEMP_C = v;
      $('inputMaxTemp').value = formatTempC(v);
      $('inputMaxTemp').classList.remove('invalid');
      $('tempValidationMsg').classList.remove('show');
      setDirty(true);
      updateBatteryUI();
    });

    $('inputMaxTemp').addEventListener('input', (e) => {
      if (!draftConfig) return;
      const raw = String(e.target.value).replace(',', '.').trim();
      const val = Number(raw);
      const isValid = raw !== '' && Number.isFinite(val) && val >= 35 && val <= 45;
      $('inputMaxTemp').classList.toggle('invalid', !isValid);
      $('tempValidationMsg').classList.toggle('show', !isValid);
      if (isValid) {
        const snapped = Math.round(val * 2) / 2;
        draftConfig.BAT_MAX_TEMP_C = snapped;
        $('rangeMaxTemp').value = snapped;
        setDirty(true);
        updateBatteryUI();
      }
    });

    $('inputMaxTemp').addEventListener('blur', () => {
      if (!draftConfig) return;
      const raw = String($('inputMaxTemp').value).replace(',', '.').trim();
      const val = Number(raw);
      const fixed = clampSnapTemp(Number.isFinite(val) ? val : draftConfig.BAT_MAX_TEMP_C);
      if (!Number.isFinite(val) || val < 35 || val > 45) {
        showToast(`Đã điều chỉnh về ngưỡng hợp lệ ${formatTempC(fixed)}°C (35–45°C)`);
      }
      draftConfig.BAT_MAX_TEMP_C = fixed;
      $('inputMaxTemp').value = formatTempC(fixed);
      $('inputMaxTemp').classList.remove('invalid');
      $('tempValidationMsg').classList.remove('show');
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
        else if (target === 'maxtemp') {
          draftConfig.BAT_MAX_TEMP_C = clampSnapTemp(val);
          $('inputMaxTemp').value = formatTempC(draftConfig.BAT_MAX_TEMP_C);
          $('inputMaxTemp').classList.remove('invalid');
          $('tempValidationMsg').classList.remove('show');
        }
        setDirty(true);
        updateSpeedUI();
        updateBatteryUI();
      });
    });

    // Battery switches & profile (không có nút 60Hz)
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
      ['cfgBatAlwaysSaver', 'BAT_ALWAYS_BATTERY_SAVER'],
      ['cfgBatStandby', 'BAT_APP_STANDBY_RESTRICT'],
      ['cfgBatGmsDoze', 'BAT_GMS_DOZE'],
      ['cfgHotspotCoolMode', 'HOTSPOT_COOL_MODE'],
      ['cfgBatHotspotSaver', 'BAT_HOTSPOT_SAVER'],
      ['cfgBatChargeLimit', 'BAT_CHARGE_LIMIT_ENABLED'],
      ['cfgThermalGuard', 'BAT_THERMAL_GUARD'],
      ['cfgThermalPauseCharge', 'BAT_THERMAL_PAUSE_CHARGE'],
      ['cfgThermalKeepCharging', 'BAT_THERMAL_KEEP_CHARGING'],
    ];
    batToggleMap.forEach(([elId, key]) => {
      $(elId).addEventListener('change', (e) => {
        if (!draftConfig) return;
        draftConfig[key] = e.target.checked ? 1 : 0;
        setDirty(true);
        updateBatteryUI();
      });
    });

    // AdBlock Custom Domain Blocklist (tức thì qua cli.sh adblock-domain)
    async function addAdblockDomain() {
      const raw = $('inputAdblockDomain').value.trim().toLowerCase();
      if (!raw) return;
      const cleaned = raw.replace(/^https?:\/\//, '').replace(/\/.*$/, '').replace(/[^a-z0-9.,_-]/g, '');
      const parts = cleaned.split(',').filter((x) => x.includes('.'));
      if (parts.length === 0) {
        showToast('Tên miền không hợp lệ (VD: ads.example.com)');
        return;
      }
      $('btnAddAdblockDomain').disabled = true;
      for (const dom of parts) {
        await window.KsuBridge.exec(`${CLI} adblock-domain add ${dom}`);
      }
      $('btnAddAdblockDomain').disabled = false;
      $('inputAdblockDomain').value = '';
      window.KsuBridge.toast(`Đã chặn tức thì: ${parts.join(', ')}`);
      await fetchStatus(false);
    }

    $('btnAddAdblockDomain').addEventListener('click', addAdblockDomain);
    $('inputAdblockDomain').addEventListener('keydown', (e) => {
      if (e.key === 'Enter') {
        e.preventDefault();
        addAdblockDomain();
      }
    });

    // Hotspot custom domains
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
      ['cfgAdblockLocal', 'ADBLOCK_LOCAL_ENABLED'],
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

    // Poll interval slider
    if ($('rangePollInterval')) {
      $('rangePollInterval').addEventListener('input', (e) => {
        if (!draftConfig) return;
        const sec = Math.min(60, Math.max(4, Number(e.target.value) || 10));
        draftConfig.POLL_INTERVAL = sec;
        $('labelPollVal').textContent = `${sec}s`;
        setDirty(true);
      });
    }

    // Re-scan kernel capabilities & refresh daemon mode
    if ($('btnRefreshCaps')) {
      $('btnRefreshCaps').addEventListener('click', async () => {
        const btn = $('btnRefreshCaps');
        btn.disabled = true;
        btn.textContent = 'Đang quét...';
        await window.KsuBridge.exec(`${CLI} refresh-caps`);
        btn.disabled = false;
        btn.textContent = 'Quét lại';
        window.KsuBridge.toast('Đã quét lại tính năng kernel & cập nhật Daemon!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }

    // Custom Upstream DNS
    $('cfgUpstreamDns').addEventListener('change', (e) => {
      if (!draftConfig) return;
      const val = e.target.value;
      const wrap = $('customDnsWrap');
      if (val === '__custom__') {
        if (wrap) {
          wrap.style.display = 'flex';
          $('inputCustomDns').value = draftConfig.UPSTREAM_DNS || '';
          $('inputCustomDns').focus();
        }
        return;
      }
      if (wrap) wrap.style.display = 'none';
      draftConfig.UPSTREAM_DNS = val;
      setDirty(true);
    });

    if ($('btnApplyCustomDns')) {
      $('btnApplyCustomDns').addEventListener('click', () => {
        if (!draftConfig) return;
        const raw = $('inputCustomDns').value.trim();
        const ips = raw.split(/[,\s;]+/).map((s) => s.trim()).filter((ip) => {
          const m = ip.match(/^(\d{1,3})\.(\d{1,3})\.(\d{1,3})\.(\d{1,3})$/);
          return m && [m[1], m[2], m[3], m[4]].every((o) => Number(o) >= 0 && Number(o) <= 255);
        });
        if (ips.length === 0) {
          showToast('Vui lòng nhập IP DNS hợp lệ (VD: 1.0.0.1,9.9.9.9)');
          return;
        }
        const unique = Array.from(new Set(ips)).join(',');
        draftConfig.UPSTREAM_DNS = unique;
        $('customDnsWrap').style.display = 'none';
        setDirty(true);
        renderDashboardAndSettings();
        showToast(`Đã chọn DNS tùy chỉnh: ${unique} (hãy bấm Lưu & Áp dụng)`);
      });
    }

    // Sync / Restart AdBlock 24/7
    async function runSyncAdblock(btn) {
      if (btn) btn.disabled = true;
      const res = await window.KsuBridge.exec(`${CLI} sync-adblock`);
      if (btn) btn.disabled = false;
      try {
        const parsed = JSON.parse((res.stdout || '{}').trim());
        if (parsed.dnsmasq_running) {
          window.KsuBridge.toast(parsed.adblock_local_active ? 'AdBlock 24/7 (:5354) đang hoạt động!' : 'Đã khởi chạy dnsmasq :5354!');
        } else if (parsed.dnsmasq_err) {
          showToast(`Lỗi dnsmasq: ${parsed.dnsmasq_err}`);
        } else {
          showToast('Đã đồng bộ AdBlock (kiểm tra Private DNS hoặc Nhật ký)');
        }
      } catch (_) {
        showToast('Đã gửi lệnh đồng bộ AdBlock');
      }
      await fetchStatus(false);
      await fetchLogs();
    }

    if ($('btnSyncAdblock')) {
      $('btnSyncAdblock').addEventListener('click', () => runSyncAdblock($('btnSyncAdblock')));
    }
    if ($('btnSyncAdblockDev')) {
      $('btnSyncAdblockDev').addEventListener('click', () => runSyncAdblock($('btnSyncAdblockDev')));
    }

    // 1-tap Private DNS mode switch
    if ($('btnPdnsAuto')) {
      $('btnPdnsAuto').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} set-private-dns opportunistic`);
        window.KsuBridge.toast('Đã chuyển Private DNS sang Tự động & bật AdBlock 24/7!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }
    if ($('btnPdnsOff')) {
      $('btnPdnsOff').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} set-private-dns off`);
        window.KsuBridge.toast('Đã tắt Private DNS & bật AdBlock 24/7!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }

    // Live AdBlock DNS Tester
    async function runDnsTest() {
      const inp = $('inputDnsTest');
      const box = $('dnsTestResult');
      const btn = $('btnDnsTest');
      const raw = (inp.value || 'doubleclick.net').trim().toLowerCase()
        .replace(/^https?:\/\//, '').replace(/\/.*$/, '').replace(/[^a-z0-9._-]/g, '');
      if (!raw || !raw.includes('.')) {
        showToast('Tên miền kiểm tra không hợp lệ');
        return;
      }
      btn.disabled = true;
      btn.textContent = 'Đang thử...';
      const res = await window.KsuBridge.exec(`${CLI} dns-test ${raw}`);
      btn.disabled = false;
      btn.textContent = 'Kiểm tra';
      try {
        const d = JSON.parse((res.stdout || '{}').trim());
        box.className = `dns-test-result show ${d.blocked_live || d.in_list ? 'ok' : 'warn'}`;
        const liveTxt = d.blocked_live
          ? `✅ ĐANG CHẶN THỰC TẾ (${escapeHtml(d.resolved || '0.0.0.0')})`
          : d.in_list
            ? `⚠️ Có trong bộ lọc (${escapeHtml(d.list_source)}) nhưng phân giải ra ${escapeHtml(d.resolved || 'không rõ')} (kiểm tra Private DNS / dnsmasq)`
            : `ℹ️ KHÔNG BỊ CHẶN (${escapeHtml(d.resolved || 'không rõ')})`;
        box.innerHTML = `
          <div><strong>${escapeHtml(d.domain)}</strong> — ${liveTxt}</div>
          <div style="font-size:11px; color:var(--text-muted); margin-top:4px; font-family:ui-monospace,monospace;">
            dnsmasq :5354: ${d.dnsmasq_running ? 'Đang chạy' : 'Chưa chạy'} • AdBlock 24/7: ${d.adblock_local_active ? 'BẬT' : 'Tắt'}
            ${d.output ? `<br/>${escapeHtml(d.output)}` : ''}
          </div>
        `;
      } catch (_) {
        box.className = 'dns-test-result show warn';
        box.textContent = `Không đọc được kết quả kiểm tra DNS: ${res.stdout || res.stderr || 'Unknown'}`;
      }
    }

    if ($('btnDnsTest')) {
      $('btnDnsTest').addEventListener('click', runDnsTest);
      $('inputDnsTest').addEventListener('keydown', (e) => {
        if (e.key === 'Enter') {
          e.preventDefault();
          runDnsTest();
        }
      });
    }

    // Manual MAC Manager (Offline / Pre-configured device control)
    if ($('manualModeSelect')) {
      $('manualModeSelect').addEventListener('change', (e) => {
        $('manualSpeedWrap').style.display = e.target.value === 'limit' ? 'grid' : 'none';
      });
    }

    if ($('btnManualMacApply')) {
      $('btnManualMacApply').addEventListener('click', async () => {
        const mac = $('manualMacInput').value.trim().toLowerCase().replace(/-/g, ':');
        const alias = $('manualAliasInput').value.trim();
        const mode = $('manualModeSelect').value;
        if (!/^([0-9a-f]{2}:){5}[0-9a-f]{2}$/.test(mac)) {
          showToast('Địa chỉ MAC không hợp lệ (VD: aa:bb:cc:11:22:33)');
          return;
        }
        const btn = $('btnManualMacApply');
        btn.disabled = true;
        if (alias) {
          await window.KsuBridge.exec(`${CLI} alias set ${mac} ${utf8ToBase64(alias)}`);
        }
        if (mode === 'limit') {
          const dl = Math.max(0, Number($('manualDlInput').value) || 0);
          const ul = Math.max(0, Number($('manualUlInput').value) || 0);
          await window.KsuBridge.exec(`${CLI} client-limit set ${mac} ${dl} ${ul}`);
        } else if (mode === 'vip') {
          await window.KsuBridge.exec(`${CLI} client vip ${mac}`);
        } else if (mode === 'block') {
          await window.KsuBridge.exec(`${CLI} client block ${mac}`);
        } else if (!alias) {
          btn.disabled = false;
          showToast('Vui lòng nhập Tên gợi nhớ hoặc chọn chế độ VIP / Chặn / Tốc độ riêng');
          return;
        }
        btn.disabled = false;
        $('manualMacInput').value = '';
        $('manualAliasInput').value = '';
        window.KsuBridge.toast(`Đã lưu thiết lập cho thiết bị ${alias || mac}`);
        await fetchStatus(true);
        await fetchLogs();
      });
    }

    // Live System Inspector (No terminal needed)
    async function runInspect(section) {
      currentInspectSection = section || currentInspectSection || 'summary';
      document.querySelectorAll('#inspectTabs .inspect-tab').forEach((t) => {
        t.classList.toggle('active', t.getAttribute('data-inspect') === currentInspectSection);
      });
      const box = $('inspectBox');
      if (box) box.textContent = 'Đang thu thập thông tin trực tiếp...';
      const res = await window.KsuBridge.exec(`${CLI} inspect ${currentInspectSection}`);
      if (box) {
        box.textContent = (res.stdout || res.stderr || 'Không có dữ liệu.').trim();
        box.scrollTop = 0;
      }
    }

    document.querySelectorAll('#inspectTabs .inspect-tab').forEach((tab) => {
      tab.addEventListener('click', () => {
        runInspect(tab.getAttribute('data-inspect'));
      });
    });

    if ($('btnRunInspect')) {
      $('btnRunInspect').addEventListener('click', () => runInspect(currentInspectSection));
    }
    if ($('btnCopyInspect')) {
      $('btnCopyInspect').addEventListener('click', () => {
        copyTextToClipboard($('inspectBox').textContent, 'Đã sao chép kết quả chẩn đoán');
      });
    }

    // Tab 5 immediate battery & migration controls
    if ($('btnBatApplyNow')) {
      $('btnBatApplyNow').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} battery-apply`);
        window.KsuBridge.toast('Đã áp dụng lại toàn bộ tối ưu pin & Thermal Guard!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }
    if ($('btnThermalStepNow')) {
      $('btnThermalStepNow').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} thermal-step`);
        window.KsuBridge.toast('Đã kiểm tra & cập nhật mức Thermal Guard ngay lập tức!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }
    if ($('btnMigrateLegacy')) {
      $('btnMigrateLegacy').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} migrate-legacy`);
        window.KsuBridge.toast('Đã gỡ khóa 60Hz (giữ 120Hz/LTPO) & unforce Doze!');
        await fetchStatus(false);
        await fetchLogs();
      });
    }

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
      window.KsuBridge.toast('Đã nạp lại quy tắc H&B');
      await fetchStatus(false);
      await fetchLogs();
    });

    $('btnRestartDaemon').addEventListener('click', async () => {
      await window.KsuBridge.exec(`${CLI} restart-daemon`);
      window.KsuBridge.toast('Đã khởi động lại Daemon H&B');
      await fetchStatus(false);
      await fetchLogs();
    });

    if ($('btnStopDaemon')) {
      $('btnStopDaemon').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} stop-daemon`);
        window.KsuBridge.toast('Đã dừng Daemon nền H&B');
        await fetchStatus(false);
        await fetchLogs();
      });
    }

    if ($('btnClearAllRules')) {
      $('btnClearAllRules').addEventListener('click', async () => {
        await window.KsuBridge.exec(`${CLI} clear`);
        window.KsuBridge.toast('Đã gỡ toàn bộ quy tắc mạng & AdBlock');
        await fetchStatus(false);
        await fetchLogs();
      });
    }

    if ($('btnResetConfig')) {
      $('btnResetConfig').addEventListener('click', async () => {
        if (!window.confirm('Đặt lại toàn bộ cấu hình H&B về mặc định v2.0.2? (Tên gợi nhớ thiết bị vẫn được giữ lại)')) {
          return;
        }
        await window.KsuBridge.exec(`${CLI} reset-config`);
        window.KsuBridge.toast('Đã đặt lại cấu hình mặc định H&B!');
        await fetchStatus(true);
        await fetchLogs();
      });
    }

    $('btnRefreshLogs').addEventListener('click', fetchLogs);

    if ($('btnCopyLogs')) {
      $('btnCopyLogs').addEventListener('click', () => {
        copyTextToClipboard($('logBox').textContent, 'Đã sao chép nhật ký hoạt động');
      });
    }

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
    await fetchStatus(true, false);

    document.addEventListener('visibilitychange', () => {
      if (document.hidden) {
        if (pollTimer) {
          clearTimeout(pollTimer);
          pollTimer = null;
        }
      } else {
        fetchStatus(false, true).then(() => schedulePoll());
      }
    });

    schedulePoll();
  }

  document.addEventListener('DOMContentLoaded', bootstrap);
})();
