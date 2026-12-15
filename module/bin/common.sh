#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - Ultra-Light Common Utilities, Zero-Fork Parser & ColorOS 15 Safe Helpers

DATA_DIR="${HSG_DATA_DIR:-/data/adb/hotspot_guard}"
CONFIG_FILE="$DATA_DIR/config.conf"
ALIASES_FILE="$DATA_DIR/aliases.conf"
LOG_FILE="$DATA_DIR/hotspot_guard.log"
PID_FILE="$DATA_DIR/daemon.pid"
STATE_FILE="$DATA_DIR/state.env"
TC_CLASSES_FILE="$DATA_DIR/tc_classes.map"
RELOAD_FLAG="$DATA_DIR/.reload"
HOTSPOT_ACTIVE_FLAG="$DATA_DIR/.hotspot_active"
LOCAL_DNS_FLAG="$DATA_DIR/.local_dns_active"
OFFLOAD_BACKUP_FILE="$DATA_DIR/offload_orig.val"
OFFLOAD_ACTIVE_FLAG="$DATA_DIR/.offload_disabled"
DNSMASQ_PID_FILE="$DATA_DIR/dnsmasq.pid"
DNSMASQ_CONF_FILE="$DATA_DIR/dnsmasq.conf"
DNSMASQ_ERR_FILE="$DATA_DIR/dnsmasq.err"
DNSMASQ_GID_FILE="$DATA_DIR/dnsmasq.gid"
CAPS_CACHE_FILE="$DATA_DIR/caps.cache"
HOSTS_CACHE_FILE="$DATA_DIR/hosts_count.cache"
PDNS_CACHE_FILE="$DATA_DIR/.pdns.cache"
APPLYING_FLAG="$DATA_DIR/.applying"
APPLY_PENDING_FLAG="$DATA_DIR/.apply_pending"
DNSMASQ_PORT="5354"
HOSTS_FILE="${HSG_HOSTS_FILE:-/system/etc/hosts}"
ADBLOCK_BASE_FILE="${MODDIR:-/data/adb/modules/hotspot_guard}/bin/adblock_base.conf"
LOCK_DIR="$DATA_DIR/.lock"
HSG_VERSION="2.0.4"

export PATH="/data/adb/ksu/bin:/data/adb/ap/bin:/system/bin:/system/xbin:/vendor/bin:$PATH"

# Bit fwmark dành riêng cho H&B (Bit 29 = 0x20000000)
# Tránh hoàn toàn vùng bit 0..25 của Android netd (Fwmark.h)
HSG_FWMARK="0x20000000"
HSG_FWMARK_MASK="0x20000000"

ensure_data_dir() {
    [ -d "$DATA_DIR" ] || mkdir -p "$DATA_DIR" 2>/dev/null
    if [ ! -f "$CONFIG_FILE" ] && [ -n "${MODDIR:-}" ] && [ -f "$MODDIR/bin/default.conf" ]; then
        cp "$MODDIR/bin/default.conf" "$CONFIG_FILE" 2>/dev/null
    fi
}

touch_reload_signal() {
    ensure_data_dir
    printf '%s\n' "$$" > "$RELOAD_FLAG" 2>/dev/null || : > "$RELOAD_FLAG" 2>/dev/null
}

log_msg() {
    ensure_data_dir
    ts="$(date '+%Y-%m-%d %H:%M:%S' 2>/dev/null || echo '0000-00-00 00:00:00')"
    printf '[%s] %s\n' "$ts" "$1" >> "$LOG_FILE" 2>/dev/null
    # Cắt log thưa (chỉ khi file > 24KB) để tránh gọi wc -l liên tục
    if [ -f "$LOG_FILE" ]; then
        fsize="$(wc -c < "$LOG_FILE" 2>/dev/null || echo 0)"
        if [ "$fsize" -gt 24576 ] 2>/dev/null; then
            tail -n 150 "$LOG_FILE" > "${LOG_FILE}.tmp" 2>/dev/null && mv "${LOG_FILE}.tmp" "$LOG_FILE" 2>/dev/null
        fi
    fi
}

acquire_lock() {
    ensure_data_dir
    tries=0
    while ! mkdir "$LOCK_DIR" 2>/dev/null; do
        tries=$((tries + 1))
        if [ "$tries" -gt 20 ]; then
            rm -rf "$LOCK_DIR" 2>/dev/null
            mkdir "$LOCK_DIR" 2>/dev/null || return 1
            break
        fi
        sleep 0.2 2>/dev/null || sleep 1
    done
    return 0
}

release_lock() {
    rmdir "$LOCK_DIR" 2>/dev/null || rm -rf "$LOCK_DIR" 2>/dev/null
}

# Pure-shell (0-fork) chuẩn hóa mức nhiệt độ tối đa (35.0 – 45.0°C, bước 0.5°C)
# Đặt BAT_MAX_TEMP_T (phần mười độ C, VD: 385) và BAT_MAX_TEMP_C (chuỗi chuẩn, VD: 38.5 hoặc 38)
parse_max_temp() {
    _pmt_v="$1"
    case "$_pmt_v" in *,*) _pmt_v="${_pmt_v%%,*}.${_pmt_v#*,}" ;; esac
    _pmt_int="$_pmt_v"
    _pmt_d1=""
    case "$_pmt_v" in
        *.*)
            _pmt_int="${_pmt_v%%.*}"
            _pmt_dec="${_pmt_v#*.}"
            case "$_pmt_dec" in
                '') _pmt_d1="" ;;
                *) _pmt_d1="${_pmt_dec%"${_pmt_dec#?}"}" ;;
            esac
            ;;
    esac

    case "$_pmt_int" in
        ''|*[!0-9]*)
            BAT_MAX_TEMP_T=380
            BAT_MAX_TEMP_C=38
            return 0
            ;;
    esac
    case "$_pmt_d1" in
        ''|[0-9]) ;;
        *)
            BAT_MAX_TEMP_T=380
            BAT_MAX_TEMP_C=38
            return 0
            ;;
    esac

    # Loại bỏ số 0 đứng đầu để tránh hệ bát phân trong POSIX arithmetic
    while [ "${#_pmt_int}" -gt 1 ]; do
        case "$_pmt_int" in
            0*) _pmt_int="${_pmt_int#0}" ;;
            *) break ;;
        esac
    done

    case "$_pmt_d1" in
        ''|0|1|2) _pmt_t=$((_pmt_int * 10)) ;;
        3|4|5|6|7) _pmt_t=$((_pmt_int * 10 + 5)) ;;
        8|9) _pmt_t=$(( (_pmt_int + 1) * 10 )) ;;
        *) _pmt_t=380 ;;
    esac

    [ "$_pmt_t" -lt 350 ] && _pmt_t=350
    [ "$_pmt_t" -gt 450 ] && _pmt_t=450

    BAT_MAX_TEMP_T="$_pmt_t"
    _pmt_w=$((_pmt_t / 10))
    _pmt_r=$((_pmt_t % 10))
    if [ "$_pmt_r" -eq 0 ]; then
        BAT_MAX_TEMP_C="$_pmt_w"
    else
        BAT_MAX_TEMP_C="${_pmt_w}.${_pmt_r}"
    fi
    return 0
}

# Pure-shell (0-fork) nội suy tỷ lệ thuận 4 cấp Thermal Guard theo mức nhiệt tối đa (35–45°C)
# $1 = target_t (350..450), $2 = is_hotspot_charging (1 = hạ ngưỡng sớm hơn 1.0°C)
compute_thermal_thresholds() {
    _ctt_eff="${1:-380}"
    if [ "${2:-0}" = "1" ]; then
        _ctt_eff=$((_ctt_eff - 10))
    fi
    [ "$_ctt_eff" -lt 330 ] && _ctt_eff=330

    _ctt_d1_on=$(( (25 * _ctt_eff + 190) / 380 ))
    _ctt_d1_off=$(( (32 * _ctt_eff + 190) / 380 ))
    _ctt_d2_on=$(( (15 * _ctt_eff + 190) / 380 ))
    _ctt_d2_off=$(( (23 * _ctt_eff + 190) / 380 ))
    _ctt_d3_on=$(( (5 * _ctt_eff + 190) / 380 ))
    _ctt_d3_off=$(( (13 * _ctt_eff + 190) / 380 ))
    _ctt_d4_on=$(( (12 * _ctt_eff + 190) / 380 ))
    _ctt_d4_off=$(( (2 * _ctt_eff + 190) / 380 ))

    TH_EFF_T="$_ctt_eff"
    TH_L1_ON=$((_ctt_eff - _ctt_d1_on))
    TH_L1_OFF=$((_ctt_eff - _ctt_d1_off))
    TH_L2_ON=$((_ctt_eff - _ctt_d2_on))
    TH_L2_OFF=$((_ctt_eff - _ctt_d2_off))
    TH_L3_ON=$((_ctt_eff - _ctt_d3_on))
    TH_L3_OFF=$((_ctt_eff - _ctt_d3_off))
    TH_L4_ON=$((_ctt_eff + _ctt_d4_on))
    TH_L4_OFF=$((_ctt_eff - _ctt_d4_off))
}

