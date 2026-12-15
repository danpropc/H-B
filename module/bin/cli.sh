#!/system/bin/sh
# Hotspot Guard v1.1.0 - JSON CLI API for KernelSU WebUI and Terminal Control

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

# Đọc hostname của thiết bị kết nối từ file lease dnsmasq (nếu có)
find_hostname_by_mac() {
    target_mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    for f in /data/misc/dhcp/dnsmasq.leases /data/misc/apexdata/com.android.tethering/misc/dhcp/dnsmasq.leases /data/misc/net/dnsmasq.leases; do
        if [ -r "$f" ]; then
            hn="$(awk -v m="$target_mac" 'tolower($2)==m && $4!="*" {print $4; exit}' "$f" 2>/dev/null)"
            if [ -n "$hn" ]; then
                printf '%s' "$hn"
                return 0
            fi
        fi
    done
    printf ''
}

is_mac_in_list() {
    is_mac_in_csv "$1" "$2"
}

add_mac_to_list() {
    mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    list="$2"
    if is_mac_in_list "$mac" "$list"; then
        printf '%s' "$list"
    elif [ -z "$list" ]; then
        printf '%s' "$mac"
    else
        printf '%s,%s' "$list" "$mac"
    fi
}

remove_mac_from_list() {
    mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    list="$2"
    printf '%s' "$list" | tr ',' '\n' | awk -v m="$mac" 'NF && tolower($0)!=m { if (out != "") out = out ","; out = out $0 } END { printf "%s", out }'
}

