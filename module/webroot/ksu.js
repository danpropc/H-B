/**
 * H&B (Hotspot and Battery manager) v2.0.0 - KernelSU / APatch / WebUI-X Bridge Wrapper
 * Không phụ thuộc thư viện ngoài (100% offline trong webroot).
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
    version: '2.0.2',
    brand: 'H&B',
    applying: false,
    daemon_running: true,
    daemon_mode: 'event_driven',
    dnsmasq_running: true,
    dnsmasq_err: '',
    adblock_local_active: true,
    private_dns_mode: 'opportunistic',
    private_dns_strict: false,
    hosts_count: 84210,
    base_adblock_count: 165,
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
      hotspot_cool_active: true,
      hotspot_charging_shift: false,
      effective_max_temp_c: 38.0,
      thermal_level: 0,
    },
    capabilities: {
      tc: 1,
      iptables: 1,
      ip6tables: 1,
      ip6_nat: 1,
      string: 1,
      connbytes: 1,
      hashlimit: 1,
      connmark: 1,
      mac: 1,
      owner: 1,
      settings: 1,
      dnsmasq: 1,
      dnsmasq_v6: 1,
      conntrack: 1,
      inotifyd: 1,
      device_config: 1,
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
      ADBLOCK_LOCAL_ENABLED: 1,
      ADBLOCK_HOSTS_ENABLED: 1,
      ADBLOCK_CUSTOM_DOMAINS: 'ads.example.com,tracker.test.vn',
      ADBLOCK_CUSTOM_DISABLED: 'promo.demo.net',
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
      BAT_APP_STANDBY_RESTRICT: 1,
      BAT_GMS_DOZE: 1,
      HOTSPOT_COOL_MODE: 1,
      BAT_HOTSPOT_SAVER: 0,
      BAT_ALWAYS_BATTERY_SAVER: 0,
      BAT_SCREEN_OFF_SLEEP: 1,
      BAT_CHARGE_LIMIT_ENABLED: 0,
      BAT_CHARGE_LIMIT_PCT: 80,
      BAT_THERMAL_GUARD: 1,
      BAT_MAX_TEMP_C: 38,
      BAT_THERMAL_PAUSE_CHARGE: 1,
      BAT_THERMAL_KEEP_CHARGING: 1,
    },
    aliases: {
      'dc:a6:32:44:55:66': 'Laptop làm việc',
      '9c:b6:d0:77:88:99': 'Máy khách',
    },
    clients: [
      { ip: '192.168.43.102', mac: 'a4:c3:f0:11:22:33', hostname: 'iPad-Air', alias: '', state: 'REACHABLE', blocked: false, vip: false, custom_limit: false, limit_dl: -1, limit_ul: -1 },
      { ip: '192.168.43.118', mac: 'dc:a6:32:44:55:66', hostname: 'MacBook-Pro', alias: 'Laptop làm việc', state: 'REACHABLE', blocked: false, vip: true, custom_limit: false, limit_dl: -1, limit_ul: -1 },
      { ip: '192.168.43.145', mac: '9c:b6:d0:77:88:99', hostname: 'Redmi-Note-13', alias: 'Máy khách', state: 'REACHABLE', blocked: false, vip: false, custom_limit: true, limit_dl: 1024, limit_ul: 512 },
    ],
    logs: [
      '[2026-12-15 09:00:02] H&B v2.0.0: đã khôi phục thiết lập tần số quét gốc (giữ 120Hz/LTPO ColorOS 15).',
      '[2026-12-15 09:00:02] H&B Daemon v2.0.0 khởi động (PID 4821, mode=event_driven, MaxTemp=38°C, LocalAdBlock=1)',
      '[2026-12-15 09:00:05] Đã khởi chạy dnsmasq :5354 (PID=4910, gid=3004, tích hợp=165 + hosts=84210)',
      '[2026-12-15 09:00:06] Hotspot Cool Mode BẬT: hạ nhẹ trần Big/Prime & kích hoạt Fast-Path trên ap0.',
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

  function decodeBase64Utf8(b64) {
    const bin = atob(b64);
    const bytes = new Uint8Array(bin.length);
    for (let i = 0; i < bin.length; i++) bytes[i] = bin.charCodeAt(i);
    return new TextDecoder().decode(bytes);
  }

  function syncMockClientFlags() {
    const blocked = new Set((mockState.config.BLOCKED_MACS || '').split(',').filter(Boolean));
    const vip = new Set((mockState.config.WHITELIST_MACS || '').split(',').filter(Boolean));
    const limits = parseClientLimitsMap(mockState.config.CLIENT_LIMITS);
    mockState.clients.forEach((c) => {
      c.blocked = blocked.has(c.mac);
      c.vip = vip.has(c.mac);
      c.alias = mockState.aliases[c.mac] || '';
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
    mockState.adblock_local_active = mockState.config.ENABLED === 1 && mockState.config.ADBLOCK_LOCAL_ENABLED === 1 && !mockState.private_dns_strict;
    mockState.dnsmasq_running = mockState.config.ENABLED === 1 && (mockState.config.ADBLOCK_LOCAL_ENABLED === 1 || mockState.config.ADBLOCK_HOSTS_ENABLED === 1);
    mockState.battery.effective_max_temp_c = Number(mockState.config.BAT_MAX_TEMP_C) || 38;
  }

  function mockExec(command) {
    return new Promise((resolve) => {
      setTimeout(() => {
        const m = String(command || '').match(/cli\.sh["']?\s+(\S+)(?:\s+(.*))?$/);
        const subCmd = m ? m[1] : '';
        const argStr = m && m[2] ? m[2].trim() : '';

        if (subCmd === 'status') {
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
        if (subCmd === 'save-config') {
          const b64 = argStr.replace(/^['"]|['"]$/g, '');
          try {
            const txt = decodeBase64Utf8(b64);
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
            syncMockClientFlags();
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã lưu & áp dụng cấu hình H&B (MaxTemp=${mockState.config.BAT_MAX_TEMP_C}°C)`);
            resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          } catch (e) {
            resolve({ errno: 1, stdout: '{"ok":false}', stderr: String(e) });
          }
          return;
        }
        if (subCmd === 'alias') {
          const parts = argStr.split(/\s+/);
          const sub = parts[0];
          const mac = (parts[1] || '').toLowerCase();
          if (sub === 'set' && parts[2]) {
            try {
              const name = decodeBase64Utf8(parts[2]).trim();
              if (name) mockState.aliases[mac] = name;
              else delete mockState.aliases[mac];
              mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đặt tên gợi nhớ ${mac} -> ${name || '(xóa)'}`);
            } catch (_) {}
          } else if (sub === 'clear') {
            delete mockState.aliases[mac];
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã xóa tên gợi nhớ ${mac}`);
          }
          syncMockClientFlags();
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'adblock-domain') {
          const parts = argStr.split(/\s+/);
          const sub = parts[0];
          const dom = (parts[1] || '').toLowerCase();
          let en = (mockState.config.ADBLOCK_CUSTOM_DOMAINS || '').split(',').filter(Boolean);
          let dis = (mockState.config.ADBLOCK_CUSTOM_DISABLED || '').split(',').filter(Boolean);
          if (sub === 'add') {
            dis = dis.filter((d) => d !== dom);
            if (!en.includes(dom)) en.push(dom);
          } else if (sub === 'toggle') {
            if (en.includes(dom)) {
              en = en.filter((d) => d !== dom);
              if (!dis.includes(dom)) dis.push(dom);
            } else {
              dis = dis.filter((d) => d !== dom);
              if (!en.includes(dom)) en.push(dom);
            }
          } else if (sub === 'remove') {
            en = en.filter((d) => d !== dom);
            dis = dis.filter((d) => d !== dom);
          }
          mockState.config.ADBLOCK_CUSTOM_DOMAINS = en.join(',');
          mockState.config.ADBLOCK_CUSTOM_DISABLED = dis.join(',');
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] AdBlock tùy biến (${sub}): ${dom} -> reload dnsmasq & flush conntrack`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'client-limit') {
          const parts = argStr.split(/\s+/);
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
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Cập nhật tốc độ tức thì ${mac}: DL=${dl}k UL=${ul}k`);
          } else if (sub === 'clear') {
            delete map[mac];
            mockState.config.CLIENT_LIMITS = serializeClientLimitsMap(map);
            mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã gỡ tốc độ riêng của ${mac}`);
          }
          syncMockClientFlags();
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'client') {
          const parts = argStr.split(/\s+/);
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
        if (subCmd === 'logs') {
          resolve({ errno: 0, stdout: mockState.logs.join('\n'), stderr: '' });
          return;
        }
        if (subCmd === 'clear-logs') {
          mockState.logs = ['[Preview] Đã xóa nhật ký.'];
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'sync-adblock') {
          syncMockClientFlags();
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã đồng bộ & khởi chạy lại AdBlock 24/7 (:5354).`);
          resolve({ errno: 0, stdout: JSON.stringify({ ok: true, dnsmasq_running: mockState.dnsmasq_running, adblock_local_active: mockState.adblock_local_active, dnsmasq_err: '' }), stderr: '' });
          return;
        }
        if (subCmd === 'set-private-dns') {
          const mode = argStr.split(/\s+/)[0] || 'opportunistic';
          mockState.private_dns_mode = mode;
          mockState.private_dns_strict = false;
          syncMockClientFlags();
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã chuyển Private DNS sang '${mode}'.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'dns-test') {
          const dom = (argStr.split(/\s+/)[0] || 'doubleclick.net').toLowerCase();
          const custom = (mockState.config.ADBLOCK_CUSTOM_DOMAINS || '').split(',').filter(Boolean);
          const isBlocked = custom.includes(dom) || dom.includes('doubleclick') || dom.includes('ads') || dom.includes('adservice');
          resolve({
            errno: 0,
            stdout: JSON.stringify({
              ok: true,
              domain: dom,
              in_list: isBlocked,
              list_source: custom.includes(dom) ? 'dnsmasq.conf (tùy biến)' : isBlocked ? 'adblock_base.conf (tích hợp)' : '',
              blocked_live: isBlocked && mockState.dnsmasq_running,
              resolved: isBlocked && mockState.dnsmasq_running ? '0.0.0.0' : '93.184.216.34',
              dnsmasq_running: mockState.dnsmasq_running,
              adblock_local_active: mockState.adblock_local_active,
              output: isBlocked ? `PING ${dom} (0.0.0.0): blocked by H&B AdBlock :5354` : `PING ${dom} (93.184.216.34): allowed`,
            }),
            stderr: '',
          });
          return;
        }
        if (subCmd === 'inspect') {
          const sec = argStr || 'summary';
          const samples = {
            summary: `=== H&B v${mockState.version} — TỔNG HỢP HỆ THỐNG (Preview) ===\nTrạng thái   : ${mockState.config.ENABLED ? 'ĐANG BẬT' : 'ĐANG TẮT'}\nHotspot      : ${mockState.active_iface} (cấu hình: ${mockState.config.HOTSPOT_IFACE})\nDaemon       : ${mockState.daemon_running ? 'Đang chạy (mode=' + mockState.daemon_mode + ')' : 'Đã dừng'}\nAdBlock DNS  : ${mockState.dnsmasq_running ? 'Đang chạy (:5354, Local24/7=BẬT)' : 'Đang dừng'}\nThermal Guard: Max=${mockState.config.BAT_MAX_TEMP_C}°C | CoolHS=${mockState.config.HOTSPOT_COOL_MODE} | 120Hz=Giữ nguyên\nChu kỳ nền   : ${mockState.config.POLL_INTERVAL}s`,
            iptables: '=== IPTABLES NAT OUTPUT & HSG_LOCAL_DNS ===\n-A OUTPUT -j HSG_LOCAL_DNS\n-A HSG_LOCAL_DNS -m owner --uid-owner 0 --gid-owner 3004 -j RETURN\n-A HSG_LOCAL_DNS -p udp --dport 53 -j REDIRECT --to-ports 5354\n\n=== IPTABLES FILTER HSG_FWD_IN (Fast-Path) ===\n-A HSG_FWD_IN -m conntrack --ctstate RELATED,ESTABLISHED -m connbytes --connbytes 6: --connbytes-dir original --connbytes-mode packets -j RETURN',
            tc: `=== TRAFFIC CONTROL (tc HTB) ===\nGiao diện: ${mockState.active_iface}\nqdisc htb 1: root default 10\nclass htb 1:10 rate ${mockState.config.DOWNLOAD_KBPS}Kbit\nclass htb 1:101 rate 1024Kbit (9c:b6:d0:77:88:99)`,
            dnsmasq: `=== ADBLOCK DNSMASQ (:5354) ===\nBinary      : /system/bin/dnsmasq\nPrivate DNS : ${mockState.private_dns_mode}\nTrạng thái  : ${mockState.dnsmasq_running ? 'ĐANG CHẠY' : 'KHÔNG CHẠY'}\nUpstream    : ${mockState.config.UPSTREAM_DNS}`,
            battery: `=== PIN, NHIỆT ĐỘ & TẦN SỐ QUÉT (COLOROS 15) ===\nPin: ${mockState.battery.capacity}% | Nhiệt: ${mockState.battery.temp_c}°C | Cấp Thermal: ${mockState.battery.thermal_level}\npeak_refresh_rate : null (giữ 120Hz/LTPO)\nmin_refresh_rate  : null (giữ 120Hz/LTPO)`,
          };
          resolve({ errno: 0, stdout: samples[sec] || samples.summary, stderr: '' });
          return;
        }
        if (subCmd === 'clear') {
          mockState.rules_active = false;
          mockState.dnsmasq_running = false;
          mockState.adblock_local_active = false;
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã gỡ toàn bộ quy tắc mạng & AdBlock.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'stop-daemon') {
          mockState.daemon_running = false;
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã dừng Daemon H&B.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'restart-daemon') {
          mockState.daemon_running = true;
          mockState.daemon_mode = 'event_driven';
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã khởi động lại Daemon H&B (event_driven).`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'refresh-caps') {
          mockState.daemon_mode = 'event_driven';
          mockState.capabilities.device_config = 1;
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã quét lại tính năng kernel.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (subCmd === 'reset-config') {
          mockState.config.ENABLED = 1;
          mockState.config.DOWNLOAD_KBPS = 5000;
          mockState.config.UPLOAD_KBPS = 2000;
          mockState.config.BAT_MAX_TEMP_C = 38;
          mockState.config.POLL_INTERVAL = 10;
          syncMockClientFlags();
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã đặt lại cấu hình mặc định H&B.`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        if (['apply', 'battery-apply', 'battery-restore', 'thermal-step', 'migrate-legacy'].includes(subCmd)) {
          mockState.daemon_running = true;
          mockState.rules_active = mockState.config.ENABLED === 1;
          syncMockClientFlags();
          mockState.logs.push(`[${new Date().toISOString().slice(0, 19).replace('T', ' ')}] Đã thực thi lệnh từ WebUI: ${subCmd}`);
          resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
          return;
        }
        resolve({ errno: 0, stdout: '{"ok":true}', stderr: '' });
      }, 100);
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
