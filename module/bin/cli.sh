#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - JSON CLI API for KernelSU WebUI and Terminal Control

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

add_csv_item() {
    item="$1"
    list="$2"
    case ",$list," in
        *",$item,"*) printf '%s' "$list" ;;
        *)
            if [ -z "$list" ]; then printf '%s' "$item"; else printf '%s,%s' "$list" "$item"; fi
            ;;
    esac
}

remove_csv_item() {
    item="$1"
    list="$2"
    printf '%s' "$list" | tr ',' '\n' | awk -v d="$item" 'NF && $0!=d { if (out != "") out = out ","; out = out $0 } END { printf "%s", out }'
}

# Liệt kê danh sách thiết bị đang kết nối vào Wi-Fi Hotspot (kết hợp ip neigh + /proc/net/arp + dnsmasq.leases + aliases)
emit_clients_json() {
    iface="$1"
    printf '['
    first=1
    neigh_out=""
    if [ -n "${HSG_MOCK_CLIENTS:-}" ]; then
        neigh_out="$(printf '%s\n' "$HSG_MOCK_CLIENTS" | awk 'NF>=2 {print $1, tolower($2), "REACHABLE"}')"
    elif [ -n "$iface" ]; then
        if command -v ip >/dev/null 2>&1; then
            neigh_out="$(ip -4 neigh show dev "$iface" 2>/dev/null | awk '$1 ~ /^[0-9]+\./ && $5 ~ /^[0-9a-fA-F:]+$/ && $6 != "FAILED" {print $1, tolower($5), $6}')"
        fi
        if [ -r /proc/net/arp ]; then
            arp_out="$(awk -v dev="$iface" 'NR>1 && $6==dev && $4!="00:00:00:00:00:00" {print $1, tolower($4), ($3=="0x2"?"REACHABLE":"STALE")}' /proc/net/arp 2>/dev/null)"
            if [ -n "$arp_out" ]; then
                neigh_out="$(printf '%s\n%s\n' "$neigh_out" "$arp_out" | awk 'NF>=3 && !seen[$2]++ {print $1, $2, $3}')"
            fi
        fi
        # Bổ sung thiết bị từ DHCP lease (nếu ARP tạm nghỉ)
        for lf in /data/misc/dhcp/dnsmasq.leases /data/misc/apexdata/com.android.tethering/misc/dhcp/dnsmasq.leases /data/misc/net/dnsmasq.leases; do
            if [ -r "$lf" ]; then
                lease_out="$(awk 'NF>=4 && $3 ~ /^[0-9]+\./ && $2 ~ /^[0-9a-fA-F:]+$/ {print $3, tolower($2), "DHCP_LEASE"}' "$lf" 2>/dev/null)"
                if [ -n "$lease_out" ]; then
                    neigh_out="$(printf '%s\n%s\n' "$neigh_out" "$lease_out" | awk 'NF>=3 && !seen[$2]++ {print $1, $2, $3}')"
                fi
            fi
        done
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
            calias="$(get_client_alias "$cmac" 2>/dev/null || true)"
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
            printf '{"ip":"%s","mac":"%s","hostname":"%s","alias":"%s","state":"%s","blocked":%s,"vip":%s,"custom_limit":%s,"limit_dl":%s,"limit_ul":%s}' \
                "$(json_escape "$cip")" \
                "$(json_escape "$cmac")" \
                "$(json_escape "$chost")" \
                "$(json_escape "$calias")" \
                "$(json_escape "$cstate")" \
                "$cblk" "$cvip" "$custom_lim" "$lim_dl" "$lim_ul"
            IFS='
'
        done
        IFS="$old_ifs"
    fi
    printf ']'
}