# Liệt kê danh sách thiết bị đang kết nối vào Wi-Fi Hotspot dạng JSON array
emit_clients_json() {
    iface="$1"
    printf '['
    first=1
    neigh_out=""
    if [ -n "${HSG_MOCK_CLIENTS:-}" ]; then
        neigh_out="$(printf '%s\n' "$HSG_MOCK_CLIENTS" | awk 'NF>=2 {print $1, tolower($2), "REACHABLE"}')"
    elif [ -n "$iface" ] && command -v ip >/dev/null 2>&1; then
        neigh_out="$(ip -4 neigh show dev "$iface" 2>/dev/null | awk '$1 ~ /^[0-9]+\./ && $5 ~ /^[0-9a-fA-F:]+$/ && $6 != "FAILED" {print $1, tolower($5), $6}')"
        if [ -z "$neigh_out" ] && [ -r /proc/net/arp ]; then
            neigh_out="$(awk -v dev="$iface" 'NR>1 && $6==dev && $4!="00:00:00:00:00:00" {print $1, tolower($4), ($3=="0x2"?"REACHABLE":"STALE")}' /proc/net/arp 2>/dev/null)"
        fi
    fi

    if [ -n "$neigh_out" ]; then
        old_ifs="$IFS"
        IFS='
'
        for line in $neigh_out; do
            IFS="$old_ifs"
            set -- $line
            cip="$1"
            cmac="$2"
            cstate="$3"
            [ -n "$cip" ] && [ -n "$cmac" ] || { IFS='
'; continue; }
            chost="$(find_hostname_by_mac "$cmac")"
            cblk="false"
            cvip="false"
            is_mac_in_list "$cmac" "$BLOCKED_MACS" && cblk="true"
            is_mac_in_list "$cmac" "$WHITELIST_MACS" && cvip="true"

            custom_lim="false"
            lim_dl=-1
            lim_ul=-1
            cl_vals="$(get_client_limit "$cmac" 2>/dev/null || true)"
            if [ -n "$cl_vals" ]; then
                custom_lim="true"
                lim_dl="${cl_vals%% *}"
                lim_ul="${cl_vals##* }"
            fi

            [ "$first" = "0" ] && printf ','
            first=0
            printf '{"ip":"%s","mac":"%s","hostname":"%s","state":"%s","blocked":%s,"vip":%s,"custom_limit":%s,"limit_dl":%s,"limit_ul":%s}' \
                "$(json_escape "$cip")" \
                "$(json_escape "$cmac")" \
                "$(json_escape "$chost")" \
                "$(json_escape "$cstate")" \
                "$cblk" "$cvip" "$custom_lim" "$lim_dl" "$lim_ul"
            IFS='
'
        done
        IFS="$old_ifs"
    fi
    printf ']'
}

# Đếm số gói tin đã chặn & đã bóp từ iptables counters (gồm cả chuỗi HSG_DPI mới)
get_filter_counters() {
    BLOCKED_PKTS=0
    THROTTLED_PKTS=0
    if command -v iptables >/dev/null 2>&1; then
        b1="$(iptables -w -t filter -nvxL HSG_FWD_IN 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b2="$(iptables -w -t filter -nvxL HSG_DPI 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b3="$(iptables -w -t filter -nvxL HSG_DNS 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        t1="$(iptables -w -t mangle -nvxL HSG_MARK_THR 2>/dev/null | awk 'NR==3 {print $1+0}')"
        BLOCKED_PKTS=$((b1 + b2 + b3))
        THROTTLED_PKTS=$((t1 + 0))
    fi
    if [ "$FILTER_IPV6" = "1" ] && command -v ip6tables >/dev/null 2>&1; then
        b6_1="$(ip6tables -w -t filter -nvxL HSG_FWD_IN 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b6_2="$(ip6tables -w -t filter -nvxL HSG_DPI 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b6_3="$(ip6tables -w -t filter -nvxL HSG_DNS 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        t6_1="$(ip6tables -w -t mangle -nvxL HSG_MARK_THR 2>/dev/null | awk 'NR==3 {print $1+0}')"
        BLOCKED_PKTS=$((BLOCKED_PKTS + b6_1 + b6_2 + b6_3))
        THROTTLED_PKTS=$((THROTTLED_PKTS + t6_1))
    fi
}

wake_daemon() {
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        [ -n "$dpid" ] && kill -USR1 "$dpid" 2>/dev/null || true
    fi
}

cmd_status() {
    load_config
    check_capabilities

    cur_iface="${HSG_FORCE_IFACE:-$(detect_hotspot_iface 2>/dev/null || true)}"
    hotspot_active="false"
    rules_active="false"
    tx_bytes=0
    rx_bytes=0
    tc_dl_mode="none"
    tc_ul_mode="none"
    tc_thr_mode="none"

    if [ -n "$cur_iface" ]; then
        hotspot_active="true"
        [ -r "/sys/class/net/$cur_iface/statistics/tx_bytes" ] && read -r tx_bytes < "/sys/class/net/$cur_iface/statistics/tx_bytes" 2>/dev/null || tx_bytes=0
        [ -r "/sys/class/net/$cur_iface/statistics/rx_bytes" ] && read -r rx_bytes < "/sys/class/net/$cur_iface/statistics/rx_bytes" 2>/dev/null || rx_bytes=0
    fi

    if [ -f "$STATE_FILE" ]; then
        tc_dl_mode="$(awk -F'=' '$1=="TC_DL_MODE"{print $2}' "$STATE_FILE" 2>/dev/null)"
        tc_ul_mode="$(awk -F'=' '$1=="TC_UL_MODE"{print $2}' "$STATE_FILE" 2>/dev/null)"
        tc_thr_mode="$(awk -F'=' '$1=="TC_THR_MODE"{print $2}' "$STATE_FILE" 2>/dev/null)"
        [ -n "$cur_iface" ] && rules_active="true"
    fi

    daemon_running="false"
    daemon_mode="low_power_poll"
    [ -r "$DATA_DIR/daemon_mode" ] && read -r daemon_mode < "$DATA_DIR/daemon_mode" 2>/dev/null || true
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            daemon_running="true"
        fi
    fi

    dnsmasq_running="false"
    dnsmasq_err=""
    if is_dnsmasq_running; then
        dnsmasq_running="true"
    elif [ -r "$DNSMASQ_ERR_FILE" ]; then
        dnsmasq_err="$(head -n 1 "$DNSMASQ_ERR_FILE" 2>/dev/null || true)"
    fi
    hosts_count="$(count_hosts_entries)"

    get_filter_counters

    ifaces_json="["
    first_if=1
    for cif in $(list_candidate_ifaces 2>/dev/null); do
        [ "$first_if" = "0" ] && ifaces_json="${ifaces_json},"
        first_if=0
        ifaces_json="${ifaces_json}\"$(json_escape "$cif")\""
    done
    ifaces_json="${ifaces_json}]"

    clients_json="$(emit_clients_json "$cur_iface")"
    battery_json="$(sh "$MODDIR/bin/battery.sh" stats 2>/dev/null | tr -d '\n')"
    [ -n "$battery_json" ] || battery_json='{"capacity":0,"temp_c":0,"current_ma":0,"voltage_mv":0,"status":"Unknown","charge_ctrl_supported":false,"charge_throttle_supported":false,"charge_paused":false,"screen_sleep_active":false,"thermal_level":0}'

    printf '{'
    printf '"version":"1.6.0",'
    printf '"daemon_running":%s,' "$daemon_running"
    printf '"daemon_mode":"%s",' "$(json_escape "$daemon_mode")"
    printf '"dnsmasq_running":%s,' "$dnsmasq_running"
    printf '"dnsmasq_err":"%s",' "$(json_escape "$dnsmasq_err")"
    printf '"hosts_count":%s,' "$hosts_count"
    printf '"hotspot_active":%s,' "$hotspot_active"
    printf '"rules_active":%s,' "$rules_active"
    printf '"active_iface":"%s",' "$(json_escape "$cur_iface")"
    printf '"candidate_ifaces":%s,' "$ifaces_json"
    printf '"tc_modes":{"dl":"%s","ul":"%s","throttle":"%s"},' "$(json_escape "$tc_dl_mode")" "$(json_escape "$tc_ul_mode")" "$(json_escape "$tc_thr_mode")"
    printf '"stats":{"tx_bytes":%s,"rx_bytes":%s,"blocked_pkts":%s,"throttled_pkts":%s,"ts":%s},' \
        "$tx_bytes" "$rx_bytes" "$BLOCKED_PKTS" "$THROTTLED_PKTS" "$(date '+%s' 2>/dev/null || echo 0)"
    printf '"battery":%s,' "$battery_json"
    printf '"capabilities":{"tc":%s,"iptables":%s,"ip6tables":%s,"string":%s,"connbytes":%s,"hashlimit":%s,"connmark":%s,"mac":%s,"settings":%s,"dnsmasq":%s,"conntrack":%s},' \
        "$CAP_TC" "$CAP_IPTABLES" "$CAP_IP6TABLES" "$CAP_STRING" "$CAP_CONNBYTES" "$CAP_HASHLIMIT" "$CAP_CONNMARK" "$CAP_MAC" "$CAP_SETTINGS" "$CAP_DNSMASQ" "$CAP_CONNTRACK"
    printf '"config":{'
    printf '"ENABLED":%s,' "$ENABLED"
    printf '"HOTSPOT_IFACE":"%s",' "$(json_escape "$HOTSPOT_IFACE")"
    printf '"SPEED_LIMIT_ENABLED":%s,' "$SPEED_LIMIT_ENABLED"
    printf '"SPEED_LIMIT_SCOPE":"%s",' "$SPEED_LIMIT_SCOPE"
    printf '"DOWNLOAD_KBPS":%s,' "$DOWNLOAD_KBPS"
    printf '"UPLOAD_KBPS":%s,' "$UPLOAD_KBPS"
    printf '"THROTTLE_KBPS":%s,' "$THROTTLE_KBPS"
    printf '"APP_TIKTOK":"%s",' "$APP_TIKTOK"
    printf '"APP_YOUTUBE":"%s",' "$APP_YOUTUBE"
    printf '"APP_FACEBOOK":"%s",' "$APP_FACEBOOK"
    printf '"APP_INSTAGRAM":"%s",' "$APP_INSTAGRAM"
    printf '"APP_NETFLIX":"%s",' "$APP_NETFLIX"
    printf '"APP_TWITCH":"%s",' "$APP_TWITCH"
    printf '"APP_SHOPEE_LIVE":"%s",' "$APP_SHOPEE_LIVE"
    printf '"APP_BILIBILI":"%s",' "$APP_BILIBILI"
    printf '"CUSTOM_DOMAINS":"%s",' "$(json_escape "$CUSTOM_DOMAINS")"
    printf '"CUSTOM_DOMAINS_MODE":"%s",' "$CUSTOM_DOMAINS_MODE"
    printf '"ADBLOCK_HOSTS_ENABLED":%s,' "$ADBLOCK_HOSTS_ENABLED"
    printf '"UPSTREAM_DNS":"%s",' "$(json_escape "$UPSTREAM_DNS")"
    printf '"BLOCK_IPV6_DNS":%s,' "$BLOCK_IPV6_DNS"
    printf '"BLOCK_QUIC":%s,' "$BLOCK_QUIC"
    printf '"BLOCK_DOT":%s,' "$BLOCK_DOT"
    printf '"FILTER_IPV6":%s,' "$FILTER_IPV6"
    printf '"DISABLE_TETHER_OFFLOAD":%s,' "$DISABLE_TETHER_OFFLOAD"
    printf '"BLOCK_LOCAL_APPS":%s,' "$BLOCK_LOCAL_APPS"
    printf '"BLOCKED_MACS":"%s",' "$(json_escape "$BLOCKED_MACS")"
    printf '"WHITELIST_MACS":"%s",' "$(json_escape "$WHITELIST_MACS")"
    printf '"CLIENT_LIMITS":"%s",' "$(json_escape "$CLIENT_LIMITS")"
    printf '"POLL_INTERVAL":%s,' "$POLL_INTERVAL"
    printf '"BAT_OPT_ENABLED":%s,' "$BAT_OPT_ENABLED"
    printf '"BAT_PROFILE":"%s",' "$BAT_PROFILE"
    printf '"BAT_AGGRESSIVE_DOZE":%s,' "$BAT_AGGRESSIVE_DOZE"
    printf '"BAT_CPU_POWER_CAP":%s,' "$BAT_CPU_POWER_CAP"
    printf '"BAT_DISABLE_BG_SCAN":%s,' "$BAT_DISABLE_BG_SCAN"
    printf '"BAT_REFRESH_60HZ":%s,' "$BAT_REFRESH_60HZ"
    printf '"BAT_APP_STANDBY_RESTRICT":%s,' "$BAT_APP_STANDBY_RESTRICT"
    printf '"BAT_GMS_DOZE":%s,' "$BAT_GMS_DOZE"
    printf '"BAT_HOTSPOT_SAVER":%s,' "$BAT_HOTSPOT_SAVER"
    printf '"BAT_ALWAYS_BATTERY_SAVER":%s,' "$BAT_ALWAYS_BATTERY_SAVER"
    printf '"BAT_SCREEN_OFF_SLEEP":%s,' "$BAT_SCREEN_OFF_SLEEP"
    printf '"BAT_CHARGE_LIMIT_ENABLED":%s,' "$BAT_CHARGE_LIMIT_ENABLED"
    printf '"BAT_CHARGE_LIMIT_PCT":%s,' "$BAT_CHARGE_LIMIT_PCT"
    printf '"BAT_THERMAL_GUARD":%s,' "$BAT_THERMAL_GUARD"
    printf '"BAT_MAX_TEMP_C":%s,' "$BAT_MAX_TEMP_C"
    printf '"BAT_THERMAL_PAUSE_CHARGE":%s,' "$BAT_THERMAL_PAUSE_CHARGE"
    printf '"BAT_THERMAL_KEEP_CHARGING":%s,' "$BAT_THERMAL_KEEP_CHARGING"
    printf '"BAT_THERMAL_60HZ":%s' "$BAT_THERMAL_60HZ"
    printf '},'
    printf '"clients":%s' "$clients_json"
    printf '}\n'
}

ensure_daemon_running() {
    [ "${HSG_DRY_RUN:-0}" = "1" ] && return 0
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            kill -USR1 "$dpid" 2>/dev/null || true
            return 0
        fi
    fi
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
    else
        nohup sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
    fi
}

cmd_save_config_b64() {
    b64="$1"
    [ -n "$b64" ] || { echo '{"ok":false,"error":"empty payload"}'; exit 1; }
    ensure_data_dir
    tmp_in="$DATA_DIR/.cfg_in.$$"
    if printf '%s' "$b64" | base64 -d > "$tmp_in" 2>/dev/null; then
        load_config
        bat_prev="${BAT_OPT_ENABLED}:${BAT_PROFILE}:${BAT_AGGRESSIVE_DOZE}:${BAT_CPU_POWER_CAP}:${BAT_DISABLE_BG_SCAN}:${BAT_REFRESH_60HZ}:${BAT_APP_STANDBY_RESTRICT}:${BAT_GMS_DOZE}:${BAT_HOTSPOT_SAVER}:${BAT_CHARGE_LIMIT_ENABLED}:${BAT_CHARGE_LIMIT_PCT}:${BAT_THERMAL_GUARD}:${BAT_MAX_TEMP_C}:${BAT_THERMAL_PAUSE_CHARGE}:${BAT_THERMAL_60HZ}"
        while IFS='=' read -r key val; do
            case "$key" in
                ''|'#'*) continue ;;
            esac
            key="$(printf '%s' "$key" | tr -d ' \t\r')"
            val="$(printf '%s' "$val" | tr -d '\r')"
            case "$key" in
                ENABLED) ENABLED="$(sanitize_bool "$val")" ;;
                HOTSPOT_IFACE) HOTSPOT_IFACE="$(sanitize_iface "$val")" ;;
                SPEED_LIMIT_ENABLED) SPEED_LIMIT_ENABLED="$(sanitize_bool "$val")" ;;
                SPEED_LIMIT_SCOPE) SPEED_LIMIT_SCOPE="$(sanitize_scope "$val")" ;;
                DOWNLOAD_KBPS) DOWNLOAD_KBPS="$(sanitize_int "$val" 5000)" ;;
                UPLOAD_KBPS) UPLOAD_KBPS="$(sanitize_int "$val" 2000)" ;;
                THROTTLE_KBPS) THROTTLE_KBPS="$(sanitize_int "$val" 300)" ;;
                APP_TIKTOK) APP_TIKTOK="$(sanitize_mode "$val")" ;;
                APP_YOUTUBE) APP_YOUTUBE="$(sanitize_mode "$val")" ;;
                APP_FACEBOOK) APP_FACEBOOK="$(sanitize_mode "$val")" ;;
                APP_INSTAGRAM) APP_INSTAGRAM="$(sanitize_mode "$val")" ;;
                APP_NETFLIX) APP_NETFLIX="$(sanitize_mode "$val")" ;;
                APP_TWITCH) APP_TWITCH="$(sanitize_mode "$val")" ;;
                APP_SHOPEE_LIVE) APP_SHOPEE_LIVE="$(sanitize_mode "$val")" ;;
                APP_BILIBILI) APP_BILIBILI="$(sanitize_mode "$val")" ;;
                CUSTOM_DOMAINS) CUSTOM_DOMAINS="$(sanitize_domains "$val")" ;;
                CUSTOM_DOMAINS_MODE)
                    case "$val" in
                        throttle|block) CUSTOM_DOMAINS_MODE="$val" ;;
                        *) CUSTOM_DOMAINS_MODE="block" ;;
                    esac
                    ;;
                ADBLOCK_HOSTS_ENABLED) ADBLOCK_HOSTS_ENABLED="$(sanitize_bool "$val")" ;;
                UPSTREAM_DNS) UPSTREAM_DNS="$(sanitize_dns_list "$val")" ;;
                BLOCK_IPV6_DNS) BLOCK_IPV6_DNS="$(sanitize_bool "$val")" ;;
                BLOCK_QUIC) BLOCK_QUIC="$(sanitize_bool "$val")" ;;
                BLOCK_DOT) BLOCK_DOT="$(sanitize_bool "$val")" ;;
                FILTER_IPV6) FILTER_IPV6="$(sanitize_bool "$val")" ;;
                DISABLE_TETHER_OFFLOAD) DISABLE_TETHER_OFFLOAD="$(sanitize_bool "$val")" ;;
                BLOCK_LOCAL_APPS) BLOCK_LOCAL_APPS="$(sanitize_bool "$val")" ;;
                BLOCKED_MACS) BLOCKED_MACS="$(sanitize_macs "$val")" ;;
                WHITELIST_MACS) WHITELIST_MACS="$(sanitize_macs "$val")" ;;
                CLIENT_LIMITS) CLIENT_LIMITS="$(sanitize_client_limits "$val")" ;;
                POLL_INTERVAL) POLL_INTERVAL="$(sanitize_int "$val" 10)" ;;
                BAT_OPT_ENABLED) BAT_OPT_ENABLED="$(sanitize_bool "$val")" ;;
                BAT_PROFILE)
                    case "$val" in balanced|extreme) BAT_PROFILE="$val" ;; *) BAT_PROFILE="extreme" ;; esac ;;
                BAT_AGGRESSIVE_DOZE) BAT_AGGRESSIVE_DOZE="$(sanitize_bool "$val")" ;;
                BAT_CPU_POWER_CAP) BAT_CPU_POWER_CAP="$(sanitize_bool "$val")" ;;
                BAT_DISABLE_BG_SCAN) BAT_DISABLE_BG_SCAN="$(sanitize_bool "$val")" ;;
                BAT_REFRESH_60HZ) BAT_REFRESH_60HZ="$(sanitize_bool "$val")" ;;
                BAT_APP_STANDBY_RESTRICT) BAT_APP_STANDBY_RESTRICT="$(sanitize_bool "$val")" ;;
                BAT_GMS_DOZE) BAT_GMS_DOZE="$(sanitize_bool "$val")" ;;
                BAT_HOTSPOT_SAVER) BAT_HOTSPOT_SAVER="$(sanitize_bool "$val")" ;;
                BAT_CHARGE_LIMIT_ENABLED) BAT_CHARGE_LIMIT_ENABLED="$(sanitize_bool "$val")" ;;
                BAT_CHARGE_LIMIT_PCT)
                    BAT_CHARGE_LIMIT_PCT="$(sanitize_int "$val" 80)"
                    if [ "$BAT_CHARGE_LIMIT_PCT" -lt 60 ]; then BAT_CHARGE_LIMIT_PCT=60; fi
                    if [ "$BAT_CHARGE_LIMIT_PCT" -gt 95 ]; then BAT_CHARGE_LIMIT_PCT=95; fi
                    ;;
                BAT_THERMAL_GUARD) BAT_THERMAL_GUARD="$(sanitize_bool "$val")" ;;
                BAT_MAX_TEMP_C)
                    BAT_MAX_TEMP_C="$(sanitize_int "$val" 38)"
                    if [ "$BAT_MAX_TEMP_C" -lt 35 ]; then BAT_MAX_TEMP_C=35; fi
                    if [ "$BAT_MAX_TEMP_C" -gt 44 ]; then BAT_MAX_TEMP_C=44; fi
                    ;;
                BAT_THERMAL_PAUSE_CHARGE) BAT_THERMAL_PAUSE_CHARGE="$(sanitize_bool "$val")" ;;
                BAT_THERMAL_60HZ) BAT_THERMAL_60HZ="$(sanitize_bool "$val")" ;;
            esac
        done < "$tmp_in"
        rm -f "$tmp_in"
        write_current_config
        log_msg "Đã lưu cấu hình mới từ WebUI."
        sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
        bat_now="${BAT_OPT_ENABLED}:${BAT_PROFILE}:${BAT_AGGRESSIVE_DOZE}:${BAT_CPU_POWER_CAP}:${BAT_DISABLE_BG_SCAN}:${BAT_REFRESH_60HZ}:${BAT_APP_STANDBY_RESTRICT}:${BAT_GMS_DOZE}:${BAT_HOTSPOT_SAVER}:${BAT_CHARGE_LIMIT_ENABLED}:${BAT_CHARGE_LIMIT_PCT}:${BAT_THERMAL_GUARD}:${BAT_MAX_TEMP_C}:${BAT_THERMAL_PAUSE_CHARGE}:${BAT_THERMAL_60HZ}"
        if [ "$bat_now" != "$bat_prev" ]; then
            sh "$MODDIR/bin/battery.sh" apply >/dev/null 2>&1
        fi
        ensure_daemon_running
        echo '{"ok":true}'
    else
        rm -f "$tmp_in"
        echo '{"ok":false,"error":"base64 decode failed"}'
        exit 1
    fi
}

