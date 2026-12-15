#!/usr/bin/env sh
# Automated verification & unit tests for H&B (Hotspot and Battery manager) v2.0.0
set -eu

ROOT_DIR="$(cd "$(dirname "$0")" && pwd)"
MOD_DIR="$ROOT_DIR/module"
TEST_TMP="$(mktemp -d)"
trap 'rm -rf "$TEST_TMP"' EXIT

pass() { printf '[PASS] %s\n' "$1"; }
fail() { printf '[FAIL] %s\n' "$1" >&2; exit 1; }

echo "=== 1. Strict POSIX shell syntax check (dash -n & sh -n) ==="
for f in "$MOD_DIR"/*.sh "$MOD_DIR/bin/"*.sh "$MOD_DIR/system/bin/hguard" "$ROOT_DIR/build.sh"; do
    dash -n "$f" || fail "dash syntax error in $f"
    sh -n "$f" || fail "sh syntax error in $f"
done
pass "All shell scripts are valid POSIX sh (dash & sh)"

echo "=== 2. WebUI JS/HTML validation & zero-60Hz enforcement check ==="
node --check "$MOD_DIR/webroot/ksu.js" || fail "JS syntax error in ksu.js"
node --check "$MOD_DIR/webroot/app.js" || fail "JS syntax error in app.js"
python3 - "$MOD_DIR/webroot/index.html" <<'PYEOF'
import sys
from html.parser import HTMLParser

void_tags = {'area','base','br','col','embed','hr','img','input','link','meta','param','source','track','wbr'}
class Checker(HTMLParser):
    def __init__(self):
        super().__init__()
        self.stack = []
        self.ids = set()
        self.dup_ids = []
    def handle_starttag(self, tag, attrs):
        for k, v in attrs:
            if k == 'id':
                if v in self.ids:
                    self.dup_ids.append(v)
                self.ids.add(v)
        if tag not in void_tags:
            self.stack.append(tag)
    def handle_endtag(self, tag):
        if tag in void_tags:
            return
        if not self.stack or self.stack[-1] != tag:
            raise AssertionError(f"Unbalanced HTML tag </{tag}> (stack={self.stack[-4:]})")
        self.stack.pop()

c = Checker()
with open(sys.argv[1], 'r', encoding='utf-8') as f:
    c.feed(f.read())
assert not c.stack, f"Unclosed HTML tags: {c.stack}"
assert not c.dup_ids, f"Duplicate HTML IDs: {c.dup_ids}"
assert 'inputMaxTemp' in c.ids and 'rangeMaxTemp' in c.ids, "Missing temp numeric+slider controls"
assert 'cfgAdblockLocal' in c.ids and 'adblockDomainList' in c.ids, "Missing 24/7 AdBlock UI"
assert 'cfgHotspotCoolMode' in c.ids, "Missing Hotspot Cool Mode UI"
assert 'navDevicesBadge' in c.ids and 'clientList' in c.ids, "Missing Devices tab controls"
assert 'btnDnsTest' in c.ids and 'inspectBox' in c.ids and 'btnManualMacApply' in c.ids, "Missing no-terminal WebUI diagnostic/device controls"
assert 'rangePollInterval' in c.ids and 'btnRefreshCaps' in c.ids and 'btnSyncAdblock' in c.ids, "Missing system/adblock controls"
assert 'applyingBadge' in c.ids, "Missing non-blocking applying indicator badge"
assert 'cfgBat60Hz' not in c.ids and 'cfgThermal60Hz' not in c.ids, "60Hz controls must be completely removed!"
PYEOF
python3 - "$MOD_DIR/webroot/style.css" <<'PYEOF'
import re, sys
css = open(sys.argv[1], 'r', encoding='utf-8').read()
m = re.search(r'\.save-bar\s*\{([^}]*)\}', css)
assert m, "Missing .save-bar CSS rule"
body = m.group(1)
assert 'opacity: 0' in body, ".save-bar must set opacity: 0 when hidden so it never covers .bottom-nav"
assert 'visibility: hidden' in body, ".save-bar must set visibility: hidden when hidden"
assert 'pointer-events: none' in body, ".save-bar must set pointer-events: none when hidden"
assert 'backdrop-filter' not in css, "backdrop-filter should be avoided on Android WebView for smooth 120Hz scrolling"
PYEOF
! grep -rn "peak_refresh_rate 60" "$MOD_DIR" || fail "Found forbidden 60Hz lock (peak_refresh_rate 60)"
! grep -rn "min_refresh_rate 60" "$MOD_DIR" || fail "Found forbidden 60Hz lock (min_refresh_rate 60)"
! grep -rn "BAT_REFRESH_60HZ" "$MOD_DIR" || fail "Found legacy BAT_REFRESH_60HZ reference"
! grep -rn "BAT_THERMAL_60HZ" "$MOD_DIR" || fail "Found legacy BAT_THERMAL_60HZ reference"
pass "WebUI JS/HTML/CSS valid, save-bar non-overlapping & 100% free of 60Hz locks"

echo "=== 3. Unit tests: temp parsing (35-45C, 0.5C step), proportional scaling, aliases & sanitizers ==="
export HSG_DATA_DIR="$TEST_TMP/data"
export HSG_HOSTS_FILE="$TEST_TMP/hosts"
export HSG_BAT_DIR="$TEST_TMP/bat"
export HSG_SKIP_PROP_UPDATE=1
export MODDIR="$MOD_DIR"

mkdir -p "$HSG_DATA_DIR" "$HSG_BAT_DIR"
cat > "$HSG_HOSTS_FILE" <<'EOF'
127.0.0.1 localhost
0.0.0.0 doubleclick.net
0.0.0.0 pagead2.googlesyndication.com
127.0.0.1 ads.example.com
EOF

printf '82\n' > "$HSG_BAT_DIR/capacity"
printf '325\n' > "$HSG_BAT_DIR/temp"
printf -- '-240000\n' > "$HSG_BAT_DIR/current_now"
printf '3950000\n' > "$HSG_BAT_DIR/voltage_now"
printf 'Charging\n' > "$HSG_BAT_DIR/status"

# shellcheck source=module/bin/common.sh
. "$MOD_DIR/bin/common.sh"

# Temperature parse & strict clamping (35–45°C, 0.5°C step)
parse_max_temp "34"
[ "$BAT_MAX_TEMP_C" = "35" ] && [ "$BAT_MAX_TEMP_T" = "350" ] || fail "34 should clamp to 35 (got $BAT_MAX_TEMP_C/$BAT_MAX_TEMP_T)"
parse_max_temp "38.5"
[ "$BAT_MAX_TEMP_C" = "38.5" ] && [ "$BAT_MAX_TEMP_T" = "385" ] || fail "38.5 parse failed (got $BAT_MAX_TEMP_C/$BAT_MAX_TEMP_T)"
parse_max_temp "45.5"
[ "$BAT_MAX_TEMP_C" = "45" ] && [ "$BAT_MAX_TEMP_T" = "450" ] || fail "45.5 should clamp to 45 (got $BAT_MAX_TEMP_C/$BAT_MAX_TEMP_T)"
parse_max_temp "99"
[ "$BAT_MAX_TEMP_C" = "45" ] && [ "$BAT_MAX_TEMP_T" = "450" ] || fail "99 should clamp to 45"
parse_max_temp "bad_val"
[ "$BAT_MAX_TEMP_C" = "38" ] && [ "$BAT_MAX_TEMP_T" = "380" ] || fail "invalid temp should fallback to 38"

# Proportional scaling check at 35°C, 38°C, 45°C & Hotspot+Charging -1.0°C shift
compute_thermal_thresholds 380 0
[ "$TH_L1_ON" = "355" ] && [ "$TH_L2_ON" = "365" ] && [ "$TH_L3_ON" = "375" ] && [ "$TH_L4_ON" = "392" ] || fail "38C thresholds wrong: $TH_L1_ON/$TH_L2_ON/$TH_L3_ON/$TH_L4_ON"
compute_thermal_thresholds 380 1
[ "$TH_EFF_T" = "370" ] && [ "$TH_L3_ON" = "365" ] || fail "Hotspot+Charging -1C shift failed: eff=$TH_EFF_T l3=$TH_L3_ON"
compute_thermal_thresholds 450 0
[ "$TH_L1_ON" = "420" ] && [ "$TH_L3_ON" = "444" ] && [ "$TH_L4_ON" = "464" ] || fail "45C scaled thresholds wrong: $TH_L1_ON/$TH_L3_ON/$TH_L4_ON"
compute_thermal_thresholds 350 0
[ "$TH_L1_ON" = "327" ] && [ "$TH_L3_ON" = "345" ] && [ "$TH_L4_ON" = "361" ] || fail "35C scaled thresholds wrong: $TH_L1_ON/$TH_L3_ON/$TH_L4_ON"

# Device Alias persistence (UTF-8 Vietnamese)
set_client_alias "AA:BB:CC:11:22:33" "iPad của tôi"
got_alias="$(get_client_alias "aa:bb:cc:11:22:33")"
[ "$got_alias" = "iPad của tôi" ] || fail "Alias roundtrip failed: $got_alias"
clear_client_alias "aa:bb:cc:11:22:33"
! get_client_alias "aa:bb:cc:11:22:33" >/dev/null 2>&1 || fail "Alias clear failed"

hex_yt="$(domain_to_dns_hex "googlevideo.com")"
[ "$hex_yt" = "|0b|googlevideo|03|com|00|" ] || fail "Expected |0b|googlevideo|03|com|00|, got $hex_yt"
hcnt="$(count_hosts_entries)"
[ "$hcnt" = "3" ] || fail "Expected 3 hosts entries, got $hcnt"
base_cnt="$(count_base_adblock_entries)"
[ "$base_cnt" -ge 120 ] || fail "Expected >=120 built-in adblock entries, got $base_cnt"

cat > "$HSG_DATA_DIR/config.conf" <<'EOF'
ENABLED=1
SPEED_LIMIT_SCOPE=invalid_scope
DOWNLOAD_KBPS=3000;rm -rf /
CUSTOM_DOMAINS=Vimeo.COM; $(id), dailymotion.com
ADBLOCK_CUSTOM_DOMAINS=https://Ads.Test.VN/path, tracker.example.com
UPSTREAM_DNS=999.1.1.1, 1.1.1.1;rm -rf /, 9.9.9.9
BLOCKED_MACS=AA:BB:CC:DD:EE:FF;touch /tmp/pwn
CLIENT_LIMITS=9C:B6:D0:77:88:99|1024|512,bad|10|20,9c:b6:d0:77:88:99|2048|768;rm -rf /
BAT_PROFILE=invalid
BAT_CHARGE_LIMIT_PCT=120
BAT_MAX_TEMP_C=38.5
BAT_THERMAL_KEEP_CHARGING=1
BAT_SCREEN_OFF_SLEEP=1
BAT_ALWAYS_BATTERY_SAVER=1
BAT_REFRESH_60HZ=1
BAT_THERMAL_60HZ=1
EOF
load_config
[ "$SPEED_LIMIT_SCOPE" = "per_device" ] || fail "Invalid scope fallback failed"
[ "$DOWNLOAD_KBPS" = "5000" ] || fail "Sanitizer failed for DOWNLOAD_KBPS"
[ "$CUSTOM_DOMAINS" = "vimeo.com,dailymotion.com" ] || fail "Sanitizer failed for CUSTOM_DOMAINS"
[ "$ADBLOCK_CUSTOM_DOMAINS" = "ads.test.vn,tracker.example.com" ] || fail "Sanitizer failed for ADBLOCK_CUSTOM_DOMAINS: $ADBLOCK_CUSTOM_DOMAINS"
[ "$UPSTREAM_DNS" = "1.1.1.1,9.9.9.9" ] || fail "Sanitizer failed for UPSTREAM_DNS"
[ "$CLIENT_LIMITS" = "9c:b6:d0:77:88:99|2048|768" ] || fail "Sanitizer failed for CLIENT_LIMITS"
[ "$BAT_PROFILE" = "extreme" ] || fail "BAT_PROFILE fallback failed"
[ "$BAT_CHARGE_LIMIT_PCT" = "95" ] || fail "BAT_CHARGE_LIMIT_PCT clamp failed"
[ "$BAT_MAX_TEMP_C" = "38.5" ] && [ "$BAT_MAX_TEMP_T" = "385" ] || fail "BAT_MAX_TEMP_C 38.5 parse failed"
pass "Temp parser/scaling, aliases, sanitizers & built-in adlist ($base_cnt domains) verified"

echo "=== 4. ColorOS 15 Battery, Hotspot Cool Mode & 4-Stage Thermal Guard (Zero 60Hz) tests ==="
cp "$MOD_DIR/bin/default.conf" "$HSG_DATA_DIR/config.conf"
save_config_kv "BAT_CHARGE_LIMIT_ENABLED" "1"
save_config_kv "BAT_CHARGE_LIMIT_PCT" "80"
save_config_kv "BAT_ALWAYS_BATTERY_SAVER" "1"
save_config_kv "BAT_MAX_TEMP_C" "38.5"

MOCK_CHG="/sys/class/oplus_chg/battery/mmi_charging_enable"
MOCK_COOL="/sys/class/oplus_chg/battery/cool_down"
MOCK_CURR="/sys/class/power_supply/battery/constant_charge_current_max"

BAT_APPLY_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" apply)"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global device_idle_constants inactive_to=30000" || fail "Missing device_idle_constants"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "cmd device_config put device_idle inactive_to 30000" || fail "Missing Android 15 device_config Doze"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "cmd power set-mode 1" || fail "Missing Android 15 cmd power set-mode 1"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "dumpsys deviceidle unforce" || fail "Missing legacy unforce migration"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings delete system peak_refresh_rate" || fail "Missing legacy 60Hz cleanup"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing charge limit pause at 82% >= 80%"

# Screen-off sleep MUST NOT call force-idle (prevents ColorOS 15 notification delay!)
printf 'Discharging\n' > "$HSG_BAT_DIR/status"
SCR_OFF="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" screen-off)"
printf '%s\n' "$SCR_OFF" | grep -q "write 25 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing screen-off uclamp 25"
! printf '%s\n' "$SCR_OFF" | grep -q "force-idle" || fail "Screen-off sleep must NOT call dumpsys deviceidle force-idle!"
printf 'Charging\n' > "$HSG_BAT_DIR/status"

# Test Hotspot Cool Mode + Charging (-1.0°C shift: 38.5 -> effective 37.5°C -> L3_on = 37.0°C!)
HS_ON_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" hotspot-on)"
printf '%s\n' "$HS_ON_OUT" | grep -q "write 8 -> /dev/cpuctl/background/cpu.uclamp.max" || fail "Missing Hotspot Cool Mode background uclamp=8"
printf '372\n' > "$HSG_BAT_DIR/temp"
TH_HS_L3="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_HS_L3" | grep -q "write 6 -> $MOCK_COOL" || fail "Missing -1C shifted Thermal L3 at 37.2C (effective target 37.5C)"
! printf '%s\n' "$TH_HS_L3" | grep -q "write 0 -> $MOCK_CHG" || fail "L3 must keep charging when BAT_THERMAL_KEEP_CHARGING=1"
! printf '%s\n' "$TH_HS_L3" | grep -q "peak_refresh_rate 60" || fail "L3 must NEVER lock 60Hz!"

# Emergency Level 4 (39.0°C >= 38.7°C for eff 37.5°C)
printf '390\n' > "$HSG_BAT_DIR/temp"
TH_L4="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L4" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing Thermal L4 emergency charge pause"
! printf '%s\n' "$TH_L4" | grep -q "peak_refresh_rate 60" || fail "L4 must NEVER lock 60Hz!"

BAT_RESTORE_OUT="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/battery.sh" restore)"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "cmd device_config delete device_idle inactive_to" || fail "Missing device_config Doze restore"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "cmd power set-mode 0" || fail "Missing cmd power set-mode 0 restore"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "write max -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing uclamp restore"
pass "ColorOS 15 battery engine, Hotspot Cool Mode & proportional Thermal Guard (0% 60Hz) verified"

echo "=== 5. Dry-run verification: 24/7 Local AdBlock, Custom Domains, Fast-Path & Instant tc Update ==="
cp "$MOD_DIR/bin/default.conf" "$HSG_DATA_DIR/config.conf"
save_config_kv "CLIENT_LIMITS" "9c:b6:d0:77:88:99|1024|512"
save_config_kv "WHITELIST_MACS" "dc:a6:32:44:55:66"
save_config_kv "ADBLOCK_CUSTOM_DOMAINS" "ads.blocked.vn"
MOCK_CLIENTS="192.168.43.102 a4:c3:f0:11:22:33
192.168.43.118 dc:a6:32:44:55:66
192.168.43.145 9c:b6:d0:77:88:99"

DRY_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_PRIVATE_DNS=opportunistic HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" sh "$MOD_DIR/bin/engine.sh" apply)"
printf '%s\n' "$DRY_OUT" | grep -q -- "dnsmasq -k -u root -g net_raw -C " || fail "Missing dnsmasq -u root -g net_raw"
printf '%s\n' "$DRY_OUT" | grep -q -- "iptables -w -t nat -A HSG_LOCAL_DNS -m owner --uid-owner 0 --gid-owner 3004 -j RETURN" || fail "Missing mandatory dnsmasq owner exclusion (DNS loop guard)!"
printf '%s\n' "$DRY_OUT" | grep -q -- "iptables -w -t nat -A HSG_LOCAL_DNS -p udp --dport 53 -j REDIRECT --to-ports 5354" || fail "Missing local 24/7 OUTPUT DNS redirect"
printf '%s\n' "$DRY_OUT" | grep -q -- "iptables -w -t filter -A HSG_DNSP -p udp --dport 5354 -j DROP" || fail "Missing dnsmasq port 5354 external guard"
printf '%s\n' "$DRY_OUT" | grep -q -- "-A HSG_FWD_IN -m conntrack --ctstate ESTABLISHED,RELATED -m connbytes --connbytes 6: --connbytes-dir original --connbytes-mode packets -j RETURN" || fail "Missing Fast-Path ESTABLISHED rule in HSG_FWD_IN"
printf '%s\n' "$DRY_OUT" | grep -q -- "classid 1:101 htb rate 1024kbit ceil 1024kbit" || fail "Missing per-device HTB class 1:101"

# Verify dnsmasq.conf contains built-in base list, system hosts & custom domain IPv4+IPv6
grep -q "addn-hosts=.*adblock_base.conf" "$HSG_DATA_DIR/dnsmasq.conf" || fail "Missing adblock_base.conf in dnsmasq.conf"
grep -q "addn-hosts=$HSG_HOSTS_FILE" "$HSG_DATA_DIR/dnsmasq.conf" || fail "Missing /system/etc/hosts in dnsmasq.conf"
grep -q "address=/ads.blocked.vn/0.0.0.0" "$HSG_DATA_DIR/dnsmasq.conf" || fail "Missing custom domain IPv4 block in dnsmasq.conf"
grep -q "address=/ads.blocked.vn/::" "$HSG_DATA_DIR/dnsmasq.conf" || fail "Missing custom domain IPv6 block in dnsmasq.conf"

# Verify instant per-device tc class change (without rebuilding root qdisc!)
save_config_kv "CLIENT_LIMITS" "9c:b6:d0:77:88:99|2048|512"
INSTANT_OUT="$(HSG_DRY_RUN=1 HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/engine.sh" client-update 9c:b6:d0:77:88:99)"
printf '%s\n' "$INSTANT_OUT" | grep -q -- "tc class change dev ap0 parent 1:1 classid 1:101 htb rate 2048kbit ceil 2048kbit" || fail "Missing instant tc class change: $INSTANT_OUT"
! printf '%s\n' "$INSTANT_OUT" | grep -q -- "tc qdisc del" || fail "client-update should NOT delete root qdisc!"

# Verify Private DNS strict mode skips local OUTPUT redirect safely
STRICT_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_PRIVATE_DNS=hostname HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" sh "$MOD_DIR/bin/engine.sh" sync-adblock)"
! printf '%s\n' "$STRICT_OUT" | grep -q -- "-t nat -A HSG_LOCAL_DNS" || fail "Strict Private DNS mode must skip local NAT OUTPUT redirect!"
pass "24/7 Local AdBlock, Private DNS guard, Fast-Path & instant tc class change verified"

echo "=== 6. CLI JSON API v2.0.4 tests (aliases, adblock-domain, async apply & status) ==="
B64_ALIAS="$(printf 'Laptop làm việc' | base64 | tr -d '\n')"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" alias set dc:a6:32:44:55:66 "$B64_ALIAS" >/dev/null
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" adblock-domain add promo.badsite.com >/dev/null
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" adblock-domain toggle promo.badsite.com >/dev/null
save_config_kv "BAT_MAX_TEMP_C" "38.5"

# Verify 0-fork json_escape handles normal & special characters accurately
[ "$(json_escape 'simple_value-123')" = "simple_value-123" ] || fail "json_escape fast path failed"
[ "$(json_escape 'a"b\c')" = 'a\"b\\c' ] || fail "json_escape special chars failed: $(json_escape 'a"b\c')"

# Verify save-config returns async JSON cleanly
B64_CFG="$(printf 'BAT_MAX_TEMP_C=38.5\nPOLL_INTERVAL=12\n' | base64 | tr -d '\n')"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" save-config "$B64_CFG" | grep -q '"async":true' || fail "save-config should return async:true"

printf '325\n' > "$HSG_BAT_DIR/temp"
STATUS_JSON="$(HSG_MOCK_PRIVATE_DNS=opportunistic HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" status)"
printf '%s' "$STATUS_JSON" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert d['version'] == '2.0.4', d['version']
assert d['brand'] == 'H&B', d['brand']
assert 'applying' in d and isinstance(d['applying'], bool), d
assert d['base_adblock_count'] >= 120
assert d['private_dns_mode'] == 'opportunistic'
assert d['private_dns_strict'] is False
assert d['aliases'].get('dc:a6:32:44:55:66') == 'Laptop làm việc', d['aliases']
macbook = [c for c in d['clients'] if c['mac'] == 'dc:a6:32:44:55:66'][0]
assert macbook['alias'] == 'Laptop làm việc'
assert d['config']['BAT_MAX_TEMP_C'] == 38.5
assert d['config']['POLL_INTERVAL'] == 12
assert d['config']['ADBLOCK_LOCAL_ENABLED'] == 1
assert d['config']['HOTSPOT_COOL_MODE'] == 1
assert 'promo.badsite.com' in d['config']['ADBLOCK_CUSTOM_DISABLED']
assert 'BAT_REFRESH_60HZ' not in d['config']
assert 'BAT_THERMAL_60HZ' not in d['config']
assert d['battery']['capacity'] == 82
assert d['battery']['temp_c'] == 32.5
assert d['battery']['current_ma'] == -240
assert d['battery']['voltage_mv'] == 3950
" || fail "Invalid v2.0.4 status JSON: $STATUS_JSON"

# Test new no-terminal CLI endpoints (dns-test, inspect, sync-adblock, set-private-dns, refresh-caps, thermal-step, migrate-legacy)
DNS_TEST_JSON="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" sh "$MOD_DIR/bin/cli.sh" dns-test doubleclick.net)"
printf '%s' "$DNS_TEST_JSON" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert d['ok'] is True
assert d['domain'] == 'doubleclick.net'
assert d['in_list'] is True
assert d['blocked_live'] is True
assert d['resolved'] == '0.0.0.0'
" || fail "Invalid dns-test JSON: $DNS_TEST_JSON"

INSPECT_OUT="$(HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" inspect summary)"
printf '%s\n' "$INSPECT_OUT" | grep -q "TỔNG HỢP HỆ THỐNG" || fail "inspect summary failed"
INSPECT_BAT="$(HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" inspect battery)"
printf '%s\n' "$INSPECT_BAT" | grep -q "PIN, NHIỆT ĐỘ" || fail "inspect battery failed"

HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" sync-adblock | grep -q '"ok":true' || fail "sync-adblock failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" set-private-dns opportunistic | grep -q '"ok":true' || fail "set-private-dns failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" refresh-caps | grep -q '"ok":true' || fail "refresh-caps failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" thermal-step | grep -q '"ok":true' || fail "thermal-step failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" migrate-legacy | grep -q '"ok":true' || fail "migrate-legacy failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" stop-daemon | grep -q '"ok":true' || fail "stop-daemon failed"
HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/cli.sh" reset-config | grep -q '"ok":true' || fail "reset-config failed"

if command -v ip >/dev/null 2>&1; then
    HSG_NO_CAPS_CACHE=1 check_capabilities
    [ "$CAP_IP_MONITOR" = "1" ] || fail "CAP_IP_MONITOR should be 1 when ip monitor is available (got $CAP_IP_MONITOR)"
fi

# Regression test: daemon.sh MUST survive SIGUSR1 (EINTR on FIFO read) and ignore SIGHUP/SIGPIPE
grep -q "trap '' HUP PIPE" "$MOD_DIR/bin/daemon.sh" || fail "daemon.sh missing HUP/PIPE ignore trap"
! grep -q "while IFS= read -r ev_msg <&3; do" "$MOD_DIR/bin/daemon.sh" || fail "daemon.sh still has EINTR-vulnerable while read loop!"
SIG_FIFO="$HSG_DATA_DIR/sig_test.fifo"
SIG_OUT="$HSG_DATA_DIR/sig_test.out"
mkfifo "$SIG_FIFO"
sh -c '
    STOP_DAEMON=0
    exec 3<>"$1"
    trap "" HUP PIPE
    trap "STOP_DAEMON=1; printf \"STOP\n\" >&3 2>/dev/null || true" INT TERM
    trap "printf \"RELOAD\n\" >&3 2>/dev/null || true" USR1
    cnt=0
    while [ "$STOP_DAEMON" = "0" ]; do
        ev=""
        if ! IFS= read -r ev <&3; then
            [ "$STOP_DAEMON" = "1" ] && break
            continue
        fi
        [ "$STOP_DAEMON" = "1" ] && break
        case "$ev" in
            STOP*) break ;;
            RELOAD*) cnt=$((cnt + 1)) ;;
        esac
    done
    printf "%s\n" "$cnt" > "$2"
' _ "$SIG_FIFO" "$SIG_OUT" &
SIG_PID="$!"
sleep 0.2
kill -USR1 "$SIG_PID" 2>/dev/null || true
sleep 0.2
kill -0 "$SIG_PID" 2>/dev/null || fail "Daemon FIFO loop died on first SIGUSR1 (EINTR bug)!"
kill -USR1 "$SIG_PID" 2>/dev/null || true
sleep 0.2
kill -0 "$SIG_PID" 2>/dev/null || fail "Daemon FIFO loop died on second SIGUSR1 (EINTR bug)!"
kill -TERM "$SIG_PID" 2>/dev/null || true
wait "$SIG_PID" 2>/dev/null || true
SIG_CNT="$(cat "$SIG_OUT" 2>/dev/null || echo 0)"
[ "$SIG_CNT" = "2" ] || fail "Expected 2 RELOAD events processed across SIGUSR1, got: $SIG_CNT"

# Regression test 2: stale recycled PID in daemon.pid must NEVER block boot auto-start, and boot_start_services must launch daemon cleanly even with ASH_STANDALONE=1
printf '%s\n' "$$" > "$HSG_DATA_DIR/daemon.pid"
if is_daemon_pid_alive "$$"; then
    fail "is_daemon_pid_alive falsely matched non-daemon PID $$!"
fi
if is_daemon_running; then
    fail "is_daemon_running falsely matched stale recycled PID $$!"
fi
HSG_DRY_RUN=0 HSG_SKIP_PROP_UPDATE=1 HSG_DATA_DIR="$HSG_DATA_DIR" ASH_STANDALONE=1 MODDIR="$MOD_DIR" start_daemon_detached || fail "start_daemon_detached failed to launch daemon.sh!"
is_daemon_running || fail "Daemon not alive after start_daemon_detached!"
TEST_DPID="$(cat "$HSG_DATA_DIR/daemon.pid" 2>/dev/null || true)"
[ -n "$TEST_DPID" ] && [ "$TEST_DPID" != "$$" ] || fail "Invalid started daemon PID: $TEST_DPID"
kill -TERM "$TEST_DPID" 2>/dev/null || true
sleep 0.3
if is_daemon_pid_alive "$TEST_DPID"; then
    kill -9 "$TEST_DPID" 2>/dev/null || true
    fail "Started daemon did not exit cleanly on SIGTERM!"
fi

pass "cli.sh v2.0.4 JSON API, async worker, 0-fork battery telemetry, CAP_IP_MONITOR, SIGUSR1 survival & boot auto-start verified"

echo "=== 7. Build & verify flashable KernelSU H&B v2.0.4 ZIP ==="
sh "$ROOT_DIR/build.sh"
ZIP_FILE="$ROOT_DIR/dist/HnB-KSU-v2.0.4.zip"
[ -f "$ZIP_FILE" ] || fail "ZIP file not generated: $ZIP_FILE"
unzip -t "$ZIP_FILE" >/dev/null || fail "ZIP integrity check failed"
ZIP_LIST="$(unzip -Z1 "$ZIP_FILE")"
for req in module.prop customize.sh service.sh boot-completed.sh action.sh uninstall.sh system/bin/hguard bin/common.sh bin/engine.sh bin/battery.sh bin/daemon.sh bin/cli.sh bin/default.conf bin/adblock_base.conf webroot/index.html webroot/style.css webroot/app.js webroot/ksu.js; do
    printf '%s\n' "$ZIP_LIST" | grep -qx "$req" || fail "Missing required entry in ZIP: $req"
done
! grep -rn "$(printf '\r')" "$MOD_DIR" || fail "Found CRLF line endings in module files"
pass "Flashable KernelSU H&B v2.0.4 ZIP archive structure, integrity & LF line endings verified!"

echo ""
echo "ALL H&B v2.0.4 TESTS PASSED SUCCESSFULLY!"