# Đếm số gói tin đã chặn & đã bóp siêu nhẹ (1 lần iptables-save -c thay vì 8 fork iptables)
get_filter_counters() {
    BLOCKED_PKTS=0
    THROTTLED_PKTS=0
    [ "${1:-false}" = "true" ] || return 0
    if command -v iptables-save >/dev/null 2>&1; then
        c4="$(iptables-save -c 2>/dev/null | awk '
            /^\*filter$/ { tbl="f"; next }
            /^\*mangle$/ { tbl="m"; next }
            /^\*/ { tbl=""; next }
            tbl=="f" && /^\[[0-9]+:[0-9]+\] -A HSG_(FWD_IN|DPI|DNS) / && ($0 ~ / -j (DROP|REJECT)($| )/) {
                s = substr($1, 2); sub(/:.*/, "", s); b += s + 0;
            }
            tbl=="m" && /^\[[0-9]+:[0-9]+\] -A HSG_MARK_THR / && !tm {
                s = substr($1, 2); sub(/:.*/, "", s); t += s + 0; tm = 1;
            }
            END { printf "%d %d", b + 0, t + 0 }
        ')"
        BLOCKED_PKTS="${c4%% *}"
        THROTTLED_PKTS="${c4##* }"
    elif command -v iptables >/dev/null 2>&1; then
        b1="$(iptables -w -t filter -nvxL HSG_FWD_IN 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b2="$(iptables -w -t filter -nvxL HSG_DPI 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        b3="$(iptables -w -t filter -nvxL HSG_DNS 2>/dev/null | awk 'NR>2 && ($3=="DROP" || $3=="REJECT") {s+=$1} END {print s+0}')"
        t1="$(iptables -w -t mangle -nvxL HSG_MARK_THR 2>/dev/null | awk 'NR==3 {print $1+0}')"
        BLOCKED_PKTS=$((b1 + b2 + b3))
        THROTTLED_PKTS=$((t1 + 0))
    fi
    if [ "$FILTER_IPV6" = "1" ] && command -v ip6tables-save >/dev/null 2>&1; then
        c6="$(ip6tables-save -c 2>/dev/null | awk '
            /^\*filter$/ { tbl="f"; next }
            /^\*mangle$/ { tbl="m"; next }
            /^\*/ { tbl=""; next }
            tbl=="f" && /^\[[0-9]+:[0-9]+\] -A HSG_(FWD_IN|DPI|DNS) / && ($0 ~ / -j (DROP|REJECT)($| )/) {
                s = substr($1, 2); sub(/:.*/, "", s); b += s + 0;
            }
            tbl=="m" && /^\[[0-9]+:[0-9]+\] -A HSG_MARK_THR / && !tm {
                s = substr($1, 2); sub(/:.*/, "", s); t += s + 0; tm = 1;
            }
            END { printf "%d %d", b + 0, t + 0 }
        ')"
        BLOCKED_PKTS=$((BLOCKED_PKTS + ${c6%% *}))
        THROTTLED_PKTS=$((THROTTLED_PKTS + ${c6##* }))
    fi
}

# Đọc thông số pin & Thermal Guard 100% pure-shell (0 fork, không spawn thêm battery.sh!)
emit_battery_json_inline() {
    bdir="${HSG_BAT_DIR:-/sys/class/power_supply/battery}"
    cap=0; temp_tenths=0; curr_ua=0; volt_uv=0; bstatus="Unknown"
    charge_ctrl="false"; charge_throttle="false"; charge_paused="false"
    screen_sleep="false"; hs_cool="false"; thermal_lvl=0

    [ -r "$bdir/capacity" ] && read -r cap < "$bdir/capacity" 2>/dev/null || cap=0
    [ -r "$bdir/temp" ] && read -r temp_tenths < "$bdir/temp" 2>/dev/null || temp_tenths=0
    [ -r "$bdir/current_now" ] && read -r curr_ua < "$bdir/current_now" 2>/dev/null || curr_ua=0
    [ -r "$bdir/voltage_now" ] && read -r volt_uv < "$bdir/voltage_now" 2>/dev/null || volt_uv=0
    [ -r "$bdir/status" ] && read -r bstatus < "$bdir/status" 2>/dev/null || bstatus="Unknown"

    for _cn in "${HSG_MOCK_CHG_NODE:-}" /sys/class/oplus_chg/battery/mmi_charging_enable /sys/class/power_supply/battery/mmi_charging_enable /sys/class/power_supply/battery/charging_enabled /sys/class/power_supply/battery/input_suspend; do
        if [ -n "$_cn" ] && { [ -n "${HSG_MOCK_CHG_NODE:-}" ] || [ -w "$_cn" ]; }; then
            charge_ctrl="true"; break
        fi
    done
    for _tn in "${HSG_MOCK_COOLDOWN_NODE:-}" "${HSG_MOCK_CURR_NODE:-}" /sys/class/oplus_chg/battery/cool_down /sys/class/power_supply/battery/cool_down /sys/class/oplus_chg/battery/bcc_current /sys/class/power_supply/battery/constant_charge_current_max /sys/class/power_supply/usb/current_max /sys/class/power_supply/usb/input_current_limit; do
        if [ -n "$_tn" ] && { [ -n "${HSG_MOCK_COOLDOWN_NODE:-}" ] || [ -n "${HSG_MOCK_CURR_NODE:-}" ] || [ -w "$_tn" ]; }; then
            charge_throttle="true"; break
        fi
    done

    if [ -f "$DATA_DIR/.bat_charge_paused" ] || [ -f "$DATA_DIR/.thermal_chg_paused" ]; then
        charge_paused="true"
    fi
    [ -f "$DATA_DIR/.screen_sleep" ] && screen_sleep="true"
    [ -f "$DATA_DIR/.hotspot_cool_active" ] && hs_cool="true"
    [ -r "$DATA_DIR/thermal_level" ] && read -r thermal_lvl < "$DATA_DIR/thermal_level" 2>/dev/null || thermal_lvl=0

    hs_chg=0
    if [ "$HOTSPOT_COOL_MODE" = "1" ] && { [ -f "$HOTSPOT_ACTIVE_FLAG" ] || [ "$hs_cool" = "true" ]; }; then
        case "$bstatus" in
            Charging|"Not charging"|Full) hs_chg=1 ;;
        esac
    fi
    compute_thermal_thresholds "$BAT_MAX_TEMP_T" "$hs_chg"
    eff_c="$((TH_EFF_T / 10)).$((TH_EFF_T % 10))"

    case "$curr_ua" in ''|*[!0-9-]*) curr_ua=0 ;; esac
    if [ "$curr_ua" -gt 20000 ] || [ "$curr_ua" -lt -20000 ]; then
        curr_ma=$((curr_ua / 1000))
    else
        curr_ma="$curr_ua"
    fi
    case "$temp_tenths" in ''|*[!0-9-]*) temp_tenths=0 ;; esac
    _tabs="$temp_tenths"; _tsign=""
    if [ "$_tabs" -lt 0 ]; then _tsign="-"; _tabs=$(( -_tabs )); fi
    temp_c="${_tsign}$((_tabs / 10)).$((_tabs % 10))"
    case "$volt_uv" in ''|*[!0-9-]*) volt_uv=0 ;; esac
    if [ "$volt_uv" -gt 100000 ]; then
        volt_mv=$((volt_uv / 1000))
    else
        volt_mv="$volt_uv"
    fi

    printf '{"capacity":%s,"temp_c":%s,"current_ma":%s,"voltage_mv":%s,"status":"%s","charge_ctrl_supported":%s,"charge_throttle_supported":%s,"charge_paused":%s,"screen_sleep_active":%s,"hotspot_cool_active":%s,"hotspot_charging_shift":%s,"effective_max_temp_c":%s,"thermal_level":%s}' \
        "${cap:-0}" "${temp_c:-0.0}" "${curr_ma:-0}" "${volt_mv:-0}" "$(json_escape "$bstatus")" \
        "$charge_ctrl" "$charge_throttle" "$charge_paused" "$screen_sleep" "$hs_cool" \
        "$([ "$hs_chg" = "1" ] && printf 'true' || printf 'false')" "$eff_c" "${thermal_lvl:-0}"
}