cmd_client_action() {
    action="$1"
    mac="$(sanitize_macs "$2" | cut -d',' -f1)"
    [ -n "$mac" ] || { echo '{"ok":false,"error":"invalid mac"}'; exit 1; }
    load_config
    case "$action" in
        block)
            WHITELIST_MACS="$(remove_mac_from_list "$mac" "$WHITELIST_MACS")"
            BLOCKED_MACS="$(add_mac_to_list "$mac" "$BLOCKED_MACS")"
            log_msg "Đã chặn thiết bị MAC: $mac"
            ;;
        unblock)
            BLOCKED_MACS="$(remove_mac_from_list "$mac" "$BLOCKED_MACS")"
            log_msg "Đã bỏ chặn thiết bị MAC: $mac"
            ;;
        vip)
            BLOCKED_MACS="$(remove_mac_from_list "$mac" "$BLOCKED_MACS")"
            WHITELIST_MACS="$(add_mac_to_list "$mac" "$WHITELIST_MACS")"
            log_msg "Đã thêm thiết bị VIP bỏ qua giới hạn: $mac"
            ;;
        unvip)
            WHITELIST_MACS="$(remove_mac_from_list "$mac" "$WHITELIST_MACS")"
            log_msg "Đã gỡ quyền VIP của thiết bị: $mac"
            ;;
        *)
            echo '{"ok":false,"error":"unknown client action"}'
            exit 1
            ;;
    esac
    write_current_config
    sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
    echo '{"ok":true}'
}