# Pure-shell (0-fork) đánh giá cấp Thermal Guard kế tiếp (đặt biến TH_NEXT_LVL)
eval_thermal_level() {
    _etl_t="$1"
    _etl_cur="$2"
    TH_NEXT_LVL="$_etl_cur"

    if [ "$_etl_t" -ge "$TH_L4_ON" ]; then
        TH_NEXT_LVL=4
    elif [ "$_etl_t" -ge "$TH_L3_ON" ]; then
        if [ "$_etl_cur" -eq 4 ] && [ "$_etl_t" -gt "$TH_L4_OFF" ]; then
            TH_NEXT_LVL=4
        else
            TH_NEXT_LVL=3
        fi
    elif [ "$_etl_t" -ge "$TH_L2_ON" ]; then
        if [ "$_etl_cur" -ge 3 ] && [ "$_etl_t" -gt "$TH_L3_OFF" ]; then
            TH_NEXT_LVL=3
        else
            TH_NEXT_LVL=2
        fi
    elif [ "$_etl_t" -ge "$TH_L1_ON" ]; then
        if [ "$_etl_cur" -ge 2 ] && [ "$_etl_t" -gt "$TH_L2_OFF" ]; then
            TH_NEXT_LVL=2
        else
            TH_NEXT_LVL=1
        fi
    else
        if [ "$_etl_cur" -eq 4 ] && [ "$_etl_t" -gt "$TH_L4_OFF" ]; then
            TH_NEXT_LVL=4
        elif [ "$_etl_cur" -ge 3 ] && [ "$_etl_t" -gt "$TH_L3_OFF" ]; then
            TH_NEXT_LVL=3
        elif [ "$_etl_cur" -ge 2 ] && [ "$_etl_t" -gt "$TH_L2_OFF" ]; then
            TH_NEXT_LVL=2
        elif [ "$_etl_cur" -ge 1 ] && [ "$_etl_t" -gt "$TH_L1_OFF" ]; then
            TH_NEXT_LVL=1
        else
            TH_NEXT_LVL=0
        fi
    fi
}

reset_defaults() {
    ENABLED=1
    HOTSPOT_IFACE=auto
    SPEED_LIMIT_ENABLED=1
    SPEED_LIMIT_SCOPE=per_device
    DOWNLOAD_KBPS=5000
    UPLOAD_KBPS=2000
    THROTTLE_KBPS=300
    APP_TIKTOK=block
    APP_YOUTUBE=throttle
    APP_FACEBOOK=allow
    APP_INSTAGRAM=allow
    APP_NETFLIX=block
    APP_TWITCH=block
    APP_SHOPEE_LIVE=allow
    APP_BILIBILI=block
    CUSTOM_DOMAINS=""
    CUSTOM_DOMAINS_MODE=block
    ADBLOCK_LOCAL_ENABLED=1
    ADBLOCK_HOSTS_ENABLED=1
    ADBLOCK_CUSTOM_DOMAINS=""
    ADBLOCK_CUSTOM_DISABLED=""
    UPSTREAM_DNS="1.1.1.1,8.8.8.8"
    BLOCK_IPV6_DNS=1
    BLOCK_QUIC=1
    BLOCK_DOT=1
    FILTER_IPV6=1
    DISABLE_TETHER_OFFLOAD=1
    BLOCK_LOCAL_APPS=0
    BLOCKED_MACS=""
    WHITELIST_MACS=""
    CLIENT_LIMITS=""
    POLL_INTERVAL=10
    BAT_OPT_ENABLED=1
    BAT_PROFILE=extreme
    BAT_AGGRESSIVE_DOZE=1
    BAT_CPU_POWER_CAP=1
    BAT_DISABLE_BG_SCAN=1
    BAT_APP_STANDBY_RESTRICT=1
    BAT_GMS_DOZE=1
    HOTSPOT_COOL_MODE=1
    BAT_HOTSPOT_SAVER=0
    BAT_ALWAYS_BATTERY_SAVER=0
    BAT_SCREEN_OFF_SLEEP=1
    BAT_CHARGE_LIMIT_ENABLED=0
    BAT_CHARGE_LIMIT_PCT=80
    BAT_THERMAL_GUARD=1
    BAT_MAX_TEMP_C=38
    BAT_MAX_TEMP_T=380
    BAT_THERMAL_PAUSE_CHARGE=1
    BAT_THERMAL_KEEP_CHARGING=1
}

# Pure-shell sanitizers
sanitize_int() {
    case "$1" in
        ''|*[!0-9]*) printf '%s' "$2" ;;
        *) printf '%s' "$1" ;;
    esac
}

sanitize_bool() {
    case "$1" in
        1|true|yes|on) printf '1' ;;
        *) printf '0' ;;
    esac
}

sanitize_mode() {
    case "$1" in
        allow|throttle|block) printf '%s' "$1" ;;
        *) printf 'allow' ;;
    esac
}

sanitize_scope() {
    case "$1" in
        shared|per_device) printf '%s' "$1" ;;
        *) printf 'per_device' ;;
    esac
}

sanitize_iface() {
    case "$1" in
        ''|auto) printf 'auto' ;;
        *[!a-zA-Z0-9._-]*) printf 'auto' ;;
        *) printf '%s' "$1" ;;
    esac
}

sanitize_dns_list() {
    res="$(printf '%s' "$1" | tr '; \n\r\t' ',,,,,' | tr ',' '\n' | awk '
        /^[0-9]+\.[0-9]+\.[0-9]+\.[0-9]+$/ {
            n = split($0, o, ".");
            ok = (n == 4);
            for (i = 1; i <= 4 && ok; i++) {
                if (o[i] + 0 < 0 || o[i] + 0 > 255) ok = 0;
            }
            if (ok && !seen[$0]++) {
                if (out != "") out = out ",";
                out = out $0;
            }
        }
        END { printf "%s", out }
    ')"
    if [ -n "$res" ]; then
        printf '%s' "$res"
    else
        printf '1.1.1.1,8.8.8.8'
    fi
}