is_bg_applying() {
    [ -r "$APPLYING_FLAG" ] || return 1
    read -r _apid < "$APPLYING_FLAG" 2>/dev/null || _apid=""
    if [ -n "$_apid" ] && kill -0 "$_apid" 2>/dev/null; then
        return 0
    fi
    rm -f "$APPLYING_FLAG" 2>/dev/null
    return 1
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

    if [ -r "$STATE_FILE" ]; then
        while IFS='=' read -r _sk _sv; do
            case "$_sk" in
                TC_DL_MODE) tc_dl_mode="$_sv" ;;
                TC_UL_MODE) tc_ul_mode="$_sv" ;;
                TC_THR_MODE) tc_thr_mode="$_sv" ;;
            esac
        done < "$STATE_FILE"
        [ -n "$cur_iface" ] && rules_active="true"
    fi

    daemon_running="false"
    daemon_mode="event_driven"
    [ -r "$DATA_DIR/daemon_mode" ] && read -r daemon_mode < "$DATA_DIR/daemon_mode" 2>/dev/null || true
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            daemon_running="true"
        fi
    fi

    applying_now="false"
    is_bg_applying && applying_now="true"

    dnsmasq_running="false"
    dnsmasq_err=""
    if is_dnsmasq_running; then
        dnsmasq_running="true"
    elif [ -r "$DNSMASQ_ERR_FILE" ]; then
        read -r dnsmasq_err < "$DNSMASQ_ERR_FILE" 2>/dev/null || dnsmasq_err=""
    fi

    adblock_local_active="false"
    if [ -f "$LOCAL_DNS_FLAG" ] && [ "$dnsmasq_running" = "true" ]; then
        adblock_local_active="true"
    fi

    pmode="$(get_private_dns_mode)"
    pdns_strict="false"
    [ "$pmode" = "hostname" ] && pdns_strict="true"

    hosts_count="$(count_hosts_entries)"
    base_adblock_count="$(count_base_adblock_entries)"

    get_filter_counters "$hotspot_active"

    ifaces_json="["
    first_if=1
    for cif in $(list_candidate_ifaces 2>/dev/null); do
        [ "$first_if" = "0" ] && ifaces_json="${ifaces_json},"
        first_if=0
        ifaces_json="${ifaces_json}\"$(json_escape "$cif")\""
    done
    ifaces_json="${ifaces_json}]"

    clients_json="$(emit_clients_json "$cur_iface")"
    aliases_json="$(emit_aliases_json)"
    battery_json="$(emit_battery_json_inline)"

    printf '{'
    printf '"version":"%s",' "$HSG_VERSION"
    printf '"brand":"H&B",'
    printf '"applying":%s,' "$applying_now"
    printf '"daemon_running":%s,' "$daemon_running"
    printf '"daemon_mode":"%s",' "$(json_escape "$daemon_mode")"
    printf '"dnsmasq_running":%s,' "$dnsmasq_running"
    printf '"dnsmasq_err":"%s",' "$(json_escape "$dnsmasq_err")"
    printf '"adblock_local_active":%s,' "$adblock_local_active"
    printf '"private_dns_mode":"%s",' "$(json_escape "$pmode")"
    printf '"private_dns_strict":%s,' "$pdns_strict"
    printf '"hosts_count":%s,' "$hosts_count"
    printf '"base_adblock_count":%s,' "$base_adblock_count"
    printf '"hotspot_active":%s,' "$hotspot_active"
    printf '"rules_active":%s,' "$rules_active"
    printf '"active_iface":"%s",' "$(json_escape "$cur_iface")"
    printf '"candidate_ifaces":%s,' "$ifaces_json"
    printf '"tc_modes":{"dl":"%s","ul":"%s","throttle":"%s"},' "$(json_escape "$tc_dl_mode")" "$(json_escape "$tc_ul_mode")" "$(json_escape "$tc_thr_mode")"
    printf '"stats":{"tx_bytes":%s,"rx_bytes":%s,"blocked_pkts":%s,"throttled_pkts":%s,"ts":%s},' \
        "$tx_bytes" "$rx_bytes" "$BLOCKED_PKTS" "$THROTTLED_PKTS" "$(date '+%s' 2>/dev/null || echo 0)"
    printf '"battery":%s,' "$battery_json"
    printf '"capabilities":{"tc":%s,"iptables":%s,"ip6tables":%s,"ip6_nat":%s,"string":%s,"connbytes":%s,"hashlimit":%s,"connmark":%s,"mac":%s,"owner":%s,"settings":%s,"dnsmasq":%s,"dnsmasq_v6":%s,"conntrack":%s,"inotifyd":%s,"device_config":%s},' \
        "$CAP_TC" "$CAP_IPTABLES" "$CAP_IP6TABLES" "$CAP_IP6_NAT" "$CAP_STRING" "$CAP_CONNBYTES" "$CAP_HASHLIMIT" "$CAP_CONNMARK" "$CAP_MAC" "$CAP_OWNER" "$CAP_SETTINGS" "$CAP_DNSMASQ" "$CAP_DNSMASQ_V6" "$CAP_CONNTRACK" "$CAP_INOTIFYD" "$CAP_DEVICE_CONFIG"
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
    printf '"ADBLOCK_LOCAL_ENABLED":%s,' "$ADBLOCK_LOCAL_ENABLED"
    printf '"ADBLOCK_HOSTS_ENABLED":%s,' "$ADBLOCK_HOSTS_ENABLED"
    printf '"ADBLOCK_CUSTOM_DOMAINS":"%s",' "$(json_escape "$ADBLOCK_CUSTOM_DOMAINS")"
    printf '"ADBLOCK_CUSTOM_DISABLED":"%s",' "$(json_escape "$ADBLOCK_CUSTOM_DISABLED")"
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
    printf '"BAT_APP_STANDBY_RESTRICT":%s,' "$BAT_APP_STANDBY_RESTRICT"
    printf '"BAT_GMS_DOZE":%s,' "$BAT_GMS_DOZE"
    printf '"HOTSPOT_COOL_MODE":%s,' "$HOTSPOT_COOL_MODE"
    printf '"BAT_HOTSPOT_SAVER":%s,' "$BAT_HOTSPOT_SAVER"
    printf '"BAT_ALWAYS_BATTERY_SAVER":%s,' "$BAT_ALWAYS_BATTERY_SAVER"
    printf '"BAT_SCREEN_OFF_SLEEP":%s,' "$BAT_SCREEN_OFF_SLEEP"
    printf '"BAT_CHARGE_LIMIT_ENABLED":%s,' "$BAT_CHARGE_LIMIT_ENABLED"
    printf '"BAT_CHARGE_LIMIT_PCT":%s,' "$BAT_CHARGE_LIMIT_PCT"
    printf '"BAT_THERMAL_GUARD":%s,' "$BAT_THERMAL_GUARD"
    printf '"BAT_MAX_TEMP_C":%s,' "$BAT_MAX_TEMP_C"
    printf '"BAT_THERMAL_PAUSE_CHARGE":%s,' "$BAT_THERMAL_PAUSE_CHARGE"
    printf '"BAT_THERMAL_KEEP_CHARGING":%s' "$BAT_THERMAL_KEEP_CHARGING"
    printf '},'
    printf '"aliases":%s,' "$aliases_json"
    printf '"clients":%s' "$clients_json"
    printf '}\n'
}

