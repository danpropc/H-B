#!/usr/bin/env sh
# Automated verification & unit tests for Hotspot Guard v1.6.0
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
pass "All shell scripts (including battery.sh, daemon.sh & hguard) are valid POSIX sh"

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
BAT_THERMAL_KEEP_CHARGING=1
BAT_SCREEN_OFF_SLEEP=1
BAT_ALWAYS_BATTERY_SAVER=1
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
[ "$BAT_THERMAL_KEEP_CHARGING" = "1" ] || fail "BAT_THERMAL_KEEP_CHARGING parse failed"
[ "$BAT_SCREEN_OFF_SLEEP" = "1" ] || fail "BAT_SCREEN_OFF_SLEEP parse failed"
[ "$BAT_ALWAYS_BATTERY_SAVER" = "1" ] || fail "BAT_ALWAYS_BATTERY_SAVER parse failed"
pass "Config parser, sanitizers, DNS hex & hosts cache verified"

echo "=== 4. 24/7 Extreme Battery & 4-Stage Continuous Cool-Charge (<38C) tests ==="
cp "$MOD_DIR/bin/default.conf" "$HSG_DATA_DIR/config.conf"
save_config_kv "BAT_CHARGE_LIMIT_ENABLED" "1"
save_config_kv "BAT_CHARGE_LIMIT_PCT" "80"
save_config_kv "BAT_ALWAYS_BATTERY_SAVER" "1"

MOCK_CHG="/sys/class/oplus_chg/battery/mmi_charging_enable"
MOCK_COOL="/sys/class/oplus_chg/battery/cool_down"
MOCK_CURR="/sys/class/power_supply/battery/constant_charge_current_max"

BAT_APPLY_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" apply)"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global device_idle_constants inactive_to=30000" || fail "Missing Aggressive Doze setting"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 55 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing extreme top-app uclamp"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "gpu cap 80%" || fail "Missing extreme 24/7 GPU 80% ceiling"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global cached_apps_freezer enabled" || fail "Missing Android App Freezer"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "settings put global low_power_sticky 1" || fail "Missing 24/7 Always Battery Saver"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "am set-standby-bucket com.ss.android.ugc.trill restricted" || fail "Missing standby bucket restriction"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "dumpsys deviceidle whitelist -com.google.android.gms" || fail "Missing GMS Doze whitelist removal"
printf '%s\n' "$BAT_APPLY_OUT" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing charge limit pause at 82% >= 80%"

# Test hysteresis resume at 76% <= 77%
printf '76\n' > "$HSG_BAT_DIR/capacity"
BAT_RESUME_OUT="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" check-charge)"
printf '%s\n' "$BAT_RESUME_OUT" | grep -q "write 1 -> $MOCK_CHG" || fail "Missing charge limit resume at 76%"

# Test Screen-Off Ultra Sleep 24/7 (discharging)
printf 'Discharging\n' > "$HSG_BAT_DIR/status"
SCR_OFF="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" screen-off)"
printf '%s\n' "$SCR_OFF" | grep -q "write 25 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing screen-off ultra sleep uclamp 25"
printf '%s\n' "$SCR_OFF" | grep -q "dumpsys deviceidle force-idle" || fail "Missing screen-off force-idle"
SCR_ON="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" screen-on)"
printf '%s\n' "$SCR_ON" | grep -q "write 55 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing screen-on uclamp restore"
printf 'Charging\n' > "$HSG_BAT_DIR/status"

# Test 4-Stage Continuous Cool-Charge Thermal Guard (target = 38°C)
# Level 1 (35.8°C >= 35.5°C): cool_down=2, current=2A, uclamp=52, gpu=75%
printf '358\n' > "$HSG_BAT_DIR/temp"
TH_L1="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L1" | grep -q "write 2 -> $MOCK_COOL" || fail "Missing Thermal L1 cool_down=2"
printf '%s\n' "$TH_L1" | grep -q "write 2000000 -> $MOCK_CURR" || fail "Missing Thermal L1 2A limit"
printf '%s\n' "$TH_L1" | grep -q "write 52 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal L1 uclamp 52"
printf '%s\n' "$TH_L1" | grep -q "gpu cap 75%" || fail "Missing Thermal L1 GPU 75%"

# Level 2 (36.8°C >= 36.5°C): cool_down=4, current=1.2A, uclamp=44, gpu=60%
printf '368\n' > "$HSG_BAT_DIR/temp"
TH_L2="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L2" | grep -q "write 4 -> $MOCK_COOL" || fail "Missing Thermal L2 cool_down=4"
printf '%s\n' "$TH_L2" | grep -q "write 1200000 -> $MOCK_CURR" || fail "Missing Thermal L2 1.2A limit"
printf '%s\n' "$TH_L2" | grep -q "write 44 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal L2 uclamp 44"
printf '%s\n' "$TH_L2" | grep -q "gpu cap 60%" || fail "Missing Thermal L2 GPU 60%"

# Level 3 (37.8°C >= 37.5°C — KEEP CHARGING AT TRICKLE ~600mA, DO NOT PAUSE CHARGING!)
printf '378\n' > "$HSG_BAT_DIR/temp"
TH_L3="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L3" | grep -q "write 6 -> $MOCK_COOL" || fail "Missing Thermal L3 cool_down=6"
printf '%s\n' "$TH_L3" | grep -q "write 600000 -> $MOCK_CURR" || fail "Missing Thermal L3 600mA trickle limit"
! printf '%s\n' "$TH_L3" | grep -q "write 0 -> $MOCK_CHG" || fail "Thermal L3 must NOT cut off charging when BAT_THERMAL_KEEP_CHARGING=1"
printf '%s\n' "$TH_L3" | grep -q "write 34 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal L3 uclamp 34"
printf '%s\n' "$TH_L3" | grep -q "gpu cap 48%" || fail "Missing Thermal L3 GPU 48%"
printf '%s\n' "$TH_L3" | grep -q "settings put system peak_refresh_rate 60.0" || fail "Missing Thermal L3 temporary 60Hz"