sanitize_domains() {
    [ -n "$1" ] || return 0
    printf '%s' "$1" | tr 'A-Z; \n\r\t' 'a-z,,,,,' | tr ',' '\n' | awk '
        {
            sub(/^https?:\/\//, "");
            sub(/\/.*$/, "");
        }
        /^[a-z0-9]([a-z0-9-]*[a-z0-9])?(\.[a-z0-9]([a-z0-9-]*[a-z0-9])?)+$/ {
            if (!seen[$0]++) {
                if (out != "") out = out ",";
                out = out $0;
            }
        }
        END { printf "%s", out }
    '
}

sanitize_macs() {
    [ -n "$1" ] || return 0
    printf '%s' "$1" | tr 'A-Z; \n\r\t' 'a-z,,,,,' | tr ',' '\n' | awk '
        /^[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]$/ {
            if (!seen[$0]++) {
                if (out != "") out = out ",";
                out = out $0;
            }
        }
        END { printf "%s", out }
    '
}

sanitize_client_limits() {
    [ -n "$1" ] || return 0
    printf '%s' "$1" | tr 'A-Z; \n\r\t' 'a-z,,,,,' | tr ',' '\n' | awk -F'|' '
        NF == 3 &&
        $1 ~ /^[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]:[0-9a-f][0-9a-f]$/ &&
        $2 ~ /^[0-9]+$/ &&
        $3 ~ /^[0-9]+$/ {
            if (!seen[$1]++) {
                order[++n] = $1;
            }
            dl[$1] = $2 + 0;
            ul[$1] = $3 + 0;
        }
        END {
            out = "";
            for (i = 1; i <= n; i++) {
                m = order[i];
                entry = m "|" dl[m] "|" ul[m];
                if (out != "") out = out ",";
                out = out entry;
            }
            printf "%s", out;
        }
    '
}

# Làm sạch tên gợi nhớ thiết bị (hỗ trợ tiếng Việt UTF-8, loại ký tự điều khiển & |)
sanitize_alias() {
    [ -n "$1" ] || return 0
    printf '%s' "$1" | tr -d '|\r\n\\"' | tr '\t' ' ' | sed 's/^[ ]*//; s/[ ]*$//; s/  */ /g' | awk '{ printf "%s", substr($0, 1, 48) }'
}

get_client_alias() {
    target_mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    [ -r "$ALIASES_FILE" ] || return 1
    found="$(awk -F'|' -v m="$target_mac" 'tolower($1)==m && $2!="" { print $2; exit }' "$ALIASES_FILE" 2>/dev/null)"
    if [ -n "$found" ]; then
        printf '%s' "$found"
        return 0
    fi
    return 1
}

set_client_alias() {
    target_mac="$(sanitize_macs "$1" | cut -d',' -f1)"
    clean_alias="$(sanitize_alias "$2")"
    [ -n "$target_mac" ] || return 1
    if [ -z "$clean_alias" ]; then
        clear_client_alias "$target_mac"
        return 0
    fi
    ensure_data_dir
    tmp="${ALIASES_FILE}.tmp.$$"
    if [ -r "$ALIASES_FILE" ]; then
        awk -F'|' -v m="$target_mac" 'NF>=2 && tolower($1)!=m { print tolower($1) "|" $2 }' "$ALIASES_FILE" > "$tmp" 2>/dev/null
    else
        : > "$tmp"
    fi
    printf '%s|%s\n' "$target_mac" "$clean_alias" >> "$tmp"
    mv "$tmp" "$ALIASES_FILE"
    chmod 0644 "$ALIASES_FILE" 2>/dev/null
    return 0
}

clear_client_alias() {
    target_mac="$(sanitize_macs "$1" | cut -d',' -f1)"
    [ -n "$target_mac" ] || return 1
    [ -r "$ALIASES_FILE" ] || return 0
    tmp="${ALIASES_FILE}.tmp.$$"
    awk -F'|' -v m="$target_mac" 'NF>=2 && tolower($1)!=m { print tolower($1) "|" $2 }' "$ALIASES_FILE" > "$tmp" 2>/dev/null
    mv "$tmp" "$ALIASES_FILE"
    chmod 0644 "$ALIASES_FILE" 2>/dev/null
    return 0
}

emit_aliases_json() {
    printf '{'
    first=1
    if [ -r "$ALIASES_FILE" ]; then
        while IFS='|' read -r amac aname; do
            [ -n "$amac" ] && [ -n "$aname" ] || continue
            [ "$first" = "0" ] && printf ','
            first=0
            printf '"%s":"%s"' "$(json_escape "$amac")" "$(json_escape "$aname")"
        done < "$ALIASES_FILE"
    fi
    printf '}'
}

get_client_limit() {
    target_mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    [ -n "$CLIENT_LIMITS" ] || return 1
    found="$(printf '%s' "$CLIENT_LIMITS" | tr ',' '\n' | awk -F'|' -v m="$target_mac" '$1==m {print $2, $3; exit}')"
    if [ -n "$found" ]; then
        printf '%s' "$found"
        return 0
    fi
    return 1
}

set_client_limit_entry() {
    target_mac="$(sanitize_macs "$1" | cut -d',' -f1)"
    dl_val="$(sanitize_int "$2" 0)"
    ul_val="$(sanitize_int "$3" 0)"
    [ -n "$target_mac" ] || return 1
    if [ -z "$CLIENT_LIMITS" ]; then
        CLIENT_LIMITS="${target_mac}|${dl_val}|${ul_val}"
    else
        CLIENT_LIMITS="$(sanitize_client_limits "${CLIENT_LIMITS},${target_mac}|${dl_val}|${ul_val}")"
    fi
    return 0
}

remove_client_limit_entry() {
    target_mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    CLIENT_LIMITS="$(printf '%s' "$CLIENT_LIMITS" | tr ',' '\n' | awk -F'|' -v m="$target_mac" 'NF==3 && $1!=m { if (out!="") out=out ","; out=out $0 } END { printf "%s", out }')"
    return 0
}

# Đọc file cấu hình siêu nhẹ (pure-shell trim, gần như 0 fork)
load_config() {
    reset_defaults
    ensure_data_dir
    [ -f "$CONFIG_FILE" ] || return 0
    cr="$(printf '\r')"
    while IFS='=' read -r key val; do
        case "$key" in
            ''|'#'*) continue ;;
        esac
        val="${val%"$cr"}"
        while :; do
            case "$key" in ' '*|'	'*) key="${key#?}" ;; *) break ;; esac
        done
        while :; do
            case "$key" in *' '|*'	') key="${key%?}" ;; *) break ;; esac
        done
        while :; do
            case "$val" in ' '*|'	'*) val="${val#?}" ;; *) break ;; esac
        done
        while :; do
            case "$val" in *' '|*'	') val="${val%?}" ;; *) break ;; esac
        done

        case "$key" in
            ENABLED)
                case "$val" in 1|true|yes|on) ENABLED=1 ;; *) ENABLED=0 ;; esac ;;
            HOTSPOT_IFACE)
                case "$val" in ''|auto|*[!a-zA-Z0-9._-]*) HOTSPOT_IFACE=auto ;; *) HOTSPOT_IFACE="$val" ;; esac ;;
            SPEED_LIMIT_ENABLED)
                case "$val" in 1|true|yes|on) SPEED_LIMIT_ENABLED=1 ;; *) SPEED_LIMIT_ENABLED=0 ;; esac ;;
            SPEED_LIMIT_SCOPE)
                case "$val" in shared|per_device) SPEED_LIMIT_SCOPE="$val" ;; *) SPEED_LIMIT_SCOPE=per_device ;; esac ;;
            DOWNLOAD_KBPS)
                case "$val" in ''|*[!0-9]*) DOWNLOAD_KBPS=5000 ;; *) DOWNLOAD_KBPS="$val" ;; esac ;;
            UPLOAD_KBPS)
                case "$val" in ''|*[!0-9]*) UPLOAD_KBPS=2000 ;; *) UPLOAD_KBPS="$val" ;; esac ;;
            THROTTLE_KBPS)
                case "$val" in ''|*[!0-9]*) THROTTLE_KBPS=300 ;; *) THROTTLE_KBPS="$val" ;; esac ;;
            APP_TIKTOK)
                case "$val" in allow|throttle|block) APP_TIKTOK="$val" ;; *) APP_TIKTOK=allow ;; esac ;;
            APP_YOUTUBE)
                case "$val" in allow|throttle|block) APP_YOUTUBE="$val" ;; *) APP_YOUTUBE=allow ;; esac ;;
            APP_FACEBOOK)
                case "$val" in allow|throttle|block) APP_FACEBOOK="$val" ;; *) APP_FACEBOOK=allow ;; esac ;;
            APP_INSTAGRAM)
                case "$val" in allow|throttle|block) APP_INSTAGRAM="$val" ;; *) APP_INSTAGRAM=allow ;; esac ;;
            APP_NETFLIX)
                case "$val" in allow|throttle|block) APP_NETFLIX="$val" ;; *) APP_NETFLIX=allow ;; esac ;;
            APP_TWITCH)
                case "$val" in allow|throttle|block) APP_TWITCH="$val" ;; *) APP_TWITCH=allow ;; esac ;;
            APP_SHOPEE_LIVE)
                case "$val" in allow|throttle|block) APP_SHOPEE_LIVE="$val" ;; *) APP_SHOPEE_LIVE=allow ;; esac ;;
            APP_BILIBILI)
                case "$val" in allow|throttle|block) APP_BILIBILI="$val" ;; *) APP_BILIBILI=allow ;; esac ;;
            CUSTOM_DOMAINS)
                [ -n "$val" ] && CUSTOM_DOMAINS="$(sanitize_domains "$val")" || CUSTOM_DOMAINS="" ;;
            CUSTOM_DOMAINS_MODE)
                case "$val" in throttle|block) CUSTOM_DOMAINS_MODE="$val" ;; *) CUSTOM_DOMAINS_MODE=block ;; esac ;;
            ADBLOCK_LOCAL_ENABLED)
                case "$val" in 1|true|yes|on) ADBLOCK_LOCAL_ENABLED=1 ;; *) ADBLOCK_LOCAL_ENABLED=0 ;; esac ;;
            ADBLOCK_HOSTS_ENABLED)
                case "$val" in 1|true|yes|on) ADBLOCK_HOSTS_ENABLED=1 ;; *) ADBLOCK_HOSTS_ENABLED=0 ;; esac ;;
            ADBLOCK_CUSTOM_DOMAINS)
                [ -n "$val" ] && ADBLOCK_CUSTOM_DOMAINS="$(sanitize_domains "$val")" || ADBLOCK_CUSTOM_DOMAINS="" ;;
            ADBLOCK_CUSTOM_DISABLED)
                [ -n "$val" ] && ADBLOCK_CUSTOM_DISABLED="$(sanitize_domains "$val")" || ADBLOCK_CUSTOM_DISABLED="" ;;
            UPSTREAM_DNS)
                UPSTREAM_DNS="$(sanitize_dns_list "$val")" ;;
            BLOCK_IPV6_DNS)
                case "$val" in 1|true|yes|on) BLOCK_IPV6_DNS=1 ;; *) BLOCK_IPV6_DNS=0 ;; esac ;;
            BLOCK_QUIC)
                case "$val" in 1|true|yes|on) BLOCK_QUIC=1 ;; *) BLOCK_QUIC=0 ;; esac ;;
            BLOCK_DOT)
                case "$val" in 1|true|yes|on) BLOCK_DOT=1 ;; *) BLOCK_DOT=0 ;; esac ;;
            FILTER_IPV6)
                case "$val" in 1|true|yes|on) FILTER_IPV6=1 ;; *) FILTER_IPV6=0 ;; esac ;;
            DISABLE_TETHER_OFFLOAD)
                case "$val" in 1|true|yes|on) DISABLE_TETHER_OFFLOAD=1 ;; *) DISABLE_TETHER_OFFLOAD=0 ;; esac ;;
            BLOCK_LOCAL_APPS)
                case "$val" in 1|true|yes|on) BLOCK_LOCAL_APPS=1 ;; *) BLOCK_LOCAL_APPS=0 ;; esac ;;
            BLOCKED_MACS)
                [ -n "$val" ] && BLOCKED_MACS="$(sanitize_macs "$val")" || BLOCKED_MACS="" ;;
            WHITELIST_MACS)
                [ -n "$val" ] && WHITELIST_MACS="$(sanitize_macs "$val")" || WHITELIST_MACS="" ;;
            CLIENT_LIMITS)
                [ -n "$val" ] && CLIENT_LIMITS="$(sanitize_client_limits "$val")" || CLIENT_LIMITS="" ;;
            POLL_INTERVAL)
                case "$val" in ''|*[!0-9]*) POLL_INTERVAL=10 ;; *) POLL_INTERVAL="$val" ;; esac
                if [ "$POLL_INTERVAL" -lt 4 ]; then POLL_INTERVAL=4; fi
                if [ "$POLL_INTERVAL" -gt 60 ]; then POLL_INTERVAL=60; fi
                ;;
            BAT_OPT_ENABLED)
                case "$val" in 1|true|yes|on) BAT_OPT_ENABLED=1 ;; *) BAT_OPT_ENABLED=0 ;; esac ;;
            BAT_PROFILE)
                case "$val" in balanced|extreme) BAT_PROFILE="$val" ;; *) BAT_PROFILE=extreme ;; esac ;;
            BAT_AGGRESSIVE_DOZE)
                case "$val" in 1|true|yes|on) BAT_AGGRESSIVE_DOZE=1 ;; *) BAT_AGGRESSIVE_DOZE=0 ;; esac ;;
            BAT_CPU_POWER_CAP)
                case "$val" in 1|true|yes|on) BAT_CPU_POWER_CAP=1 ;; *) BAT_CPU_POWER_CAP=0 ;; esac ;;
            BAT_DISABLE_BG_SCAN)
                case "$val" in 1|true|yes|on) BAT_DISABLE_BG_SCAN=1 ;; *) BAT_DISABLE_BG_SCAN=0 ;; esac ;;
            BAT_APP_STANDBY_RESTRICT)
                case "$val" in 1|true|yes|on) BAT_APP_STANDBY_RESTRICT=1 ;; *) BAT_APP_STANDBY_RESTRICT=0 ;; esac ;;
            BAT_GMS_DOZE)
                case "$val" in 1|true|yes|on) BAT_GMS_DOZE=1 ;; *) BAT_GMS_DOZE=0 ;; esac ;;
            HOTSPOT_COOL_MODE)
                case "$val" in 1|true|yes|on) HOTSPOT_COOL_MODE=1 ;; *) HOTSPOT_COOL_MODE=0 ;; esac ;;
            BAT_HOTSPOT_SAVER)
                case "$val" in 1|true|yes|on) BAT_HOTSPOT_SAVER=1 ;; *) BAT_HOTSPOT_SAVER=0 ;; esac ;;
            BAT_ALWAYS_BATTERY_SAVER)
                case "$val" in 1|true|yes|on) BAT_ALWAYS_BATTERY_SAVER=1 ;; *) BAT_ALWAYS_BATTERY_SAVER=0 ;; esac ;;
            BAT_SCREEN_OFF_SLEEP)
                case "$val" in 1|true|yes|on) BAT_SCREEN_OFF_SLEEP=1 ;; *) BAT_SCREEN_OFF_SLEEP=0 ;; esac ;;
            BAT_CHARGE_LIMIT_ENABLED)
                case "$val" in 1|true|yes|on) BAT_CHARGE_LIMIT_ENABLED=1 ;; *) BAT_CHARGE_LIMIT_ENABLED=0 ;; esac ;;
            BAT_CHARGE_LIMIT_PCT)
                case "$val" in ''|*[!0-9]*) BAT_CHARGE_LIMIT_PCT=80 ;; *) BAT_CHARGE_LIMIT_PCT="$val" ;; esac
                if [ "$BAT_CHARGE_LIMIT_PCT" -lt 60 ]; then BAT_CHARGE_LIMIT_PCT=60; fi
                if [ "$BAT_CHARGE_LIMIT_PCT" -gt 95 ]; then BAT_CHARGE_LIMIT_PCT=95; fi
                ;;
            BAT_THERMAL_GUARD)
                case "$val" in 1|true|yes|on) BAT_THERMAL_GUARD=1 ;; *) BAT_THERMAL_GUARD=0 ;; esac ;;
            BAT_MAX_TEMP_C)
                parse_max_temp "$val" ;;
            BAT_THERMAL_PAUSE_CHARGE)
                case "$val" in 1|true|yes|on) BAT_THERMAL_PAUSE_CHARGE=1 ;; *) BAT_THERMAL_PAUSE_CHARGE=0 ;; esac ;;
            BAT_THERMAL_KEEP_CHARGING)
                case "$val" in 1|true|yes|on) BAT_THERMAL_KEEP_CHARGING=1 ;; *) BAT_THERMAL_KEEP_CHARGING=0 ;; esac ;;
        esac
    done < "$CONFIG_FILE"
    return 0
}