ensure_daemon_running() {
    [ "${HSG_DRY_RUN:-0}" = "1" ] && return 0
    touch_reload_signal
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

# Bộ điều phối áp dụng quy tắc nền không chặn WebUI (gom thay đổi liên tiếp, không đẻ tiến trình rác)
enqueue_bg_tasks() {
    ensure_data_dir
    for _t in "$@"; do
        [ -n "$_t" ] && printf '%s\n' "$_t" >> "$APPLY_PENDING_FLAG" 2>/dev/null
    done

    if [ "${HSG_DRY_RUN:-0}" = "1" ]; then
        cmd_bg_worker
        return 0
    fi

    if is_bg_applying; then
        return 0
    fi

    if command -v setsid >/dev/null 2>&1; then
        setsid sh "$MODDIR/bin/cli.sh" _bg-worker </dev/null >/dev/null 2>&1 &
    else
        nohup sh "$MODDIR/bin/cli.sh" _bg-worker </dev/null >/dev/null 2>&1 &
    fi
}

cmd_bg_worker() {
    ensure_data_dir
    if [ "${HSG_DRY_RUN:-0}" != "1" ]; then
        # Tránh 2 worker chạy song song
        if is_bg_applying; then
            read -r _cur_wpid < "$APPLYING_FLAG" 2>/dev/null || _cur_wpid=""
            [ "$_cur_wpid" = "$$" ] || return 0
        fi
        printf '%s\n' "$$" > "$APPLYING_FLAG" 2>/dev/null
    fi

    while [ -s "$APPLY_PENDING_FLAG" ]; do
        qfile="$DATA_DIR/.apply_batch.$$"
        mv "$APPLY_PENDING_FLAG" "$qfile" 2>/dev/null || break

        do_eng_apply=0
        do_eng_clear=0
        do_eng_adblock=0
        client_macs=""
        do_bat_apply=0
        do_bat_force=0
        do_bat_restore=0
        do_daemon=0

        while IFS= read -r task_line; do
            case "$task_line" in
                engine_apply) do_eng_apply=1; do_eng_clear=0; do_daemon=1 ;;
                engine_clear) do_eng_clear=1; do_eng_apply=0 ;;
                engine_adblock) do_eng_adblock=1 ;;
                engine_client:*)
                    _cm="${task_line#engine_client:}"
                    case " $client_macs " in *" $_cm "*) ;; *) client_macs="$client_macs $_cm" ;; esac
                    ;;
                bat_apply) do_bat_apply=1; do_bat_restore=0; do_daemon=1 ;;
                bat_force) do_bat_force=1; do_bat_restore=0; do_daemon=1 ;;
                bat_restore) do_bat_restore=1; do_bat_apply=0; do_bat_force=0 ;;
                ensure_daemon) do_daemon=1 ;;
            esac
        done < "$qfile"
        rm -f "$qfile" 2>/dev/null

        if [ "$do_eng_clear" = "1" ]; then
            sh "$MODDIR/bin/engine.sh" clear-all >/dev/null 2>&1 || true
        elif [ "$do_eng_apply" = "1" ]; then
            sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1 || true
        else
            if [ "$do_eng_adblock" = "1" ]; then
                sh "$MODDIR/bin/engine.sh" sync-adblock >/dev/null 2>&1 || true
            fi
            for _cm in $client_macs; do
                sh "$MODDIR/bin/engine.sh" client-update "$_cm" >/dev/null 2>&1 || true
            done
        fi

        if [ "$do_bat_restore" = "1" ]; then
            sh "$MODDIR/bin/battery.sh" restore >/dev/null 2>&1 || true
        elif [ "$do_bat_force" = "1" ]; then
            sh "$MODDIR/bin/battery.sh" force-apply >/dev/null 2>&1 || true
        elif [ "$do_bat_apply" = "1" ]; then
            sh "$MODDIR/bin/battery.sh" apply >/dev/null 2>&1 || true
        fi

        if [ "$do_daemon" = "1" ]; then
            ensure_daemon_running
        fi
    done

    rm -f "$APPLYING_FLAG" 2>/dev/null
    return 0
}

