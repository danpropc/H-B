#!/usr/bin/env sh
# Automated verification & unit tests for Hotspot Guard v1.5.0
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
pass "All shell scripts (including battery.sh & hguard) are valid POSIX sh"

echo "=== 2. JavaScript syntax check (node --check) ==="
node --check "$MOD_DIR/webroot/ksu.js" || fail "JS syntax error in ksu.js"
node --check "$MOD_DIR/webroot/app.js" || fail "JS syntax error in app.js"
pass "All WebUI JavaScript files passed syntax check"

echo "=== 3. Unit tests: zero-fork config parser, DNS hex, hosts cache & sanitizers ==="
export HSG_DATA_DIR="$TEST_TMP/data"
export HSG_HOSTS_FILE="$TEST_TMP/hosts"
export HSG_BAT_DIR="$TEST_TMP/bat"
export HSG_SKIP_PROP_UPDATE=1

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

hex_yt="$(domain_to_dns_hex "googlevideo.com")"
[ "$hex_yt" = "|0b|googlevideo|03|com|00|" ] || fail "Expected |0b|googlevideo|03|com|00|, got $hex_yt"
hcnt="$(count_hosts_entries)"
[ "$hcnt" = "3" ] || fail "Expected 3 hosts entries, got $hcnt"

cat > "$HSG_DATA_DIR/config.conf" <<'EOF'
ENABLED=1
SPEED_LIMIT_SCOPE=invalid_scope
DOWNLOAD_KBPS=3000;rm -rf /
CUSTOM_DOMAINS=Vimeo.COM; $(id), dailymotion.com
UPSTREAM_DNS=999.1.1.1, 1.1.1.1;rm -rf /, 9.9.9.9
BLOCKED_MACS=AA:BB:CC:DD:EE:FF;touch /tmp/pwn
CLIENT_LIMITS=9C:B6:D0:77:88:99|1024|512,bad|10|20,9c:b6:d0:77:88:99|2048|768;rm -rf /
BAT_PROFILE=invalid
BAT_CHARGE_LIMIT_PCT=120
BAT_MAX_TEMP_C=99
EOF
load_config
[ "$SPEED_LIMIT_SCOPE" = "per_device" ] || fail "Invalid scope fallback failed"
[ "$DOWNLOAD_KBPS" = "5000" ] || fail "Sanitizer failed for DOWNLOAD_KBPS"
[ "$CUSTOM_DOMAINS" = "vimeo.com,dailymotion.com" ] || fail "Sanitizer failed for CUSTOM_DOMAINS"
[ "$UPSTREAM_DNS" = "1.1.1.1,9.9.9.9" ] || fail "Sanitizer failed for UPSTREAM_DNS"
[ "$CLIENT_LIMITS" = "9c:b6:d0:77:88:99|2048|768" ] || fail "Sanitizer failed for CLIENT_LIMITS"
[ "$BAT_PROFILE" = "extreme" ] || fail "BAT_PROFILE fallback failed: $BAT_PROFILE"
[ "$BAT_CHARGE_LIMIT_PCT" = "95" ] || fail "BAT_CHARGE_LIMIT_PCT clamp failed: $BAT_CHARGE_LIMIT_PCT"
[ "$BAT_MAX_TEMP_C" = "44" ] || fail "BAT_MAX_TEMP_C clamp failed: $BAT_MAX_TEMP_C"
pass "Config parser, sanitizers, DNS hex & hosts cache verified"

echo "=== 4. Battery & 3-Stage Thermal Guard (<38C) Engine tests ==="
cp "$MOD_DIR/bin/default.conf" "$HSG_DATA_DIR/config.conf"
save_config_kv "BAT_CHARGE_LIMIT_ENABLED" "1"
save_config_kv "BAT_CHARGE_LIMIT_PCT" "80"

MOCK_CHG="/sys/class/oplus_chg/battery/mmi_charging_enable"
MOCK_COOL="/sys/class/oplus_chg/battery/cool_down"