write_current_config() {
    ensure_data_dir
    tmp="${CONFIG_FILE}.tmp.$$"
    cat > "$tmp" <<EOF
# H&B (Hotspot and Battery manager) v2.0.0 Configuration
ENABLED=$ENABLED
HOTSPOT_IFACE=$HOTSPOT_IFACE
SPEED_LIMIT_ENABLED=$SPEED_LIMIT_ENABLED
SPEED_LIMIT_SCOPE=$SPEED_LIMIT_SCOPE
DOWNLOAD_KBPS=$DOWNLOAD_KBPS
UPLOAD_KBPS=$UPLOAD_KBPS
THROTTLE_KBPS=$THROTTLE_KBPS
APP_TIKTOK=$APP_TIKTOK
APP_YOUTUBE=$APP_YOUTUBE
APP_FACEBOOK=$APP_FACEBOOK
APP_INSTAGRAM=$APP_INSTAGRAM
APP_NETFLIX=$APP_NETFLIX
APP_TWITCH=$APP_TWITCH
APP_SHOPEE_LIVE=$APP_SHOPEE_LIVE
APP_BILIBILI=$APP_BILIBILI
CUSTOM_DOMAINS=$CUSTOM_DOMAINS
CUSTOM_DOMAINS_MODE=$CUSTOM_DOMAINS_MODE
ADBLOCK_LOCAL_ENABLED=$ADBLOCK_LOCAL_ENABLED
ADBLOCK_HOSTS_ENABLED=$ADBLOCK_HOSTS_ENABLED
ADBLOCK_CUSTOM_DOMAINS=$ADBLOCK_CUSTOM_DOMAINS
ADBLOCK_CUSTOM_DISABLED=$ADBLOCK_CUSTOM_DISABLED
UPSTREAM_DNS=$UPSTREAM_DNS
BLOCK_IPV6_DNS=$BLOCK_IPV6_DNS
BLOCK_QUIC=$BLOCK_QUIC
BLOCK_DOT=$BLOCK_DOT
FILTER_IPV6=$FILTER_IPV6
DISABLE_TETHER_OFFLOAD=$DISABLE_TETHER_OFFLOAD
BLOCK_LOCAL_APPS=$BLOCK_LOCAL_APPS
BLOCKED_MACS=$BLOCKED_MACS
WHITELIST_MACS=$WHITELIST_MACS
CLIENT_LIMITS=$CLIENT_LIMITS
POLL_INTERVAL=$POLL_INTERVAL
BAT_OPT_ENABLED=$BAT_OPT_ENABLED
BAT_PROFILE=$BAT_PROFILE
BAT_AGGRESSIVE_DOZE=$BAT_AGGRESSIVE_DOZE
BAT_CPU_POWER_CAP=$BAT_CPU_POWER_CAP
BAT_DISABLE_BG_SCAN=$BAT_DISABLE_BG_SCAN
BAT_APP_STANDBY_RESTRICT=$BAT_APP_STANDBY_RESTRICT
BAT_GMS_DOZE=$BAT_GMS_DOZE
HOTSPOT_COOL_MODE=$HOTSPOT_COOL_MODE
BAT_HOTSPOT_SAVER=$BAT_HOTSPOT_SAVER
BAT_ALWAYS_BATTERY_SAVER=$BAT_ALWAYS_BATTERY_SAVER
BAT_SCREEN_OFF_SLEEP=$BAT_SCREEN_OFF_SLEEP
BAT_CHARGE_LIMIT_ENABLED=$BAT_CHARGE_LIMIT_ENABLED
BAT_CHARGE_LIMIT_PCT=$BAT_CHARGE_LIMIT_PCT
BAT_THERMAL_GUARD=$BAT_THERMAL_GUARD
BAT_MAX_TEMP_C=$BAT_MAX_TEMP_C
BAT_THERMAL_PAUSE_CHARGE=$BAT_THERMAL_PAUSE_CHARGE
BAT_THERMAL_KEEP_CHARGING=$BAT_THERMAL_KEEP_CHARGING
EOF
    mv "$tmp" "$CONFIG_FILE"
    chmod 0644 "$CONFIG_FILE" 2>/dev/null
    touch_reload_signal
}