cmd_save_config_b64() {
    b64="$1"
    [ -n "$b64" ] || { echo '{"ok":false,"error":"empty payload"}'; exit 1; }
    ensure_data_dir
    tmp_in="$DATA_DIR/.cfg_in.$$"
    if printf '%s' "$b64" | base64 -d > "$tmp_in" 2>/dev/null; then
        load_config
        net_prev="${ENABLED}:${HOTSPOT_IFACE}:${SPEED_LIMIT_ENABLED}:${SPEED_LIMIT_SCOPE}:${DOWNLOAD_KBPS}:${UPLOAD_KBPS}:${THROTTLE_KBPS}:${APP_TIKTOK}:${APP_YOUTUBE}:${APP_FACEBOOK}:${APP_INSTAGRAM}:${APP_NETFLIX}:${APP_TWITCH}:${APP_SHOPEE_LIVE}:${APP_BILIBILI}:${CUSTOM_DOMAINS}:${CUSTOM_DOMAINS_MODE}:${ADBLOCK_LOCAL_ENABLED}:${ADBLOCK_HOSTS_ENABLED}:${ADBLOCK_CUSTOM_DOMAINS}:${ADBLOCK_CUSTOM_DISABLED}:${UPSTREAM_DNS}:${BLOCK_IPV6_DNS}:${BLOCK_QUIC}:${BLOCK_DOT}:${FILTER_IPV6}:${DISABLE_TETHER_OFFLOAD}:${BLOCK_LOCAL_APPS}:${BLOCKED_MACS}:${WHITELIST_MACS}:${CLIENT_LIMITS}"
        bat_prev="${BAT_OPT_ENABLED}:${BAT_PROFILE}:${BAT_AGGRESSIVE_DOZE}:${BAT_CPU_POWER_CAP}:${BAT_DISABLE_BG_SCAN}:${BAT_APP_STANDBY_RESTRICT}:${BAT_GMS_DOZE}:${HOTSPOT_COOL_MODE}:${BAT_HOTSPOT_SAVER}:${BAT_ALWAYS_BATTERY_SAVER}:${BAT_SCREEN_OFF_SLEEP}:${BAT_CHARGE_LIMIT_ENABLED}:${BAT_CHARGE_LIMIT_PCT}:${BAT_THERMAL_GUARD}:${BAT_MAX_TEMP_C}:${BAT_THERMAL_PAUSE_CHARGE}:${BAT_THERMAL_KEEP_CHARGING}"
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
                ADBLOCK_LOCAL_ENABLED) ADBLOCK_LOCAL_ENABLED="$(sanitize_bool "$val")" ;;
                ADBLOCK_HOSTS_ENABLED) ADBLOCK_HOSTS_ENABLED="$(sanitize_bool "$val")" ;;
                ADBLOCK_CUSTOM_DOMAINS) ADBLOCK_CUSTOM_DOMAINS="$(sanitize_domains "$val")" ;;
                ADBLOCK_CUSTOM_DISABLED) ADBLOCK_CUSTOM_DISABLED="$(sanitize_domains "$val")" ;;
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
                BAT_APP_STANDBY_RESTRICT) BAT_APP_STANDBY_RESTRICT="$(sanitize_bool "$val")" ;;
                BAT_GMS_DOZE) BAT_GMS_DOZE="$(sanitize_bool "$val")" ;;
                HOTSPOT_COOL_MODE) HOTSPOT_COOL_MODE="$(sanitize_bool "$val")" ;;
                BAT_HOTSPOT_SAVER) BAT_HOTSPOT_SAVER="$(sanitize_bool "$val")" ;;
                BAT_ALWAYS_BATTERY_SAVER) BAT_ALWAYS_BATTERY_SAVER="$(sanitize_bool "$val")" ;;
                BAT_SCREEN_OFF_SLEEP) BAT_SCREEN_OFF_SLEEP="$(sanitize_bool "$val")" ;;
                BAT_CHARGE_LIMIT_ENABLED) BAT_CHARGE_LIMIT_ENABLED="$(sanitize_bool "$val")" ;;
                BAT_CHARGE_LIMIT_PCT)
                    BAT_CHARGE_LIMIT_PCT="$(sanitize_int "$val" 80)"
                    if [ "$BAT_CHARGE_LIMIT_PCT" -lt 60 ]; then BAT_CHARGE_LIMIT_PCT=60; fi
                    if [ "$BAT_CHARGE_LIMIT_PCT" -gt 95 ]; then BAT_CHARGE_LIMIT_PCT=95; fi
                    ;;
                BAT_THERMAL_GUARD) BAT_THERMAL_GUARD="$(sanitize_bool "$val")" ;;
                BAT_MAX_TEMP_C) parse_max_temp "$val" ;;
                BAT_THERMAL_PAUSE_CHARGE) BAT_THERMAL_PAUSE_CHARGE="$(sanitize_bool "$val")" ;;
                BAT_THERMAL_KEEP_CHARGING) BAT_THERMAL_KEEP_CHARGING="$(sanitize_bool "$val")" ;;
            esac
        done < "$tmp_in"
        rm -f "$tmp_in"
        write_current_config
        rm -f "$PDNS_CACHE_FILE" 2>/dev/null
        log_msg "Đã lưu cấu hình H&B mới từ WebUI."

        net_now="${ENABLED}:${HOTSPOT_IFACE}:${SPEED_LIMIT_ENABLED}:${SPEED_LIMIT_SCOPE}:${DOWNLOAD_KBPS}:${UPLOAD_KBPS}:${THROTTLE_KBPS}:${APP_TIKTOK}:${APP_YOUTUBE}:${APP_FACEBOOK}:${APP_INSTAGRAM}:${APP_NETFLIX}:${APP_TWITCH}:${APP_SHOPEE_LIVE}:${APP_BILIBILI}:${CUSTOM_DOMAINS}:${CUSTOM_DOMAINS_MODE}:${ADBLOCK_LOCAL_ENABLED}:${ADBLOCK_HOSTS_ENABLED}:${ADBLOCK_CUSTOM_DOMAINS}:${ADBLOCK_CUSTOM_DISABLED}:${UPSTREAM_DNS}:${BLOCK_IPV6_DNS}:${BLOCK_QUIC}:${BLOCK_DOT}:${FILTER_IPV6}:${DISABLE_TETHER_OFFLOAD}:${BLOCK_LOCAL_APPS}:${BLOCKED_MACS}:${WHITELIST_MACS}:${CLIENT_LIMITS}"
        bat_now="${BAT_OPT_ENABLED}:${BAT_PROFILE}:${BAT_AGGRESSIVE_DOZE}:${BAT_CPU_POWER_CAP}:${BAT_DISABLE_BG_SCAN}:${BAT_APP_STANDBY_RESTRICT}:${BAT_GMS_DOZE}:${HOTSPOT_COOL_MODE}:${BAT_HOTSPOT_SAVER}:${BAT_ALWAYS_BATTERY_SAVER}:${BAT_SCREEN_OFF_SLEEP}:${BAT_CHARGE_LIMIT_ENABLED}:${BAT_CHARGE_LIMIT_PCT}:${BAT_THERMAL_GUARD}:${BAT_MAX_TEMP_C}:${BAT_THERMAL_PAUSE_CHARGE}:${BAT_THERMAL_KEEP_CHARGING}"

        tasks=""
        [ "$net_now" != "$net_prev" ] && tasks="$tasks engine_apply"
        [ "$bat_now" != "$bat_prev" ] && tasks="$tasks bat_apply"
        [ -z "$tasks" ] && tasks="ensure_daemon"
        # shellcheck disable=SC2086
        enqueue_bg_tasks $tasks
        echo '{"ok":true,"async":true}'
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
    enqueue_bg_tasks engine_apply
    echo '{"ok":true,"async":true}'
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
    # Áp dụng tức thì vào nhánh tc HTB riêng của MAC ở nền (không chặn WebUI, không rớt mạng máy khác!)
    enqueue_bg_tasks "engine_client:$mac"
    echo '{"ok":true,"async":true}'
}

cmd_alias() {
    sub="$1"
    mac="$(sanitize_macs "$2" | cut -d',' -f1)"
    [ -n "$mac" ] || { echo '{"ok":false,"error":"invalid mac"}'; exit 1; }
    case "$sub" in
        set)
            b64="$3"
            [ -n "$b64" ] || { echo '{"ok":false,"error":"empty alias"}'; exit 1; }
            decoded="$(printf '%s' "$b64" | base64 -d 2>/dev/null || true)"
            clean="$(sanitize_alias "$decoded")"
            if [ -z "$clean" ]; then
                clear_client_alias "$mac"
                log_msg "Đã xóa tên gợi nhớ của thiết bị $mac"
            else
                set_client_alias "$mac" "$clean"
                log_msg "Đã đặt tên gợi nhớ cho $mac -> $clean"
            fi
            touch_reload_signal
            echo '{"ok":true}'
            ;;
        clear)
            clear_client_alias "$mac"
            log_msg "Đã xóa tên gợi nhớ của thiết bị $mac"
            touch_reload_signal
            echo '{"ok":true}'
            ;;
        *)
            echo '{"ok":false,"error":"unknown alias action"}'
            exit 1
            ;;
    esac
}