BAT_APPLY_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" apply)"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global device_idle_constants inactive_to=30000" || fail "Missing Aggressive Doze setting"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 55 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing extreme top-app uclamp"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 15 -> /dev/cpuctl/background/cpu.uclamp.max" || fail "Missing extreme background uclamp"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global wifi_scan_always_enabled 0" || fail "Missing wifi_scan_always_enabled 0"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global mobile_data_always_on 0" || fail "Missing mobile_data_always_on 0"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "am set-standby-bucket com.ss.android.ugc.trill restricted" || fail "Missing standby bucket restriction"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "dumpsys deviceidle whitelist -com.google.android.gms" || fail "Missing GMS Doze whitelist removal"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing charge limit pause at 82% >= 80%"

# Test hysteresis resume at 76% <= 77%
printf '76\n' > "$HSG_BAT_DIR/capacity"
BAT_RESUME_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" check-charge)"
printf '%s\n' "$BAT_RESUME_OUT" | grep -q "write 1 -> $MOCK_CHG" || fail "Missing charge limit resume at 76%"

# Test Thermal Guard Level 1 (36.8°C >= 36.5°C for 38°C target)
printf '368\n' > "$HSG_BAT_DIR/temp"
TH_L1="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L1" | grep -q "write 4 -> $MOCK_COOL" || fail "Missing Thermal Guard L1 cool_down=4"
printf '%s\n' "$TH_L1" | grep -q "write 50 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal Guard L1 uclamp 50"
printf '%s\n' "$TH_L1" | grep -q "gpu cap 70%" || fail "Missing Thermal Guard L1 GPU cap 70%"

# Test Thermal Guard Level 2 (38.2°C >= 37.7°C for 38°C target)
printf '382\n' > "$HSG_BAT_DIR/temp"
TH_L2="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L2" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing Thermal Guard L2 charging pause"
printf '%s\n' "$TH_L2" | grep -q "write 38 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal Guard L2 uclamp 38"
printf '%s\n' "$TH_L2" | grep -q "gpu cap 55%" || fail "Missing Thermal Guard L2 GPU cap 55%"
printf '%s\n' "$TH_L2" | grep -q "settings put system peak_refresh_rate 60.0" || fail "Missing Thermal Guard L2 temporary 60Hz"

# Test Thermal Guard cooldown to Level 0 (35.0°C <= 35.8°C)
printf '350\n' > "$HSG_BAT_DIR/temp"
TH_L0="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L0" | grep -q "write 1 -> $MOCK_CHG" || fail "Missing Thermal Guard L0 charging resume"
printf '%s\n' "$TH_L0" | grep -q "write 0 -> $MOCK_COOL" || fail "Missing Thermal Guard L0 cool_down reset"
printf '%s\n' "$TH_L0" | grep -q "gpu cap 100%" || fail "Missing Thermal Guard L0 GPU restore"
printf '%s\n' "$TH_L0" | grep -q "settings delete system peak_refresh_rate" || fail "Missing Thermal Guard L0 60Hz restore"

BAT_RESTORE_OUT="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/battery.sh" restore)"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "write max -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing uclamp restore"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "dumpsys deviceidle whitelist +com.google.android.gms" || fail "Missing GMS Doze restore"

printf '325\n' > "$HSG_BAT_DIR/temp"
BAT_JSON="$(HSG_BAT_DIR="$HSG_BAT_DIR" HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/battery.sh" stats)"
printf '%s' "$BAT_JSON" | python3 -c "
import sys, json
b = json.load(sys.stdin)
assert b['capacity'] == 76
assert b['temp_c'] == 32.5
assert b['current_ma'] == -240
assert b['voltage_mv'] == 3950
assert b['status'] == 'Charging'
assert b['charge_ctrl_supported'] is True
assert b['charge_throttle_supported'] is True
assert b['thermal_level'] == 0
" || fail "Invalid battery JSON: $BAT_JSON"
pass "Extreme Battery & 3-Stage Thermal Guard (<38C) engine verified"