save_config_kv() {
    _sk="$1"
    _sv="$2"
    load_config
    case "$_sk" in
        ENABLED) ENABLED="$(sanitize_bool "$_sv")" ;;
        HOTSPOT_IFACE) HOTSPOT_IFACE="$(sanitize_iface "$_sv")" ;;
        SPEED_LIMIT_ENABLED) SPEED_LIMIT_ENABLED="$(sanitize_bool "$_sv")" ;;
        SPEED_LIMIT_SCOPE) SPEED_LIMIT_SCOPE="$(sanitize_scope "$_sv")" ;;
        DOWNLOAD_KBPS) DOWNLOAD_KBPS="$(sanitize_int "$_sv" 5000)" ;;
        UPLOAD_KBPS) UPLOAD_KBPS="$(sanitize_int "$_sv" 2000)" ;;
        THROTTLE_KBPS) THROTTLE_KBPS="$(sanitize_int "$_sv" 300)" ;;
        APP_TIKTOK) APP_TIKTOK="$(sanitize_mode "$_sv")" ;;
        APP_YOUTUBE) APP_YOUTUBE="$(sanitize_mode "$_sv")" ;;
        APP_FACEBOOK) APP_FACEBOOK="$(sanitize_mode "$_sv")" ;;
        APP_INSTAGRAM) APP_INSTAGRAM="$(sanitize_mode "$_sv")" ;;
        APP_NETFLIX) APP_NETFLIX="$(sanitize_mode "$_sv")" ;;
        APP_TWITCH) APP_TWITCH="$(sanitize_mode "$_sv")" ;;
        APP_SHOPEE_LIVE) APP_SHOPEE_LIVE="$(sanitize_mode "$_sv")" ;;
        APP_BILIBILI) APP_BILIBILI="$(sanitize_mode "$_sv")" ;;
        CUSTOM_DOMAINS) CUSTOM_DOMAINS="$(sanitize_domains "$_sv")" ;;
        CUSTOM_DOMAINS_MODE)
            case "$_sv" in
                throttle|block) CUSTOM_DOMAINS_MODE="$_sv" ;;
                *) CUSTOM_DOMAINS_MODE="block" ;;
            esac
            ;;
        ADBLOCK_LOCAL_ENABLED) ADBLOCK_LOCAL_ENABLED="$(sanitize_bool "$_sv")" ;;
        ADBLOCK_HOSTS_ENABLED) ADBLOCK_HOSTS_ENABLED="$(sanitize_bool "$_sv")" ;;
        ADBLOCK_CUSTOM_DOMAINS) ADBLOCK_CUSTOM_DOMAINS="$(sanitize_domains "$_sv")" ;;
        ADBLOCK_CUSTOM_DISABLED) ADBLOCK_CUSTOM_DISABLED="$(sanitize_domains "$_sv")" ;;
        UPSTREAM_DNS) UPSTREAM_DNS="$(sanitize_dns_list "$_sv")" ;;
        BLOCK_IPV6_DNS) BLOCK_IPV6_DNS="$(sanitize_bool "$_sv")" ;;
        BLOCK_QUIC) BLOCK_QUIC="$(sanitize_bool "$_sv")" ;;
        BLOCK_DOT) BLOCK_DOT="$(sanitize_bool "$_sv")" ;;
        FILTER_IPV6) FILTER_IPV6="$(sanitize_bool "$_sv")" ;;
        DISABLE_TETHER_OFFLOAD) DISABLE_TETHER_OFFLOAD="$(sanitize_bool "$_sv")" ;;
        BLOCK_LOCAL_APPS) BLOCK_LOCAL_APPS="$(sanitize_bool "$_sv")" ;;
        BLOCKED_MACS) BLOCKED_MACS="$(sanitize_macs "$_sv")" ;;
        WHITELIST_MACS) WHITELIST_MACS="$(sanitize_macs "$_sv")" ;;
        CLIENT_LIMITS) CLIENT_LIMITS="$(sanitize_client_limits "$_sv")" ;;
        POLL_INTERVAL) POLL_INTERVAL="$(sanitize_int "$_sv" 10)" ;;
        BAT_OPT_ENABLED) BAT_OPT_ENABLED="$(sanitize_bool "$_sv")" ;;
        BAT_PROFILE)
            case "$_sv" in balanced|extreme) BAT_PROFILE="$_sv" ;; *) BAT_PROFILE="extreme" ;; esac ;;
        BAT_AGGRESSIVE_DOZE) BAT_AGGRESSIVE_DOZE="$(sanitize_bool "$_sv")" ;;
        BAT_CPU_POWER_CAP) BAT_CPU_POWER_CAP="$(sanitize_bool "$_sv")" ;;
        BAT_DISABLE_BG_SCAN) BAT_DISABLE_BG_SCAN="$(sanitize_bool "$_sv")" ;;
        BAT_APP_STANDBY_RESTRICT) BAT_APP_STANDBY_RESTRICT="$(sanitize_bool "$_sv")" ;;
        BAT_GMS_DOZE) BAT_GMS_DOZE="$(sanitize_bool "$_sv")" ;;
        HOTSPOT_COOL_MODE) HOTSPOT_COOL_MODE="$(sanitize_bool "$_sv")" ;;
        BAT_HOTSPOT_SAVER) BAT_HOTSPOT_SAVER="$(sanitize_bool "$_sv")" ;;
        BAT_ALWAYS_BATTERY_SAVER) BAT_ALWAYS_BATTERY_SAVER="$(sanitize_bool "$_sv")" ;;
        BAT_SCREEN_OFF_SLEEP) BAT_SCREEN_OFF_SLEEP="$(sanitize_bool "$_sv")" ;;
        BAT_CHARGE_LIMIT_ENABLED) BAT_CHARGE_LIMIT_ENABLED="$(sanitize_bool "$_sv")" ;;
        BAT_CHARGE_LIMIT_PCT)
            BAT_CHARGE_LIMIT_PCT="$(sanitize_int "$_sv" 80)"
            if [ "$BAT_CHARGE_LIMIT_PCT" -lt 60 ]; then BAT_CHARGE_LIMIT_PCT=60; fi
            if [ "$BAT_CHARGE_LIMIT_PCT" -gt 95 ]; then BAT_CHARGE_LIMIT_PCT=95; fi
            ;;
        BAT_THERMAL_GUARD) BAT_THERMAL_GUARD="$(sanitize_bool "$_sv")" ;;
        BAT_MAX_TEMP_C)
            parse_max_temp "$_sv" ;;
        BAT_THERMAL_PAUSE_CHARGE) BAT_THERMAL_PAUSE_CHARGE="$(sanitize_bool "$_sv")" ;;
        BAT_THERMAL_KEEP_CHARGING) BAT_THERMAL_KEEP_CHARGING="$(sanitize_bool "$_sv")" ;;
    esac
    write_current_config
}

get_private_dns_mode() {
    if [ -n "${HSG_MOCK_PRIVATE_DNS:-}" ]; then
        printf '%s' "$HSG_MOCK_PRIVATE_DNS"
        return 0
    fi
    _pd_now=0
    if [ -r /proc/uptime ]; then
        read -r _pd_up _ < /proc/uptime 2>/dev/null || _pd_up=0
        _pd_now="${_pd_up%%.*}"
        case "$_pd_now" in ''|*[!0-9]*) _pd_now=0 ;; esac
    fi
    if [ "${1:-}" != "fresh" ] && [ "$_pd_now" -gt 0 ] && [ -r "$PDNS_CACHE_FILE" ]; then
        read -r _pd_ts _pd_val < "$PDNS_CACHE_FILE" 2>/dev/null || true
        case "$_pd_ts" in ''|*[!0-9]*) _pd_ts=0 ;; esac
        if [ $((_pd_now - _pd_ts)) -ge 0 ] && [ $((_pd_now - _pd_ts)) -lt 45 ] && [ -n "$_pd_val" ]; then
            printf '%s' "$_pd_val"
            return 0
        fi
    fi
    _pd_res="opportunistic"
    if command -v settings >/dev/null 2>&1; then
        pmode="$(settings get global private_dns_mode 2>/dev/null || true)"
        case "$pmode" in
            hostname|opportunistic|off) _pd_res="$pmode" ;;
        esac
    fi
    if [ "$_pd_now" -gt 0 ]; then
        ensure_data_dir
        printf '%s %s\n' "$_pd_now" "$_pd_res" > "$PDNS_CACHE_FILE" 2>/dev/null
    fi
    printf '%s' "$_pd_res"
}

find_dnsmasq_bin() {
    if [ -n "${HSG_DNSMASQ_BIN:-}" ]; then
        printf '%s' "$HSG_DNSMASQ_BIN"
        return 0
    fi
    for p in "${MODDIR:-}/bin/dnsmasq" "$DATA_DIR/dnsmasq" "$(command -v dnsmasq 2>/dev/null || true)" /system/bin/dnsmasq /apex/com.android.tethering/bin/dnsmasq /vendor/bin/dnsmasq; do
        if [ -n "$p" ] && [ -x "$p" ]; then
            printf '%s' "$p"
            return 0
        fi
    done
    return 1
}