cmd_adblock_domain() {
    sub="$1"
    raw_dom="$2"
    dom="$(sanitize_domains "$raw_dom" | cut -d',' -f1)"
    [ -n "$dom" ] || { echo '{"ok":false,"error":"invalid domain"}'; exit 1; }
    load_config
    case "$sub" in
        add)
            ADBLOCK_CUSTOM_DISABLED="$(remove_csv_item "$dom" "$ADBLOCK_CUSTOM_DISABLED")"
            ADBLOCK_CUSTOM_DOMAINS="$(add_csv_item "$dom" "$ADBLOCK_CUSTOM_DOMAINS")"
            log_msg "AdBlock tùy biến: đã thêm & bật chặn tên miền $dom"
            ;;
        toggle)
            case ",$ADBLOCK_CUSTOM_DOMAINS," in
                *",$dom,"*)
                    ADBLOCK_CUSTOM_DOMAINS="$(remove_csv_item "$dom" "$ADBLOCK_CUSTOM_DOMAINS")"
                    ADBLOCK_CUSTOM_DISABLED="$(add_csv_item "$dom" "$ADBLOCK_CUSTOM_DISABLED")"
                    log_msg "AdBlock tùy biến: tạm tắt chặn $dom"
                    ;;
                *)
                    ADBLOCK_CUSTOM_DISABLED="$(remove_csv_item "$dom" "$ADBLOCK_CUSTOM_DISABLED")"
                    ADBLOCK_CUSTOM_DOMAINS="$(add_csv_item "$dom" "$ADBLOCK_CUSTOM_DOMAINS")"
                    log_msg "AdBlock tùy biến: đã bật lại chặn $dom"
                    ;;
            esac
            ;;
        remove)
            ADBLOCK_CUSTOM_DOMAINS="$(remove_csv_item "$dom" "$ADBLOCK_CUSTOM_DOMAINS")"
            ADBLOCK_CUSTOM_DISABLED="$(remove_csv_item "$dom" "$ADBLOCK_CUSTOM_DISABLED")"
            log_msg "AdBlock tùy biến: đã xóa tên miền $dom"
            ;;
        *)
            echo '{"ok":false,"error":"unknown adblock-domain action"}'
            exit 1
            ;;
    esac
    write_current_config
    enqueue_bg_tasks engine_adblock
    echo '{"ok":true,"async":true}'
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
    sleep 0.25 2>/dev/null || true
    echo '{"ok":true}'
}

cmd_stop_daemon() {
    if [ -f "$PID_FILE" ]; then
        read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            kill "$dpid" 2>/dev/null || true
            sleep 0.2 2>/dev/null || true
        fi
        rm -f "$PID_FILE"
    fi
    log_msg "Đã dừng Daemon H&B theo yêu cầu từ WebUI."
    echo '{"ok":true}'
}

cmd_sync_adblock() {
    sh "$MODDIR/bin/engine.sh" sync-adblock >/dev/null 2>&1
    dr="false"
    la="false"
    derr=""
    if is_dnsmasq_running; then
        dr="true"
    elif [ -r "$DNSMASQ_ERR_FILE" ]; then
        read -r derr < "$DNSMASQ_ERR_FILE" 2>/dev/null || derr=""
    fi
    [ -f "$LOCAL_DNS_FLAG" ] && [ "$dr" = "true" ] && la="true"
    printf '{"ok":true,"dnsmasq_running":%s,"adblock_local_active":%s,"dnsmasq_err":"%s"}\n' \
        "$dr" "$la" "$(json_escape "$derr")"
}

cmd_set_private_dns() {
    mode="$1"
    case "$mode" in
        opportunistic|off) ;;
        *)
            echo '{"ok":false,"error":"invalid private dns mode"}'
            exit 1
            ;;
    esac
    if [ "${HSG_DRY_RUN:-0}" != "1" ] && command -v settings >/dev/null 2>&1; then
        settings put global private_dns_mode "$mode" >/dev/null 2>&1 || true
    fi
    rm -f "$PDNS_CACHE_FILE" 2>/dev/null
    log_msg "WebUI: đã chuyển Private DNS hệ thống sang '$mode' để kích hoạt AdBlock 24/7."
    enqueue_bg_tasks engine_adblock
    echo '{"ok":true,"async":true}'
}

cmd_dns_test() {
    dom="$(sanitize_domains "$1" | cut -d',' -f1)"
    [ -n "$dom" ] || dom="doubleclick.net"

    in_list="false"
    list_src=""
    if [ -r "$DNSMASQ_CONF_FILE" ] && grep -Fq "address=/${dom}/0.0.0.0" "$DNSMASQ_CONF_FILE" 2>/dev/null; then
        in_list="true"
        list_src="dnsmasq.conf (tùy biến)"
    elif [ -r "$ADBLOCK_BASE_FILE" ] && awk -v d="$dom" '$2==d { found=1; exit } END { exit !found }' "$ADBLOCK_BASE_FILE" 2>/dev/null; then
        in_list="true"
        list_src="adblock_base.conf (tích hợp)"
    elif [ -r "$HOSTS_FILE" ] && awk -v d="$dom" '$2==d { found=1; exit } END { exit !found }' "$HOSTS_FILE" 2>/dev/null; then
        in_list="true"
        list_src="/system/etc/hosts"
    fi

    dr="false"
    is_dnsmasq_running && dr="true"
    la="false"
    [ -f "$LOCAL_DNS_FLAG" ] && [ "$dr" = "true" ] && la="true"

    resolved=""
    blocked_live="false"
    raw_out=""
    if [ "${HSG_DRY_RUN:-0}" = "1" ]; then
        if [ "$in_list" = "true" ]; then
            resolved="0.0.0.0"
            blocked_live="true"
            raw_out="DRY_RUN: $dom -> 0.0.0.0 ($list_src)"
        else
            resolved="93.184.216.34"
            raw_out="DRY_RUN: $dom -> 93.184.216.34"
        fi
    else
        if command -v ping >/dev/null 2>&1; then
            raw_out="$(ping -c 1 -W 2 "$dom" 2>&1 | head -n 3 || true)"
            case "$raw_out" in
                *"(0.0.0.0)"*|*" 0.0.0.0"*|*"(127.0.0.1)"*|*"(::)"*)
                    resolved="0.0.0.0"
                    blocked_live="true"
                    ;;
                *"("*")"*)
                    resolved="$(printf '%s' "$raw_out" | sed -n 's/.*(\([0-9a-fA-F.:]*\)).*/\1/p' | head -n 1)"
                    ;;
            esac
        fi
        if [ -z "$resolved" ] && command -v nslookup >/dev/null 2>&1; then
            ns_out="$(nslookup "$dom" 127.0.0.1 2>&1 | head -n 6 || true)"
            [ -z "$raw_out" ] && raw_out="$ns_out"
            case "$ns_out" in
                *"0.0.0.0"*|*":: "*)
                    resolved="0.0.0.0"
                    blocked_live="true"
                    ;;
            esac
        fi
    fi

    printf '{"ok":true,"domain":"%s","in_list":%s,"list_source":"%s","blocked_live":%s,"resolved":"%s","dnsmasq_running":%s,"adblock_local_active":%s,"output":"%s"}\n' \
        "$(json_escape "$dom")" "$in_list" "$(json_escape "$list_src")" "$blocked_live" \
        "$(json_escape "$resolved")" "$dr" "$la" "$(json_escape "$raw_out")"
}