cmd_client_limit() {
    sub="$1"
    mac="$(sanitize_macs "$2" | cut -d',' -f1)"
    [ -n "$mac" ] || { echo '{"ok":false,"error":"invalid mac"}'; exit 1; }
    load_config
    case "$sub" in
        set)
            dl="$(sanitize_int "$3" 0)"
            ul="$(sanitize_int "$4" 0)"
            BLOCKED_MACS="$(remove_mac_from_list "$mac" "$BLOCKED_MACS")"
            WHITELIST_MACS="$(remove_mac_from_list "$mac" "$WHITELIST_MACS")"
            set_client_limit_entry "$mac" "$dl" "$ul"
            log_msg "Đặt tốc độ riêng cho $mac: DL=${dl}k UL=${ul}k"
            ;;
        clear)
            remove_client_limit_entry "$mac"
            log_msg "Đã gỡ tốc độ riêng của thiết bị $mac (quay về mặc định)"
            ;;
        *)
            echo '{"ok":false,"error":"unknown client-limit action"}'
            exit 1
            ;;
    esac
    write_current_config
    sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
    echo '{"ok":true}'
}

cmd_logs() {
    ensure_data_dir
    if [ -f "$LOG_FILE" ]; then
        tail -n 120 "$LOG_FILE"
    else
        echo "Chưa có nhật ký hoạt động."
    fi
}