find_inotifyd_cmd() {
    if command -v inotifyd >/dev/null 2>&1; then
        printf 'inotifyd'
        return 0
    fi
    for bb in /data/adb/ksu/bin/busybox /data/adb/ap/bin/busybox "$(command -v busybox 2>/dev/null || true)"; do
        if [ -n "$bb" ] && [ -x "$bb" ]; then
            if "$bb" inotifyd --help >/dev/null 2>&1; then
                printf '%s inotifyd' "$bb"
                return 0
            fi
        fi
    done
    return 1
}

is_dnsmasq_running() {
    [ -f "$DNSMASQ_PID_FILE" ] || return 1
    read -r dpid < "$DNSMASQ_PID_FILE" 2>/dev/null || return 1
    case "$dpid" in ''|*[!0-9]*) return 1 ;; esac
    kill -0 "$dpid" 2>/dev/null || return 1
    if [ -r "/proc/$dpid/cmdline" ]; then
        _dcmd="$(tr '\0' ' ' < "/proc/$dpid/cmdline" 2>/dev/null || true)"
        case "$_dcmd" in
            *dnsmasq*) return 0 ;;
            *) return 1 ;;
        esac
    fi
    return 0
}

is_daemon_pid_alive() {
    _dp="$1"
    case "$_dp" in ''|*[!0-9]*) return 1 ;; esac
    kill -0 "$_dp" 2>/dev/null || return 1
    if [ -r "/proc/$_dp/cmdline" ]; then
        _cmd="$(tr '\0' ' ' < "/proc/$_dp/cmdline" 2>/dev/null || true)"
        case "$_cmd" in
            *daemon.sh*) return 0 ;;
            *) return 1 ;;
        esac
    fi
    return 0
}

is_daemon_running() {
    [ -f "$PID_FILE" ] || return 1
    read -r _dr_pid < "$PID_FILE" 2>/dev/null || return 1
    is_daemon_pid_alive "$_dr_pid"
}

resolve_system_sh() {
    if [ -x /system/bin/sh ]; then
        printf '/system/bin/sh'
    else
        command -v sh 2>/dev/null || printf 'sh'
    fi
}

start_daemon_detached() {
    [ "${HSG_DRY_RUN:-0}" = "1" ] && return 0
    ensure_data_dir
    _sd_mod="${MODDIR:-/data/adb/modules/hotspot_guard}"
    [ -f "$_sd_mod/bin/daemon.sh" ] || return 1

    # Chống tranh chấp khi service.sh và boot-completed.sh cùng khởi chạy
    _sd_lock="$DATA_DIR/.daemon_start.lock"
    _sd_tries=0
    while ! mkdir "$_sd_lock" 2>/dev/null; do
        _sd_tries=$((_sd_tries + 1))
        if [ "$_sd_tries" -gt 15 ]; then
            rm -rf "$_sd_lock" 2>/dev/null
            mkdir "$_sd_lock" 2>/dev/null || break
            break
        fi
        sleep 0.2 2>/dev/null || sleep 1
    done

    if is_daemon_running; then
        rmdir "$_sd_lock" 2>/dev/null || rm -rf "$_sd_lock" 2>/dev/null
        return 0
    fi

    # Chỉ xóa PID cũ sau khi chắc chắn không phải daemon.sh thật (tránh giết nhầm PID tái sử dụng sau reboot)
    rm -f "$PID_FILE" 2>/dev/null

    _sd_sh="$(resolve_system_sh)"
    _sd_setsid=""
    if [ -x /system/bin/setsid ]; then
        _sd_setsid="/system/bin/setsid"
    elif command -v setsid >/dev/null 2>&1; then
        _sd_setsid="$(command -v setsid)"
    fi

    # Gỡ ASH_STANDALONE để daemon luôn chạy bằng /system/bin/sh + /system/bin/ip thật (không bị BusyBox standalone nuốt lệnh)
    (
        unset ASH_STANDALONE
        if [ -n "$_sd_setsid" ]; then
            "$_sd_setsid" "$_sd_sh" "$_sd_mod/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
        else
            nohup "$_sd_sh" "$_sd_mod/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
        fi
    )

    _sd_chk=0
    while [ "$_sd_chk" -lt 8 ]; do
        sleep 0.2 2>/dev/null || sleep 1
        if is_daemon_running; then
            rmdir "$_sd_lock" 2>/dev/null || rm -rf "$_sd_lock" 2>/dev/null
            return 0
        fi
        _sd_chk=$((_sd_chk + 1))
    done

    # Dự phòng nếu setsid trên một số ROM/KernelSU không khởi tiến trình ổn định
    (
        unset ASH_STANDALONE
        if command -v nohup >/dev/null 2>&1; then
            nohup "$_sd_sh" "$_sd_mod/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
        else
            "$_sd_sh" "$_sd_mod/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
        fi
    )

    _sd_chk=0
    while [ "$_sd_chk" -lt 8 ]; do
        sleep 0.2 2>/dev/null || sleep 1
        if is_daemon_running; then
            rmdir "$_sd_lock" 2>/dev/null || rm -rf "$_sd_lock" 2>/dev/null
            return 0
        fi
        _sd_chk=$((_sd_chk + 1))
    done

    rmdir "$_sd_lock" 2>/dev/null || rm -rf "$_sd_lock" 2>/dev/null
    return 1
}

# Quy trình khởi động dùng chung cho cả service.sh (late_start) và boot-completed.sh (KernelSU/APatch)
boot_start_services() {
    _bs_stage="${1:-boot}"
    _bs_mod="${MODDIR:-/data/adb/modules/hotspot_guard}"
    _bs_sh="$(resolve_system_sh)"
    ensure_data_dir

    _bs_bid="noboot"
    [ -r /proc/sys/kernel/random/boot_id ] && read -r _bs_bid < /proc/sys/kernel/random/boot_id 2>/dev/null || true
    _bs_done_file="$DATA_DIR/.boot_init_id"
    _bs_prev_bid=""
    [ -r "$_bs_done_file" ] && read -r _bs_prev_bid < "$_bs_done_file" 2>/dev/null || true

    # 1. Khởi chạy Daemon TRƯỚC TIÊN (không bị chặn bởi settings/dumpsys khi máy vừa lên nguồn)
    if ! is_daemon_running; then
        if start_daemon_detached; then
            read -r _bs_dpid < "$PID_FILE" 2>/dev/null || _bs_dpid="?"
            log_msg "[$_bs_stage] Đã tự khởi động H&B Daemon thành công (PID $_bs_dpid)."
        else
            log_msg "[$_bs_stage] CẢNH BÁO: Không thể tự khởi động H&B Daemon."
        fi
    fi

    # 2. Chạy khởi tạo Pin + AdBlock 24/7 ở nền (chỉ 1 lần cho mỗi boot_id)
    if [ "$_bs_prev_bid" != "$_bs_bid" ]; then
        _bs_ilock="$DATA_DIR/.boot_init.lock"
        if mkdir "$_bs_ilock" 2>/dev/null; then
            _bs_prev_bid=""
            [ -r "$_bs_done_file" ] && read -r _bs_prev_bid < "$_bs_done_file" 2>/dev/null || true
            if [ "$_bs_prev_bid" != "$_bs_bid" ]; then
                printf '%s\n' "$_bs_bid" > "$_bs_done_file" 2>/dev/null
                rm -f "$APPLYING_FLAG" "$APPLY_PENDING_FLAG" "$DATA_DIR/.bat_applied_state" 2>/dev/null

                if [ -f "$_bs_mod/bin/battery.sh" ]; then
                    (
                        unset ASH_STANDALONE
                        "$_bs_sh" "$_bs_mod/bin/battery.sh" migrate </dev/null >/dev/null 2>&1 || true
                        "$_bs_sh" "$_bs_mod/bin/battery.sh" apply </dev/null >/dev/null 2>&1 || true
                    ) </dev/null >/dev/null 2>&1 &
                fi

                if [ -f "$_bs_mod/bin/engine.sh" ]; then
                    (
                        unset ASH_STANDALONE
                        "$_bs_sh" "$_bs_mod/bin/engine.sh" sync-adblock </dev/null >/dev/null 2>&1 || true
                    ) </dev/null >/dev/null 2>&1 &
                fi
            fi
            rmdir "$_bs_ilock" 2>/dev/null || rm -rf "$_bs_ilock" 2>/dev/null
        fi
    fi
}

# Đếm số tên miền trong danh sách chặn quảng cáo tích hợp sẵn
count_base_adblock_entries() {
    bf="$ADBLOCK_BASE_FILE"
    [ -r "$bf" ] || { printf '0'; return 0; }
    cnt="$(awk '$1 == "0.0.0.0" && $2 != "" { c++ } END { print c + 0 }' "$bf" 2>/dev/null)"
    printf '%s' "${cnt:-0}"
}