cmd_inspect() {
    section="${1:-summary}"
    load_config
    check_capabilities
    cur_iface="${HSG_FORCE_IFACE:-$(detect_hotspot_iface 2>/dev/null || true)}"

    case "$section" in
        summary)
            echo "=== H&B v${HSG_VERSION} — TỔNG HỢP HỆ THỐNG ==="
            echo "Trạng thái   : $([ "$ENABLED" = "1" ] && echo "ĐANG BẬT" || echo "ĐANG TẮT")"
            echo "Hotspot      : ${cur_iface:-Chưa bật} (cấu hình: ${HOTSPOT_IFACE})"
            echo "Tốc độ mặc   : $([ "$SPEED_LIMIT_ENABLED" = "1" ] && echo "DL=${DOWNLOAD_KBPS}k / UL=${UPLOAD_KBPS}k (${SPEED_LIMIT_SCOPE})" || echo "Tắt")"
            d_st="Đã dừng"
            d_mode="unknown"
            [ -r "$DATA_DIR/daemon_mode" ] && read -r d_mode < "$DATA_DIR/daemon_mode" 2>/dev/null || true
            if [ -f "$PID_FILE" ]; then
                read -r dpid < "$PID_FILE" 2>/dev/null || dpid=""
                [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null && d_st="Đang chạy (PID=$dpid, mode=$d_mode)"
            fi
            echo "Daemon       : $d_st"
            if is_dnsmasq_running; then
                read -r mpid < "$DNSMASQ_PID_FILE" 2>/dev/null || mpid="?"
                mgid="?"
                [ -r "$DNSMASQ_GID_FILE" ] && read -r mgid < "$DNSMASQ_GID_FILE" 2>/dev/null || true
                echo "AdBlock DNS  : Đang chạy (:5354, PID=$mpid, gid=$mgid, Local24/7=$([ -f "$LOCAL_DNS_FLAG" ] && echo "BẬT" || echo "Tắt"))"
            else
                merr=""
                [ -r "$DNSMASQ_ERR_FILE" ] && merr="$(head -n 1 "$DNSMASQ_ERR_FILE" 2>/dev/null || true)"
                echo "AdBlock DNS  : Chưa chạy (Private DNS: $(get_private_dns_mode))${merr:+ | Lỗi: $merr}"
            fi
            echo "Thermal Guard: Max=${BAT_MAX_TEMP_C}°C | CoolHS=${HOTSPOT_COOL_MODE} | KeepChg=${BAT_THERMAL_KEEP_CHARGING} | 120Hz=Giữ nguyên"
            echo "Chu kỳ nền   : ${POLL_INTERVAL}s (tự giãn 60s khi tắt màn + không sạc)"
            if [ -f "$STATE_FILE" ]; then
                echo ""
                echo "--- state.env ---"
                cat "$STATE_FILE" 2>/dev/null
            fi
            ;;
        iptables)
            echo "=== IPTABLES NAT OUTPUT & HSG_LOCAL_DNS ==="
            if command -v iptables >/dev/null 2>&1; then
                iptables -w -t nat -S OUTPUT 2>/dev/null | grep -E "HSG_|^-P" || echo "(không có rule HSG trên nat OUTPUT)"
                echo ""
                iptables -w -t nat -S HSG_LOCAL_DNS 2>/dev/null || echo "(HSG_LOCAL_DNS chưa kích hoạt)"
                echo ""
                echo "=== IPTABLES NAT HSG_NAT_DNS (Hotspot) ==="
                iptables -w -t nat -S HSG_NAT_DNS 2>/dev/null || echo "(HSG_NAT_DNS chưa kích hoạt)"
                echo ""
                echo "=== IPTABLES FILTER HSG_FWD_IN (Fast-Path + MAC + DPI) ==="
                iptables -w -t filter -S HSG_FWD_IN 2>/dev/null || echo "(HSG_FWD_IN chưa kích hoạt)"
                echo ""
                echo "=== IPTABLES FILTER HSG_FWD_OUT ==="
                iptables -w -t filter -S HSG_FWD_OUT 2>/dev/null || echo "(HSG_FWD_OUT chưa kích hoạt)"
            else
                echo "Không tìm thấy lệnh iptables."
            fi
            ;;
        tc)
            echo "=== TRAFFIC CONTROL (tc HTB) ==="
            if [ -z "$cur_iface" ]; then
                echo "Wi-Fi Hotspot chưa bật nên chưa gắn qdisc tc."
            elif command -v tc >/dev/null 2>&1; then
                echo "Giao diện: $cur_iface"
                echo "--- qdisc ---"
                tc -s qdisc show dev "$cur_iface" 2>/dev/null || true
                echo "--- classes ---"
                tc -s class show dev "$cur_iface" 2>/dev/null || true
                echo "--- filters ---"
                tc filter show dev "$cur_iface" 2>/dev/null || true
                if [ -r "$TC_CLASSES_FILE" ]; then
                    echo "--- tc_classes.map (MAC -> IP -> classid) ---"
                    cat "$TC_CLASSES_FILE" 2>/dev/null
                fi
            else
                echo "Không tìm thấy lệnh tc."
            fi
            ;;
        dnsmasq)
            echo "=== ADBLOCK DNSMASQ (:5354) ==="
            echo "Binary      : $(find_dnsmasq_bin 2>/dev/null || echo 'Không tìm thấy')"
            echo "Private DNS : $(get_private_dns_mode)"
            if is_dnsmasq_running; then
                read -r mpid < "$DNSMASQ_PID_FILE" 2>/dev/null || mpid="?"
                echo "Trạng thái  : ĐANG CHẠY (PID=$mpid)"
            else
                echo "Trạng thái  : KHÔNG CHẠY"
            fi
            if [ -r "$DNSMASQ_ERR_FILE" ] && [ -s "$DNSMASQ_ERR_FILE" ]; then
                echo ""
                echo "--- dnsmasq.err ---"
                cat "$DNSMASQ_ERR_FILE" 2>/dev/null
            fi
            if [ -r "$DNSMASQ_CONF_FILE" ]; then
                echo ""
                echo "--- dnsmasq.conf (30 dòng đầu) ---"
                head -n 30 "$DNSMASQ_CONF_FILE" 2>/dev/null
            fi
            ;;
        battery)
            echo "=== PIN, NHIỆT ĐỘ & TẦN SỐ QUÉT (COLOROS 15) ==="
            sh "$MODDIR/bin/battery.sh" stats 2>/dev/null || true
            echo ""
            if command -v settings >/dev/null 2>&1; then
                echo "peak_refresh_rate : $(settings get system peak_refresh_rate 2>/dev/null || echo 'n/a')"
                echo "min_refresh_rate  : $(settings get system min_refresh_rate 2>/dev/null || echo 'n/a')"
                echo "low_power         : $(settings get global low_power 2>/dev/null || echo 'n/a')"
                echo "cached_apps_freez : $(settings get global cached_apps_freezer 2>/dev/null || echo 'n/a')"
            fi
            echo "--- CPU uclamp ---"
            for u in /dev/cpuctl/top-app/cpu.uclamp.max /dev/cpuctl/foreground/cpu.uclamp.max /dev/cpuctl/background/cpu.uclamp.max; do
                if [ -r "$u" ]; then
                    echo "$u = $(cat "$u" 2>/dev/null)"
                fi
            done
            echo "--- Sysfs Charging Nodes ---"
            for n in /sys/class/oplus_chg/battery/mmi_charging_enable /sys/class/oplus_chg/battery/cool_down /sys/class/oplus_chg/battery/bcc_current /sys/class/power_supply/battery/constant_charge_current_max /sys/class/power_supply/battery/charging_enabled /sys/class/power_supply/battery/input_suspend; do
                if [ -e "$n" ]; then
                    echo "$n = $(cat "$n" 2>/dev/null || echo '?') ($([ -w "$n" ] && echo 'writable' || echo 'ro'))"
                fi
            done
            ;;
        *)
            echo "Unknown inspect section: $section"
            exit 1
            ;;
    esac
    return 0
}