cmd_clear_logs() {
    ensure_data_dir
    : > "$LOG_FILE"
    log_msg "Đã xóa nhật ký theo yêu cầu người dùng."
    echo '{"ok":true}'
}

cmd_restart_daemon() {
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        [ -n "$dpid" ] && kill "$dpid" 2>/dev/null
        rm -f "$PID_FILE"
    fi
    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
    else
        nohup sh "$MODDIR/bin/daemon.sh" </dev/null >/dev/null 2>&1 &
    fi
    sleep 1
    echo '{"ok":true}'
}

case "$1" in
    status) cmd_status ;;
    save-config) cmd_save_config_b64 "$2" ;;
    apply)
        sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1
        ensure_daemon_running
        echo '{"ok":true}'
        ;;
    clear)
        sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1
        echo '{"ok":true}'
        ;;
    client) cmd_client_action "$2" "$3" ;;
    client-limit) cmd_client_limit "$2" "$3" "$4" "$5" ;;
    battery-apply)
        sh "$MODDIR/bin/battery.sh" apply >/dev/null 2>&1
        ensure_daemon_running
        echo '{"ok":true}'
        ;;
    battery-restore)
        sh "$MODDIR/bin/battery.sh" restore >/dev/null 2>&1
        echo '{"ok":true}'
        ;;
    logs) cmd_logs ;;
    clear-logs) cmd_clear_logs ;;
    restart-daemon) cmd_restart_daemon ;;
    *)
        echo "Usage: $0 {status|save-config <b64>|apply|clear|client|client-limit|battery-apply|battery-restore|logs|clear-logs|restart-daemon}" >&2
        exit 1
        ;;
esac