echo "=== 5. Dry-run verification: Connbytes DPI + Per-Device HTB + AdBlock dnsmasq + IPv6 DNS Guard ==="
cp "$MOD_DIR/bin/default.conf" "$HSG_DATA_DIR/config.conf"
save_config_kv "CLIENT_LIMITS" "9c:b6:d0:77:88:99|1024|512"
save_config_kv "WHITELIST_MACS" "dc:a6:32:44:55:66"
MOCK_CLIENTS="192.168.43.102 a4:c3:f0:11:22:33
192.168.43.118 dc:a6:32:44:55:66
192.168.43.145 9c:b6:d0:77:88:99"

DRY_OUT="$(HSG_DRY_RUN=1 HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" sh "$MOD_DIR/bin/engine.sh" apply)"
printf '%s\n' "$DRY_OUT" | grep -q -- "classid 1:101 htb rate 1024kbit ceil 1024kbit" || fail "Missing custom per-device HTB class"
printf '%s\n' "$DRY_OUT" | grep -q -- "-A HSG_FWD_IN -p tcp -m connbytes --connbytes 0:5 --connbytes-dir original --connbytes-mode packets -m length --length 60:1500 -j HSG_DPI" || fail "Missing connbytes DPI jump"
printf '%s\n' "$DRY_OUT" | grep -q -- "dnsmasq -k -u root -C " || fail "Missing detached dnsmasq -k -u root -C invocation"
printf '%s\n' "$DRY_OUT" | grep -q -- "iptables -w -t nat -A HSG_NAT_DNS -p udp --dport 53 -j REDIRECT --to-ports 5354" || fail "Missing AdBlock NAT redirect"
printf '%s\n' "$DRY_OUT" | grep -q -- "ip6tables -w -t filter -A HSG_V6_DNS -p udp --dport 53 -j DROP" || fail "Missing IPv6 DNS block"
pass "Networking engine (per-device HTB, connbytes DPI, AdBlock dnsmasq & IPv6 DNS guard) verified"

echo "=== 6. CLI JSON API tests (v1.5.0 status with Thermal Guard & dnsmasq_err) ==="
STATUS_JSON="$(HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" status)"
printf '%s' "$STATUS_JSON" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert d['version'] == '1.5.0'
assert 'dnsmasq_err' in d
assert d['battery']['temp_c'] == 32.5
assert d['battery']['thermal_level'] == 0
assert d['config']['BAT_OPT_ENABLED'] == 1
assert d['config']['BAT_PROFILE'] == 'extreme'
assert d['config']['BAT_THERMAL_GUARD'] == 1
assert d['config']['BAT_MAX_TEMP_C'] == 38
assert d['config']['BAT_THERMAL_PAUSE_CHARGE'] == 1
assert d['config']['BAT_THERMAL_60HZ'] == 1
" || fail "Invalid v1.5.0 status JSON: $STATUS_JSON"
pass "cli.sh v1.5.0 JSON status with Thermal Guard telemetry verified"

echo "=== 7. Build & verify flashable KernelSU v1.5.0 ZIP ==="
sh "$ROOT_DIR/build.sh"
ZIP_FILE="$ROOT_DIR/dist/HotspotGuard-KSU-v1.5.0.zip"
[ -f "$ZIP_FILE" ] || fail "ZIP file not generated"
unzip -t "$ZIP_FILE" >/dev/null || fail "ZIP integrity check failed"
ZIP_LIST="$(unzip -Z1 "$ZIP_FILE")"
for req in module.prop customize.sh service.sh action.sh uninstall.sh system/bin/hguard bin/common.sh bin/engine.sh bin/battery.sh bin/daemon.sh bin/cli.sh bin/default.conf webroot/index.html webroot/style.css webroot/app.js webroot/ksu.js; do
    printf '%s\n' "$ZIP_LIST" | grep -qx "$req" || fail "Missing required entry in ZIP: $req"
done
! grep -rn "$(printf '\r')" "$MOD_DIR" || fail "Found CRLF line endings in module files"
pass "Flashable KernelSU v1.5.0 ZIP archive structure, integrity & LF line endings verified!"

echo ""
echo "ALL v1.5.0 TESTS PASSED SUCCESSFULLY!"