cmd_refresh_caps() {
    rm -f "$CAPS_CACHE_FILE" 2>/dev/null
    check_capabilities
    log_msg "WebUI: đã quét lại tính năng kernel (ip_monitor=${CAP_IP_MONITOR}, inotifyd=${CAP_INOTIFYD}, device_config=${CAP_DEVICE_CONFIG}, dnsmasq=${CAP_DNSMASQ})."
    # Khởi động lại daemon nếu đang chạy để nhận chế độ Event-Driven mới ngay lập tức
    if [ "${HSG_DRY_RUN:-0}" != "1" ] && [ -f "$PID_FILE" ]; then
        cmd_restart_daemon >/dev/null 2>&1
    fi
    echo '{"ok":true}'
}

cmd_reset_config() {
    ensure_data_dir
    if [ -f "$MODDIR/bin/default.conf" ]; then
        cp "$MODDIR/bin/default.conf" "$CONFIG_FILE" 2>/dev/null
        chmod 0644 "$CONFIG_FILE" 2>/dev/null
        touch_reload_signal
    fi
    rm -f "$PDNS_CACHE_FILE" "$DATA_DIR/.bat_applied_state" 2>/dev/null
    log_msg "WebUI: đã đặt lại cấu hình H&B về mặc định v${HSG_VERSION}."
    enqueue_bg_tasks engine_apply bat_force
    echo '{"ok":true,"async":true}'
}

case "$1" in
    _bg-worker) cmd_bg_worker ;;
    status) cmd_status ;;
    save-config) cmd_save_config_b64 "$2" ;;
    apply)
        enqueue_bg_tasks engine_apply
        echo '{"ok":true,"async":true}'
        ;;
    clear)
        enqueue_bg_tasks engine_clear
        echo '{"ok":true,"async":true}'
        ;;
    sync-adblock)
        rm -f "$PDNS_CACHE_FILE" 2>/dev/null
        cmd_sync_adblock
        ;;
    set-private-dns)
        rm -f "$PDNS_CACHE_FILE" 2>/dev/null
        cmd_set_private_dns "$2"
        ;;
    dns-test) cmd_dns_test "$2" ;;
    inspect) cmd_inspect "$2" ;;
    client) cmd_client_action "$2" "$3" ;;
    client-limit) cmd_client_limit "$2" "$3" "$4" "$5" ;;
    alias) cmd_alias "$2" "$3" "$4" ;;
    adblock-domain) cmd_adblock_domain "$2" "$3" ;;
    battery-apply)
        enqueue_bg_tasks bat_force
        echo '{"ok":true,"async":true}'
        ;;
    battery-restore)
        enqueue_bg_tasks bat_restore
        echo '{"ok":true,"async":true}'
        ;;
    thermal-step)
        sh "$MODDIR/bin/battery.sh" thermal-step >/dev/null 2>&1
        echo '{"ok":true}'
        ;;
    migrate-legacy)
        sh "$MODDIR/bin/battery.sh" migrate >/dev/null 2>&1
        echo '{"ok":true}'
        ;;
    logs) cmd_logs ;;
    clear-logs) cmd_clear_logs ;;
    restart-daemon) cmd_restart_daemon ;;
    stop-daemon) cmd_stop_daemon ;;
    refresh-caps) cmd_refresh_caps ;;
    reset-config) cmd_reset_config ;;
    *)
        echo "Usage: $0 {status|save-config <b64>|apply|clear|sync-adblock|set-private-dns|dns-test|inspect|client|client-limit|alias|adblock-domain|battery-apply|battery-restore|thermal-step|migrate-legacy|logs|clear-logs|restart-daemon|stop-daemon|refresh-caps|reset-config}" >&2
        exit 1
        ;;
esac