# Level 4 Emergency (39.5°C >= 39.2°C): pause charging only at emergency breach
printf '395\n' > "$HSG_BAT_DIR/temp"
TH_L4="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L4" | grep -q "write 0 -> $MOCK_CHG" || fail "Missing Thermal L4 emergency charge pause"
printf '%s\n' "$TH_L4" | grep -q "write 28 -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing Thermal L4 uclamp 28"
printf '%s\n' "$TH_L4" | grep -q "gpu cap 40%" || fail "Missing Thermal L4 GPU 40%"

# Recovery L4 -> L3 (37.6°C <= 37.8°C): immediately RESUME trickle charging!
printf '376\n' > "$HSG_BAT_DIR/temp"
TH_REC="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_REC" | grep -q "write 1 -> $MOCK_CHG" || fail "Missing automatic charge resume on L4->L3 recovery"
printf '%s\n' "$TH_REC" | grep -q "write 6 -> $MOCK_COOL" || fail "Missing cool_down=6 on L4->L3 recovery"

# Cooldown to Level 0 (34.5°C <= 34.8°C): restore normal charging, 60Hz, extreme GPU baseline (80%)
printf '345\n' > "$HSG_BAT_DIR/temp"
TH_L0="$(HSG_DRY_RUN=1 HSG_MOCK_CHG_NODE="$MOCK_CHG" HSG_MOCK_COOLDOWN_NODE="$MOCK_COOL" HSG_MOCK_CURR_NODE="$MOCK_CURR" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/battery.sh" thermal-step)"
printf '%s\n' "$TH_L0" | grep -q "write 0 -> $MOCK_COOL" || fail "Missing Thermal L0 cool_down=0 restore"
printf '%s\n' "$TH_L0" | grep -q "settings delete system peak_refresh_rate" || fail "Missing Thermal L0 60Hz restore"

BAT_RESTORE_OUT="$(HSG_DRY_RUN=1 HSG_DATA_DIR="$HSG_DATA_DIR" sh "$MOD_DIR/bin/battery.sh" restore)"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "write max -> /dev/cpuctl/top-app/cpu.uclamp.max" || fail "Missing uclamp restore"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "gpu cap 100%" || fail "Missing GPU 100% restore"
printf '%s\n' "$BAT_RESTORE_OUT" | grep -q "settings delete global cached_apps_freezer" || fail "Missing App Freezer restore"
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
assert b['screen_sleep_active'] is False
assert b['thermal_level'] == 0
" || fail "Invalid battery JSON: $BAT_JSON"
pass "24/7 Extreme Battery & 4-Stage Continuous Cool-Charge (<38C) engine verified"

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

echo "=== 6. CLI JSON API tests (v1.6.0 status with 4-stage Cool-Charge & 24/7 Saver) ==="
STATUS_JSON="$(HSG_FORCE_IFACE=ap0 HSG_MOCK_CLIENTS="$MOCK_CLIENTS" HSG_DATA_DIR="$HSG_DATA_DIR" HSG_HOSTS_FILE="$HSG_HOSTS_FILE" HSG_BAT_DIR="$HSG_BAT_DIR" sh "$MOD_DIR/bin/cli.sh" status)"
printf '%s' "$STATUS_JSON" | python3 -c "
import sys, json
d = json.load(sys.stdin)
assert d['version'] == '1.6.0'
assert 'dnsmasq_err' in d
assert d['battery']['temp_c'] == 32.5
assert d['battery']['thermal_level'] == 0
assert 'screen_sleep_active' in d['battery']
assert d['config']['BAT_OPT_ENABLED'] == 1
assert d['config']['BAT_THERMAL_GUARD'] == 1
assert d['config']['BAT_MAX_TEMP_C'] == 38
assert d['config']['BAT_THERMAL_KEEP_CHARGING'] == 1
assert d['config']['BAT_SCREEN_OFF_SLEEP'] == 1
assert d['config']['BAT_ALWAYS_BATTERY_SAVER'] == 0
" || fail "Invalid v1.6.0 status JSON: $STATUS_JSON"
pass "cli.sh v1.6.0 JSON status with 24/7 Thermal Guard telemetry verified"

echo "=== 7. Build & verify flashable KernelSU v1.6.0 ZIP ==="
sh "$ROOT_DIR/build.sh"
ZIP_FILE="$ROOT_DIR/dist/HotspotGuard-KSU-v1.6.0.zip"
[ -f "$ZIP_FILE" ] || fail "ZIP file not generated"
unzip -t "$ZIP_FILE" >/dev/null || fail "ZIP integrity check failed"
ZIP_LIST="$(unzip -Z1 "$ZIP_FILE")"
for req in module.prop customize.sh service.sh action.sh uninstall.sh system/bin/hguard bin/common.sh bin/engine.sh bin/battery.sh bin/daemon.sh bin/cli.sh bin/default.conf webroot/index.html webroot/style.css webroot/app.js webroot/ksu.js; do
    printf '%s\n' "$ZIP_LIST" | grep -qx "$req" || fail "Missing required entry in ZIP: $req"
done
! grep -rn "$(printf '\r')" "$MOD_DIR" || fail "Found CRLF line endings in module files"
pass "Flashable KernelSU v1.6.0 ZIP archive structure, integrity & LF line endings verified!"

echo ""
echo "ALL v1.6.0 TESTS PASSED SUCCESSFULLY!"