# Đếm số tên miền chặn quảng cáo trong /system/etc/hosts (có cache theo kích thước/mtime)
count_hosts_entries() {
    if [ ! -r "$HOSTS_FILE" ]; then
        printf '0'
        return 0
    fi
    sig="$(ls -l "$HOSTS_FILE" 2>/dev/null | awk '{print $5 ":" $6 ":" $7 ":" $8}')"
    if [ -n "$sig" ] && [ -r "$HOSTS_CACHE_FILE" ]; then
        read -r cached_sig cached_cnt < "$HOSTS_CACHE_FILE" 2>/dev/null || true
        if [ "$cached_sig" = "$sig" ] && [ -n "$cached_cnt" ]; then
            printf '%s' "$cached_cnt"
            return 0
        fi
    fi
    cnt="$(awk '$1 ~ /^(0\.0\.0\.0|127\.0\.0\.1)$/ && $2 != "" && $2 !~ /^(localhost|localhost\.localdomain|ip6-localhost|broadcasthost)$/ { c++ } END { print c + 0 }' "$HOSTS_FILE" 2>/dev/null)"
    [ -z "$cnt" ] && cnt=0
    if [ -n "$sig" ]; then
        ensure_data_dir
        printf '%s %s\n' "$sig" "$cnt" > "$HOSTS_CACHE_FILE" 2>/dev/null
    fi
    printf '%s' "$cnt"
}

update_module_prop_status() {
    [ "${HSG_DRY_RUN:-0}" = "1" ] && return 0
    [ "${HSG_SKIP_PROP_UPDATE:-0}" = "1" ] && return 0
    prop_file="${MODDIR:-}/module.prop"
    [ -w "$prop_file" ] || return 0

    mode_tag="$1"
    iface_tag="${2:-}"
    base_desc="H&B v${HSG_VERSION}: Tối ưu pin 24/7 (<${BAT_MAX_TEMP_C}°C, giữ 120Hz/LTPO ColorOS 15), Chặn QC 24/7 & quản lý tốc độ từng máy Hotspot."

    case "$mode_tag" in
        active)
            extra="$iface_tag"
            if [ "$SPEED_LIMIT_ENABLED" = "1" ]; then
                dl_m=$((DOWNLOAD_KBPS / 1000))
                if [ "$DOWNLOAD_KBPS" -eq 0 ]; then
                    dl_str="∞"
                elif [ "$DOWNLOAD_KBPS" -ge 1000 ]; then
                    dl_str="${dl_m}M"
                else
                    dl_str="${DOWNLOAD_KBPS}K"
                fi
                extra="${extra} • DL:${dl_str}"
            fi
            [ "$HOTSPOT_COOL_MODE" = "1" ] && extra="${extra} • Cool"
            is_dnsmasq_running && extra="${extra} • AdBlock"
            prefix="[ACTIVE 🚀 • ${extra}]"
            ;;
        ready)
            if [ "$ADBLOCK_LOCAL_ENABLED" = "1" ] && is_dnsmasq_running; then
                prefix="[READY ⏳ • AdBlock 24/7 • <${BAT_MAX_TEMP_C}°C]"
            else
                prefix="[READY ⏳ • Ngủ sâu 0% CPU • <${BAT_MAX_TEMP_C}°C]"
            fi
            ;;
        *)
            prefix="[INACTIVE 💤]"
            ;;
    esac

    tmp_prop="${prop_file}.tmp.$$"
    awk -v desc="${prefix} ${base_desc}" '
        /^description=/ { print "description=" desc; next }
        { print }
    ' "$prop_file" > "$tmp_prop" 2>/dev/null && mv "$tmp_prop" "$prop_file" 2>/dev/null
}

list_connected_client_pairs() {
    iface="$1"
    if [ -n "${HSG_MOCK_CLIENTS:-}" ]; then
        printf '%s\n' "$HSG_MOCK_CLIENTS" | awk 'NF>=2 {print $1, tolower($2)}'
        return 0
    fi
    [ -n "$iface" ] || return 0
    out=""
    if command -v ip >/dev/null 2>&1; then
        out="$(ip -4 neigh show dev "$iface" 2>/dev/null | awk '$1 ~ /^[0-9]+\./ && $5 ~ /^[0-9a-fA-F:]+$/ && $6 != "FAILED" {print $1, tolower($5)}')"
    fi
    if [ -z "$out" ] && [ -r /proc/net/arp ]; then
        out="$(awk -v dev="$iface" 'NR>1 && $6==dev && $4!="00:00:00:00:00:00" {print $1, tolower($4)}' /proc/net/arp 2>/dev/null)"
    fi
    [ -n "$out" ] && printf '%s\n' "$out"
}

is_mac_in_csv() {
    m="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    csv="$2"
    case ",$csv," in
        *",$m,"*) return 0 ;;
        *) return 1 ;;
    esac
}

domain_to_dns_hex() {
    awk -v dom="$1" 'BEGIN {
        n = split(dom, parts, ".");
        out = "";
        for (i = 1; i <= n; i++) {
            len = length(parts[i]);
            if (len == 0 || len > 63) continue;
            out = out sprintf("|%02x|%s", len, parts[i]);
        }
        if (out != "") out = out "|00|";
        printf "%s", out;
    }'
}

get_app_domains() {
    case "$1" in
        tiktok)
            printf '%s' "tiktok.com tiktokv.com tiktokcdn.com tiktokcdn-us.com tiktokcdn-eu.com tiktokw.us tiktokv.us byteoversea.com ibytedtos.com ibyteimg.com muscdn.com musical.ly ttlivecdn.com"
            ;;
        youtube)
            printf '%s' "googlevideo.com youtube.com youtu.be ytimg.com youtubei.googleapis.com youtube-nocookie.com ggpht.com"
            ;;
        facebook)
            printf '%s' "fbcdn.net fb.watch facebook.com fbsbx.com"
            ;;
        instagram)
            printf '%s' "instagram.com cdninstagram.com ig.me"
            ;;
        netflix)
            printf '%s' "netflix.com nflxvideo.net nflxso.net nflximg.net nflxext.com"
            ;;
        twitch)
            printf '%s' "twitch.tv ttvnw.net jtvnw.net twitchcdn.net"
            ;;
        shopee_live)
            printf '%s' "livestream.shopee.vn live.shopee.vn vod.susercontent.com cvf.shopee.vn"
            ;;
        bilibili)
            printf '%s' "bilibili.com bilibili.tv bilivideo.com hdslb.com douyin.com douyinvod.com douyincdn.com"
            ;;
    esac
}

get_app_packages() {
    case "$1" in
        tiktok)
            printf '%s' "com.ss.android.ugc.trill com.zhiliaoapp.musically com.zhiliaoapp.musically.go"
            ;;
        youtube)
            printf '%s' "com.google.android.youtube app.revanced.android.youtube app.rvx.android.youtube"
            ;;
        facebook)
            printf '%s' "com.facebook.katana com.facebook.lite"
            ;;
        instagram)
            printf '%s' "com.instagram.android com.instagram.lite"
            ;;
        netflix)
            printf '%s' "com.netflix.mediaclient"
            ;;
        twitch)
            printf '%s' "tv.twitch.android.app"
            ;;
        shopee_live)
            printf '%s' "com.shopee.vn"
            ;;
        bilibili)
            printf '%s' "com.bstar.intl tv.danmaku.bili com.ss.android.ugc.aweme"
            ;;
    esac
}

# Kiểm tra nhanh KHÔNG FORK qua /sys/class/net xem giao diện có đang UP không
is_sysfs_iface_up() {
    dev="$1"
    [ -d "/sys/class/net/$dev" ] || return 1
    if [ -r "/sys/class/net/$dev/operstate" ]; then
        read -r st < "/sys/class/net/$dev/operstate" 2>/dev/null || st=""
        case "$st" in
            up|unknown) return 0 ;;
        esac
    fi
    if [ -r "/sys/class/net/$dev/flags" ]; then
        read -r fl < "/sys/class/net/$dev/flags" 2>/dev/null || fl="0x0"
        if [ $((fl & 1)) -eq 1 ] 2>/dev/null; then
            return 0
        fi
    fi
    return 1
}

# Loại trừ chắc chắn các giao diện Wi-Fi Client (như Dual-WiFi wlan1 trên OPPO ColorOS / OnePlus!)
is_wifi_client_sta() {
    dev="$1"
    if command -v iw >/dev/null 2>&1; then
        iw_info="$(iw dev "$dev" info 2>/dev/null || true)"
        case "$iw_info" in
            *"type managed"*) return 0 ;;
            *"type AP"*) return 1 ;;
        esac
    fi
    if command -v ip >/dev/null 2>&1; then
        if ip -4 route show table all dev "$dev" 2>/dev/null | grep -q "^default "; then
            return 0
        fi
    fi
    return 1
}

