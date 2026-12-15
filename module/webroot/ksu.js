/**
 * Hotspot Guard - KernelSU / APatch / WebUI-X Bridge Wrapper
 * Không phụ thuộc thư viện ngoài (100% offline trong webroot).
 * Tự động phát hiện window.ksu trên thiết bị thật và fallback chế độ Demo khi mở trên trình duyệt.
 */
(function (global) {
  'use strict';

  let callbackSeq = 0;

  function hasNativeKsu() {
    return typeof global.ksu !== 'undefined' && typeof global.ksu.exec === 'function';
  }

  function getModuleDir() {
    if (hasNativeKsu() && typeof global.ksu.moduleInfo === 'function') {
      try {
        const info = JSON.parse(global.ksu.moduleInfo());
        if (info && info.moduleDir) return info.moduleDir;
      } catch (_) {}
    }
    return '/data/adb/modules/hotspot_guard';
  }

  function exec(command, options) {
    if (!hasNativeKsu()) {
      return mockExec(command);
    }
    return new Promise((resolve) => {
      const cbName = `__hsg_cb_${Date.now()}_${++callbackSeq}`;
      global[cbName] = function (errno, stdout, stderr) {
        try {
          delete global[cbName];
        } catch (_) {
          global[cbName] = undefined;
        }
        resolve({
          errno: Number(errno) || 0,
          stdout: stdout == null ? '' : String(stdout),
          stderr: stderr == null ? '' : String(stderr),
        });
      };
      try {
        const optsJson = JSON.stringify(options || {});
        global.ksu.exec(command, optsJson, cbName);
      } catch (err) {
        try {
          delete global[cbName];
        } catch (_) {}
        resolve({ errno: 1, stdout: '', stderr: String(err) });
      }
    });
  }

  function toast(msg) {
    if (hasNativeKsu() && typeof global.ksu.toast === 'function') {
      try {
        global.ksu.toast(String(msg));
        return;
      } catch (_) {}
    }
    // Fallback UI toast sẽ được xử lý bởi app.js
    const ev = new CustomEvent('hsg-toast', { detail: String(msg) });
    global.dispatchEvent(ev);
  }

  function enableEdgeToEdge() {
    if (hasNativeKsu()) {
      try {
        if (typeof global.ksu.enableEdgeToEdge === 'function') {
          global.ksu.enableEdgeToEdge(true);
        } else if (typeof global.ksu.enableInsets === 'function') {
          global.ksu.enableInsets(true);
        }
      } catch (_) {}
    }
  }

  // =========================================================================
  // Browser Preview Mock Backend (chỉ kích hoạt khi mở ngoài KernelSU WebView)
  // =========================================================================
  const mockState = {
    version: '1.6.0',
    daemon_running: true,
    daemon_mode: 'netlink_event',
    dnsmasq_running: true,
    dnsmasq_err: '',
    hosts_count: 84210,
    hotspot_active: true,
    rules_active: true,
    active_iface: 'ap0',
    candidate_ifaces: ['ap0', 'wlan1', 'wlan2', 'swlan0', 'rndis0'],
    tc_modes: { dl: 'htb_per_device', ul: 'hashlimit_per_device', throttle: 'htb_fw' },
    stats: {
      tx_bytes: 184520000,
      rx_bytes: 28140000,
      blocked_pkts: 412,
      throttled_pkts: 1285,
      ts: Math.floor(Date.now() / 1000),
    },
    battery: {
      capacity: 68,
      temp_c: 35.4,
      current_ma: -245,
      voltage_mv: 3940,
      status: 'Discharging',
      charge_ctrl_supported: true,
      charge_throttle_supported: true,
      charge_paused: false,
      screen_sleep_active: false,
      thermal_level: 0,
    },
    capabilities: {
      tc: 1,
      iptables: 1,
      ip6tables: 1,
      string: 1,
      connbytes: 1,
      hashlimit: 1,
      connmark: 1,
      mac: 1,
      settings: 1,
      dnsmasq: 1,
      conntrack: 1,
    },
    config: {
      ENABLED: 1,
      HOTSPOT_IFACE: 'auto',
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
      CUSTOM_DOMAINS: '',
      CUSTOM_DOMAINS_MODE: 'block',
      ADBLOCK_HOSTS_ENABLED: 1,
      UPSTREAM_DNS: '1.1.1.1,8.8.8.8',
      BLOCK_IPV6_DNS: 1,
      BLOCK_QUIC: 1,
      BLOCK_DOT: 1,
      FILTER_IPV6: 1,
      DISABLE_TETHER_OFFLOAD: 1,
      BLOCK_LOCAL_APPS: 0,
      BLOCKED_MACS: '',
      WHITELIST_MACS: 'dc:a6:32:44:55:66',
      CLIENT_LIMITS: '9c:b6:d0:77:88:99|1024|512',
      POLL_INTERVAL: 10,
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
      BAT_CHARGE_LIMIT_PCT: 80,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
      BAT_THERMAL_60HZ: 1,
    },
    clients: [
      { ip: '192.168.43.102', mac: 'a4:c3:f0:11:22:33', hostname: 'iPhone-cua-Minh', state: 'REACHABLE', blocked: false, vip: false, custom_limit: false, limit_dl: -1, limit_ul: -1 },
      { ip: '192.168.43.118', mac: 'dc:a6:32:44:55:66', hostname: 'MacBook-Pro', state: 'REACHABLE', blocked: false, vip: true, custom_limit: false, limit_dl: -1, limit_ul: -1 },
      { ip: '192.168.43.145', mac: '9c:b6:d0:77:88:99', hostname: 'Redmi-Note-13', state: 'REACHABLE', blocked: false, vip: false, custom_limit: true, limit_dl: 1024, limit_ul: 512 },
    ],
    logs: [
      '[2026-12-15 09:00:02] Đã áp dụng Tối ưu Pin Cực Hạn [profile=extreme] (Doze=1, CPU=1, BgScan=1, 60Hz=0, Standby=1, GMS=1)',
      '[2026-12-15 09:00:02] Daemon Hotspot Guard v1.4.0 khởi động (PID 4821, mode=netlink_event)',
      '[2026-12-15 09:00:05] Phát hiện Wi-Fi Hotspot hoạt động trên giao diện: ap0',
      '[2026-12-15 09:00:05] Đã khởi chạy AdBlock DNS proxy (dnsmasq PID=4910 :5354, hosts=84210 dòng)',
      '[2026-12-15 09:00:06] Áp dụng trên ap0 [per_device] | DL=5000k(htb_per_device,2dev) UL=2000k(hashlimit_per_device) AdBlock=1 Connbytes=1',
    ],
  };

  function parseClientLimitsMap(str) {
    const map = {};
    (str || '').split(',').filter(Boolean).forEach((entry) => {
      const [m, dl, ul] = entry.split('|');
      if (m) map[m.toLowerCase()] = { dl: Number(dl) || 0, ul: Number(ul) || 0 };
    });
    return map;
  }

  function serializeClientLimitsMap(map) {
    return Object.entries(map).map(([m, v]) => `${m}|${v.dl}|${v.ul}`).join(',');
  }

  function syncMockClientFlags() {
    const blocked = new Set((mockState.config.BLOCKED_MACS || '').split(',').filter(Boolean));
    const vip = new Set((mockState.config.WHITELIST_MACS || '').split(',').filter(Boolean));
    const limits = parseClientLimitsMap(mockState.config.CLIENT_LIMITS);
    mockState.clients.forEach((c) => {
      c.blocked = blocked.has(c.mac);
      c.vip = vip.has(c.mac);
      if (limits[c.mac]) {
        c.custom_limit = true;
        c.limit_dl = limits[c.mac].dl;
        c.limit_ul = limits[c.mac].ul;
      } else {
        c.custom_limit = false;
        c.limit_dl = -1;
        c.limit_ul = -1;
      }
    });
  }

  function mockExec(command) {
    return new Promise((resolve) => {
      setTimeout(() => {
        if (command.includes('cli.sh status')) {
          const now = Math.floor(Date.now() / 1000);
          const dt = Math.max(1, now - mockState.stats.ts);
          const dlCap = mockState.config.SPEED_LIMIT_ENABLED && mockState.config.DOWNLOAD_KBPS > 0
            ? mockState.config.DOWNLOAD_KBPS
            : 25000;
          const ulCap = mockState.config.SPEED_LIMIT_ENABLED && mockState.config.UPLOAD_KBPS > 0
            ? mockState.config.UPLOAD_KBPS
            : 10000;
          const simDlKbps = mockState.config.ENABLED ? Math.min(dlCap, Math.floor(dlCap * (0.45 + Math.random() * 0.45))) : 8500;
          const simUlKbps = mockState.config.ENABLED ? Math.min(ulCap, Math.floor(ulCap * (0.25 + Math.random() * 0.4))) : 2400;
          mockState.stats.tx_bytes += Math.floor((simDlKbps * 1000 / 8) * dt);
          mockState.stats.rx_bytes += Math.floor((simUlKbps * 1000 / 8) * dt);
          if (mockState.config.ENABLED) {
            mockState.stats.blocked_pkts += Math.floor(Math.random() * 6);
            mockState.stats.throttled_pkts += Math.floor(Math.random() * 14);
          }
          mockState.stats.ts = now;
          mockState.rules_active = mockState.config.ENABLED === 1;
          syncMockClientFlags();
          resolve({ errno: 0, stdout: JSON.stringify(mockState), stderr: '' });
          return;
        }
        if (command.includes('cli.sh save-config ')) {
          const b64 = command.split('cli.sh save-config ')[1].trim().replace(/^['"]|['"]$/g, '');
          try {
            const txt = decodeURIComponent(escape(atob(b64)));
            txt.split('\n').forEach((line) => {
              const idx = line.indexOf('=');
              if (idx > 0) {
                const k = line.slice(0, idx).trim();
                const v = line.slice(idx + 1).trim();
                if (k in mockState.config) {
                  mockState.config[k] = typeof mockState.config[k] === 'number' ? Number(v) : v;
                }
              }
            });
            mockState.rules_active = mockState.config.ENABLED === 1;
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã lưu & áp dụng cấu hình [${mockState.config.SPEED_LIMIT_SCOPE}] (DL=${mockState.config.DOWNLOAD_KBPS}k, UL=${mockState.config.UPLOAD_KBPS}k)`);
            resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          } catch (e) {
            resolve({ errno: 1, stdout: '{"ok":false}', stderr: String(e) });
          }
          return;
        }
        if (command.includes('cli.sh client-limit ')) {
          const parts = command.split('cli.sh client-limit ')[1].trim().split(/\s+/);
          const sub = parts[0];
          const mac = (parts[1] || '').toLowerCase();
          const map = parseClientLimitsMap(mockState.config.CLIENT_LIMITS);
          if (sub === 'set') {
            const dl = Number(parts[2]) || 0;
            const ul = Number(parts[3]) || 0;
            mockState.config.BLOCKED_MACS = (mockState.config.BLOCKED_MACS || '').split(',').filter((m) => m && m !== mac).join(',');
            mockState.config.WHITELIST_MACS = (mockState.config.WHITELIST_MACS || '').split(',').filter((m) => m && m !== mac).join(',');
            map[mac] = { dl, ul };
            mockState.config.CLIENT_LIMITS = serializeClientLimitsMap(map);
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đặt tốc độ riêng cho ${mac}: DL=${dl}k UL=${ul}k`);
          } else if (sub === 'clear') {
            delete map[mac];
            mockState.config.CLIENT_LIMITS = serializeClientLimitsMap(map);
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã gỡ tốc độ riêng của ${mac}`);
          }
          syncMockClientFlags();
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (command.includes('cli.sh client ')) {
          const parts = command.split('cli.sh client ')[1].trim().split(/\s+/);
          const act = parts[0];
          const mac = (parts[1] || '').toLowerCase();
          let blocked = (mockState.config.BLOCKED_MACS || '').split(',').filter(Boolean);
          let vip = (mockState.config.WHITELIST_MACS || '').split(',').filter(Boolean);
          if (act === 'block') {
            vip = vip.filter((m) => m !== mac);
            if (!blocked.includes(mac)) blocked.push(mac);
          } else if (act === 'unblock') {
            blocked = blocked.filter((m) => m !== mac);
          } else if (act === 'vip') {
            blocked = blocked.filter((m) => m !== mac);
            if (!vip.includes(mac)) vip.push(mac);
          } else if (act === 'unvip') {
            vip = vip.filter((m) => m !== mac);
          }
          mockState.config.BLOCKED_MACS = blocked.join(',');
          mockState.config.WHITELIST_MACS = vip.join(',');
          syncMockClientFlags();
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Cập nhật thiết bị ${mac}: ${act}`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (command.includes('cli.sh logs')) {
          resolve({ errno: 0, stdout: mockState.logs.join('\n'), stderr: '' });
          return;
        }
        if (command.includes('cli.sh clear-logs')) {
          mockState.logs = ['[Preview] Đã xóa nhật ký.'];
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (command.includes('cli.sh apply') || command.includes('cli.sh restart-daemon')) {
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã nạp lại quy tắc Hotspot Guard.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
      }, 120);
    });
  }

  global.KsuBridge = {
    isNative: hasNativeKsu,
    getModuleDir,
    exec,
    toast,
    enableEdgeToEdge,
  };
})(window);