# Xác nhận giao diện thực sự đang ở chế độ Hotspot / Tethering
is_confirmed_tether_iface() {
    dev="$1"
    if is_wifi_client_sta "$dev"; then
        return 1
    fi
    if command -v iw >/dev/null 2>&1; then
        if iw dev "$dev" info 2>/dev/null | grep -q "type AP"; then
            return 0
        fi
    fi
    if command -v ip >/dev/null 2>&1; then
        if ip -4 rule show 2>/dev/null | grep -q "iif ${dev} "; then
            return 0
        fi
    fi
    case "$dev" in
        ap[0-9]*|swlan[0-9]*|softap[0-9]*|rndis[0-9]*|ncm[0-9]*)
            if ip -4 -o addr show dev "$dev" up 2>/dev/null | grep -q "inet "; then
                return 0
            fi
            ;;
    esac
    return 1
}

# Tự động phát hiện giao diện Wi-Fi Hotspot (0-fork khi tắt Hotspot, an toàn với ColorOS Dual-WiFi)
detect_hotspot_iface() {
    if [ -n "$HOTSPOT_IFACE" ] && [ "$HOTSPOT_IFACE" != "auto" ]; then
        if is_sysfs_iface_up "$HOTSPOT_IFACE"; then
            printf '%s' "$HOTSPOT_IFACE"
            return 0
        fi
        return 1
    fi

    up_cands=""
    for cand in ap0 ap1 swlan0 swlan1 softap0 wlan1 wlan2 wlan3 rndis0 ncm0; do
        if is_sysfs_iface_up "$cand"; then
            up_cands="$up_cands $cand"
        fi
    done

    if [ -z "$up_cands" ]; then
        if is_sysfs_iface_up "wlan0" && ! is_wifi_client_sta "wlan0"; then
            if ip -4 -o addr show dev wlan0 up 2>/dev/null | grep -qE "inet (192\.168\.43\.|192\.168\.137\.)"; then
                printf '%s' "wlan0"
                return 0
            fi
        fi
        return 1
    fi

    if command -v iptables >/dev/null 2>&1; then
        tether_if="$(iptables -w -S tetherctrl_FORWARD 2>/dev/null | awk '
            /-i (ap|swlan|softap|wlan[0-9]|rndis|ncm)/ {
                for (i=1; i<=NF; i++) {
                    if ($i == "-i" && i+1 <= NF) {
                        print $(i+1);
                        exit;
                    }
                }
            }
        ')"
        if [ -n "$tether_if" ] && is_sysfs_iface_up "$tether_if" && ! is_wifi_client_sta "$tether_if"; then
            printf '%s' "$tether_if"
            return 0
        fi
    fi

    for cand in $up_cands; do
        if is_confirmed_tether_iface "$cand"; then
            printf '%s' "$cand"
            return 0
        fi
    done

    return 1
}

list_candidate_ifaces() {
    for p in /sys/class/net/*; do
        [ -e "$p" ] || continue
        name="${p##*/}"
        case "$name" in
            ap*|swlan*|softap*|wlan*|rndis*|ncm*|bt-pan*) printf '%s\n' "$name" ;;
        esac
    done
}

CAPS_CACHE_REV="2"

# Kiểm tra tính năng kernel (cache theo boot_id + phiên bản v2 -> chỉ chạy 1 lần mỗi lần boot)
check_capabilities() {
    boot_id="noboot"
    [ -r /proc/sys/kernel/random/boot_id ] && read -r boot_id < /proc/sys/kernel/random/boot_id 2>/dev/null || true

    if [ "${HSG_NO_CAPS_CACHE:-0}" != "1" ] && [ -r "$CAPS_CACHE_FILE" ]; then
        cached_bid=""
        cached_ver=""
        cached_rev=""
        # shellcheck disable=SC1090
        . "$CAPS_CACHE_FILE" 2>/dev/null || true
        if [ "$cached_bid" = "$boot_id" ] && [ "$cached_ver" = "$HSG_VERSION" ] && [ "$cached_rev" = "$CAPS_CACHE_REV" ] && [ -n "${CAP_DNSMASQ_V6:-}" ]; then
            return 0
        fi
    fi

    CAP_TC=0
    CAP_IPTABLES=0
    CAP_IP6TABLES=0
    CAP_IP6_NAT=0
    CAP_STRING=0
    CAP_STRING_ICASE=0
    CAP_CONNBYTES=0
    CAP_LENGTH=0
    CAP_HASHLIMIT=0
    CAP_CONNMARK=0
    CAP_MAC=0
    CAP_OWNER=0
    CAP_SETTINGS=0
    CAP_DNSMASQ=0
    CAP_DNSMASQ_V6=0
    CAP_CONNTRACK=0
    CAP_IP_MONITOR=0
    CAP_INOTIFYD=0
    CAP_DEVICE_CONFIG=0

    command -v tc >/dev/null 2>&1 && CAP_TC=1
    command -v iptables >/dev/null 2>&1 && CAP_IPTABLES=1
    command -v ip6tables >/dev/null 2>&1 && CAP_IP6TABLES=1
    command -v settings >/dev/null 2>&1 && CAP_SETTINGS=1
    command -v conntrack >/dev/null 2>&1 && CAP_CONNTRACK=1
    find_inotifyd_cmd >/dev/null 2>&1 && CAP_INOTIFYD=1
    if command -v ip >/dev/null 2>&1; then
        # ip monitor help trả mã thoát 255 trên iproute2/Android nên phải kiểm tra nội dung stdout/stderr
        if ip monitor help 2>&1 | grep -qi "monitor"; then
            CAP_IP_MONITOR=1
        fi
    fi

    if command -v cmd >/dev/null 2>&1; then
        if cmd device_config help 2>&1 | grep -qi "device_config" || cmd -l 2>/dev/null | grep -qx "device_config"; then
            CAP_DEVICE_CONFIG=1
        fi
    fi

    dbin="$(find_dnsmasq_bin 2>/dev/null || true)"
    if [ -n "$dbin" ]; then
        CAP_DNSMASQ=1
        dver="$("$dbin" --version 2>/dev/null || true)"
        case "$dver" in
            *no-IPv6*) CAP_DNSMASQ_V6=0 ;;
            *IPv6*) CAP_DNSMASQ_V6=1 ;;
            *) CAP_DNSMASQ_V6=0 ;;
        esac
    fi

    if [ "$CAP_IPTABLES" = "1" ]; then
        iptables -m string --help >/dev/null 2>&1 && CAP_STRING=1
        iptables -m string --help 2>/dev/null | grep -q -- "--icase" && CAP_STRING_ICASE=1
        iptables -m connbytes --help >/dev/null 2>&1 && CAP_CONNBYTES=1
        iptables -m length --help >/dev/null 2>&1 && CAP_LENGTH=1
        iptables -m hashlimit --help >/dev/null 2>&1 && CAP_HASHLIMIT=1
        iptables -m connmark --help >/dev/null 2>&1 && CAP_CONNMARK=1
        iptables -m mac --help >/dev/null 2>&1 && CAP_MAC=1
        iptables -m owner --help >/dev/null 2>&1 && CAP_OWNER=1
    fi

    if [ "$CAP_IP6TABLES" = "1" ]; then
        ip6tables -w -t nat -S OUTPUT >/dev/null 2>&1 && CAP_IP6_NAT=1
    fi

    if [ "${HSG_NO_CAPS_CACHE:-0}" != "1" ]; then
        ensure_data_dir
        cat > "$CAPS_CACHE_FILE" <<EOF
cached_bid="$boot_id"
cached_ver="$HSG_VERSION"
cached_rev="$CAPS_CACHE_REV"
CAP_TC=$CAP_TC
CAP_IPTABLES=$CAP_IPTABLES
CAP_IP6TABLES=$CAP_IP6TABLES
CAP_IP6_NAT=$CAP_IP6_NAT
CAP_STRING=$CAP_STRING
CAP_STRING_ICASE=$CAP_STRING_ICASE
CAP_CONNBYTES=$CAP_CONNBYTES
CAP_LENGTH=$CAP_LENGTH
CAP_HASHLIMIT=$CAP_HASHLIMIT
CAP_CONNMARK=$CAP_CONNMARK
CAP_MAC=$CAP_MAC
CAP_OWNER=$CAP_OWNER
CAP_SETTINGS=$CAP_SETTINGS
CAP_DNSMASQ=$CAP_DNSMASQ
CAP_DNSMASQ_V6=$CAP_DNSMASQ_V6
CAP_CONNTRACK=$CAP_CONNTRACK
CAP_IP_MONITOR=$CAP_IP_MONITOR
CAP_INOTIFYD=$CAP_INOTIFYD
CAP_DEVICE_CONFIG=$CAP_DEVICE_CONFIG
EOF
    fi
}

_HSG_CR="$(printf '\r')"

json_escape() {
    case "$1" in
        *'"'*|*'\\'*|*'	'*|*"$_HSG_CR"*|*'
'*)
            printf '%s' "$1" | sed 's/\\/\\\\/g; s/"/\\"/g; s/	/\\t/g' | tr -d '\r' | awk '{
                if (NR > 1) printf "\\n";
                printf "%s", $0;
            }'
            ;;
        *)
            printf '%s' "$1"
            ;;
    esac
}
