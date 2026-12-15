#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - Ultra-Light Traffic Control, Fast-Path DPI & 24/7 AdBlock Engine
# Tối ưu cho ColorOS 15.0.0.861 (Snapdragon 8 Gen 2 / Android 15):
# - Fast-path gói tin ESTABLISHED,RELATED (connbytes 6:) ở đầu HSG_FWD_IN & HSG_FWD_OUT
# - Chỉ tắt BPF/Hardware Tether Offload khi thực sự có luật giới hạn tốc độ hoặc chặn app
# - Chặn quảng cáo 24/7 ngay trên máy chính (OUTPUT -> dnsmasq :5354, loại trừ owner UID/GID dnsmasq, fail-open)
# - Dùng chung dnsmasq :5354 cho cả máy chính + Hotspot + danh sách web chặn tùy biến (IPv4 & IPv6)
# - Cập nhật tốc độ riêng từng thiết bị tức thì bằng `tc class change` không làm rớt mạng máy khác

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

DRY_RUN="${HSG_DRY_RUN:-0}"
DNSMASQ_ACTIVE=0
DNSMASQ_GID=0

run_cmd() {
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: %s\n' "$*"
        return 0
    fi
    "$@"
}

mac_to_ip() {
    target_mac="$(printf '%s' "$1" | tr 'A-Z' 'a-z')"
    ip_found=""
    if [ -n "${HSG_MOCK_CLIENTS:-}" ]; then
        ip_found="$(printf '%s\n' "$HSG_MOCK_CLIENTS" | awk -v m="$target_mac" 'tolower($2)==m {print $1; exit}')"
        [ -n "$ip_found" ] && { printf '%s' "$ip_found"; return 0; }
    fi
    if command -v ip >/dev/null 2>&1; then
        ip_found="$(ip -4 neigh show 2>/dev/null | awk -v m="$target_mac" 'tolower($0) ~ m && $1 ~ /^[0-9]+\./ {print $1; exit}')"
    fi
    if [ -z "$ip_found" ] && [ -r /proc/net/arp ]; then
        ip_found="$(awk -v m="$target_mac" 'NR>1 && tolower($4)==m {print $1; exit}' /proc/net/arp 2>/dev/null)"
    fi
    printf '%s' "$ip_found"
}

flush_dns_conntrack() {
    if [ "$DRY_RUN" = "1" ] || command -v conntrack >/dev/null 2>&1; then
        run_cmd conntrack -D -p udp --dport 53 2>/dev/null || true
        run_cmd conntrack -D -p tcp --dport 53 2>/dev/null || true
    fi
}

# Chỉ tắt Android BPF/Hardware Tethering Offload khi thực sự cần (gọi settings tối đa 1 lần)
set_tether_offload_disabled() {
    [ "$DISABLE_TETHER_OFFLOAD" = "1" ] || return 0
    command -v settings >/dev/null 2>&1 || return 0
    [ -f "$OFFLOAD_ACTIVE_FLAG" ] && return 0

    if [ ! -f "$OFFLOAD_BACKUP_FILE" ]; then
        orig="$(settings get global tether_offload_disabled 2>/dev/null)"
        [ -z "$orig" ] && orig="null"
        printf '%s' "$orig" > "$OFFLOAD_BACKUP_FILE" 2>/dev/null
    fi
    run_cmd settings put global tether_offload_disabled 1 >/dev/null 2>&1
    : > "$OFFLOAD_ACTIVE_FLAG" 2>/dev/null
    log_msg "Đã tắt tether_offload_disabled (1) do có quy tắc giới hạn tốc độ / chặn ứng dụng."
}

restore_tether_offload() {
    rm -f "$OFFLOAD_ACTIVE_FLAG" 2>/dev/null
    command -v settings >/dev/null 2>&1 || return 0
    [ -f "$OFFLOAD_BACKUP_FILE" ] || return 0
    orig="$(cat "$OFFLOAD_BACKUP_FILE" 2>/dev/null)"
    if [ "$orig" = "null" ] || [ -z "$orig" ]; then
        run_cmd settings delete global tether_offload_disabled >/dev/null 2>&1
    else
        run_cmd settings put global tether_offload_disabled "$orig" >/dev/null 2>&1
    fi
    rm -f "$OFFLOAD_BACKUP_FILE" 2>/dev/null
    log_msg "Đã khôi phục tether_offload_disabled ($orig)."
}

kill_orphan_dnsmasq() {
    [ "$DRY_RUN" = "1" ] && return 0
    pids=""
    if command -v pidof >/dev/null 2>&1; then
        pids="$(pidof dnsmasq 2>/dev/null || true)"
    elif command -v pgrep >/dev/null 2>&1; then
        pids="$(pgrep -x dnsmasq 2>/dev/null || true)"
    fi
    [ -n "$pids" ] || return 0
    for pid in $pids; do
        [ "$pid" = "$$" ] && continue
        [ -r "/proc/$pid/cmdline" ] || continue
        cmdline="$(tr '\0' ' ' < "/proc/$pid/cmdline" 2>/dev/null || true)"
        case "$cmdline" in
            *"$DNSMASQ_CONF_FILE"*)
                kill "$pid" 2>/dev/null || true
                sleep 0.15 2>/dev/null || sleep 1
                kill -0 "$pid" 2>/dev/null && kill -9 "$pid" 2>/dev/null || true
                ;;
        esac
    done
}

stop_dnsmasq_proxy() {
    if [ -f "$DNSMASQ_PID_FILE" ]; then
        read -r dpid < "$DNSMASQ_PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            run_cmd kill "$dpid" 2>/dev/null
            sleep 0.2 2>/dev/null || sleep 1
            kill -0 "$dpid" 2>/dev/null && run_cmd kill -9 "$dpid" 2>/dev/null
        fi
        rm -f "$DNSMASQ_PID_FILE" "$DNSMASQ_GID_FILE" 2>/dev/null
    fi
    kill_orphan_dnsmasq
    DNSMASQ_ACTIVE=0
    DNSMASQ_GID=0
}

# Khởi chạy hoặc giữ nguyên 1 tiến trình dnsmasq duy nhất (:5354, --cache-size=1000 --no-poll)
# $1 = blocked_app_domains (chỉ nhúng vào dnsmasq nếu không bật Local AdBlock hoặc có bật BLOCK_LOCAL_APPS)
# $2 = hotspot_is_active (1/0)
start_dnsmasq_proxy() {
    blocked_domains="$1"
    hs_active="${2:-0}"
    DNSMASQ_ACTIVE=0
    DNSMASQ_GID=0

    want_dnsmasq=0
    if [ "$ENABLED" = "1" ]; then
        if [ "$ADBLOCK_LOCAL_ENABLED" = "1" ]; then
            want_dnsmasq=1
        elif [ "$hs_active" = "1" ] && { [ "$ADBLOCK_HOSTS_ENABLED" = "1" ] || [ -n "$ADBLOCK_CUSTOM_DOMAINS" ]; }; then
            want_dnsmasq=1
        fi
    fi

    if [ "$want_dnsmasq" != "1" ]; then
        stop_dnsmasq_proxy
        return 0
    fi

    dnsmasq_bin="$(find_dnsmasq_bin 2>/dev/null || true)"
    if [ -z "$dnsmasq_bin" ] && [ "$DRY_RUN" != "1" ]; then
        stop_dnsmasq_proxy
        log_msg "Không tìm thấy dnsmasq trên máy -> tự bỏ qua proxy DNS (fail-open)."
        return 0
    fi
    [ -z "$dnsmasq_bin" ] && dnsmasq_bin="/system/bin/dnsmasq"

    pmode="$(get_private_dns_mode)"
    use_v6_addr=0
    if [ "$CAP_DNSMASQ_V6" = "1" ] || [ "$DRY_RUN" = "1" ]; then
        use_v6_addr=1
    fi

    ensure_data_dir
    tmp_conf="${DNSMASQ_CONF_FILE}.new.$$"
    {
        echo "# Auto-generated by H&B (Hotspot and Battery manager) v${HSG_VERSION}"
        echo "port=$DNSMASQ_PORT"
        echo "no-resolv"
        echo "no-poll"
        echo "no-hosts"
        echo "cache-size=1000"
        for dns_ip in $(printf '%s' "$UPSTREAM_DNS" | tr ',' ' '); do
            echo "server=$dns_ip"
        done
        # Danh sách chặn quảng cáo gọn nhẹ tích hợp sẵn (hoạt động độc lập không cần AdAway/Re-Malwack)
        if [ "$ADBLOCK_LOCAL_ENABLED" = "1" ] || [ "$ADBLOCK_HOSTS_ENABLED" = "1" ]; then
            if [ -r "$ADBLOCK_BASE_FILE" ] || [ "$DRY_RUN" = "1" ]; then
                echo "addn-hosts=$ADBLOCK_BASE_FILE"
            fi
            if [ -r "$HOSTS_FILE" ] || [ "$DRY_RUN" = "1" ]; then
                echo "addn-hosts=$HOSTS_FILE"
            fi
            if [ -r "$DATA_DIR/custom_hosts.txt" ]; then
                echo "addn-hosts=$DATA_DIR/custom_hosts.txt"
            fi
        fi

        # Chặn DoH canary khi không ở chế độ Private DNS Strict để trình duyệt dùng DNS đã lọc
        if [ "$pmode" != "hostname" ] && [ "$BLOCK_DOT" = "1" ]; then
            for doh_dom in dns.google cloudflare-dns.com dns.quad9.net dns.adguard.com dns.adguard-dns.com doh.opendns.com mozilla.cloudflare-dns.com; do
                echo "address=/$doh_dom/0.0.0.0"
                [ "$use_v6_addr" = "1" ] && echo "address=/$doh_dom/::"
            done
        fi

        # Danh sách trang web/tên miền chặn tùy biến (áp dụng ngay cho cả máy chính & Hotspot)
        if [ -n "$ADBLOCK_CUSTOM_DOMAINS" ]; then
            for cdom in $(printf '%s' "$ADBLOCK_CUSTOM_DOMAINS" | tr ',' ' '); do
                echo "address=/$cdom/0.0.0.0"
                [ "$use_v6_addr" = "1" ] && echo "address=/$cdom/::"
            done
        fi

        # Chỉ chặn tên miền App Hotspot trong dnsmasq khi không ảnh hưởng máy chính (Local AdBlock tắt hoặc BLOCK_LOCAL_APPS=1)
        if [ "$hs_active" = "1" ] && [ -n "$blocked_domains" ]; then
            if [ "$ADBLOCK_LOCAL_ENABLED" != "1" ] || [ "$BLOCK_LOCAL_APPS" = "1" ]; then
                for dom in $blocked_domains; do
                    echo "address=/$dom/0.0.0.0"
                    [ "$use_v6_addr" = "1" ] && echo "address=/$dom/::"
                done
            fi
        fi
    } > "$tmp_conf"

    # Nếu dnsmasq đang chạy ổn định và cấu hình không đổi -> KHÔNG khởi động lại
    if [ "$DRY_RUN" != "1" ] && is_dnsmasq_running && [ -f "$DNSMASQ_CONF_FILE" ] && cmp -s "$tmp_conf" "$DNSMASQ_CONF_FILE" 2>/dev/null; then
        rm -f "$tmp_conf"
        DNSMASQ_ACTIVE=1
        [ -r "$DNSMASQ_GID_FILE" ] && read -r DNSMASQ_GID < "$DNSMASQ_GID_FILE" 2>/dev/null || DNSMASQ_GID=0
        return 0
    fi

    mv "$tmp_conf" "$DNSMASQ_CONF_FILE"
    stop_dnsmasq_proxy

    if [ "$DRY_RUN" = "1" ]; then
        run_cmd "$dnsmasq_bin" -k -u root -g net_raw -C "$DNSMASQ_CONF_FILE"
        DNSMASQ_ACTIVE=1
        DNSMASQ_GID=3004
        flush_dns_conntrack
        return 0
    fi

    # Ưu tiên chạy với -u root -g net_raw (AID 3004) để iptables OUTPUT loại trừ chính xác tiến trình dnsmasq
    # Ghi PID thật ($$) trước exec để tránh toybox setsid fork làm lệch PID $!
    started=0
    for args_mode in "net_raw" "root_only" "plain"; do
        rm -f "$DNSMASQ_PID_FILE" 2>/dev/null
        case "$args_mode" in
            net_raw)
                if command -v setsid >/dev/null 2>&1; then
                    setsid sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -u root -g net_raw -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                else
                    nohup sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -u root -g net_raw -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                fi
                try_gid=3004
                ;;
            root_only)
                if command -v setsid >/dev/null 2>&1; then
                    setsid sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -u root -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                else
                    nohup sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -u root -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                fi
                try_gid=0
                ;;
            plain)
                if command -v setsid >/dev/null 2>&1; then
                    setsid sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                else
                    nohup sh -c 'printf "%s\n" "$$" > "$1"; shift; exec "$@"' _ "$DNSMASQ_PID_FILE" "$dnsmasq_bin" -k -C "$DNSMASQ_CONF_FILE" </dev/null >"$DNSMASQ_ERR_FILE" 2>&1 &
                fi
                try_gid=0
                ;;
        esac
        sleep 0.5 2>/dev/null || sleep 1
        dpid=""
        [ -r "$DNSMASQ_PID_FILE" ] && read -r dpid < "$DNSMASQ_PID_FILE" 2>/dev/null || dpid=""
        if [ -n "$dpid" ] && kill -0 "$dpid" 2>/dev/null; then
            started=1
            DNSMASQ_GID="$try_gid"
            printf '%s\n' "$DNSMASQ_GID" > "$DNSMASQ_GID_FILE"
            break
        fi
        kill_orphan_dnsmasq
    done

    if [ "$started" = "1" ]; then
        DNSMASQ_ACTIVE=1
        rm -f "$DNSMASQ_ERR_FILE" 2>/dev/null
        flush_dns_conntrack
        base_cnt="$(count_base_adblock_entries)"
        sys_cnt="$(count_hosts_entries)"
        log_msg "Đã khởi chạy dnsmasq :$DNSMASQ_PORT (PID=$dpid, gid=$DNSMASQ_GID, tích hợp=${base_cnt} + hosts=${sys_cnt})"
    else
        rm -f "$DNSMASQ_PID_FILE" "$DNSMASQ_GID_FILE" 2>/dev/null
        err_hint="$(head -n 1 "$DNSMASQ_ERR_FILE" 2>/dev/null || true)"
        log_msg "Không khởi chạy được dnsmasq ($err_hint) -> fail-open (không chuyển hướng DNS cục bộ)."
    fi
}

# Bảo vệ cổng 5354 trên INPUT: chỉ cho phép loopback (máy chính) và giao diện Hotspot truy cập
apply_dnsmasq_port_guard() {
    hs_iface="${1:-}"
    [ "$DNSMASQ_ACTIVE" = "1" ] || return 0
    for ipt in iptables ip6tables; do
        [ "$ipt" = "ip6tables" ] && [ "$FILTER_IPV6" != "1" ] && continue
        [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || continue

        # Xóa jump cũ nếu có
        if [ "$DRY_RUN" != "1" ]; then
            "$ipt" -w -t filter -S INPUT 2>/dev/null | grep " -j HSG_DNSP" | while IFS= read -r rl; do
                da="$(printf '%s' "$rl" | sed 's/^-A /-D /')"
                # shellcheck disable=SC2086
                "$ipt" -w -t filter $da 2>/dev/null
            done
        fi
        run_cmd "$ipt" -w -t filter -F HSG_DNSP 2>/dev/null
        run_cmd "$ipt" -w -t filter -X HSG_DNSP 2>/dev/null

        run_cmd "$ipt" -w -t filter -N HSG_DNSP 2>/dev/null
        run_cmd "$ipt" -w -t filter -A HSG_DNSP -i lo -p udp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
        run_cmd "$ipt" -w -t filter -A HSG_DNSP -i lo -p tcp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
        if [ -n "$hs_iface" ]; then
            run_cmd "$ipt" -w -t filter -A HSG_DNSP -i "$hs_iface" -p udp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
            run_cmd "$ipt" -w -t filter -A HSG_DNSP -i "$hs_iface" -p tcp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
        fi
        run_cmd "$ipt" -w -t filter -A HSG_DNSP -p udp --dport "$DNSMASQ_PORT" -j DROP 2>/dev/null
        run_cmd "$ipt" -w -t filter -A HSG_DNSP -p tcp --dport "$DNSMASQ_PORT" -j DROP 2>/dev/null
        run_cmd "$ipt" -w -t filter -I INPUT 1 -j HSG_DNSP 2>/dev/null
    done
}

clear_local_adblock_rules() {
    rm -f "$LOCAL_DNS_FLAG" 2>/dev/null
    for ipt in iptables ip6tables; do
        [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || continue
        if [ "$DRY_RUN" != "1" ]; then
            "$ipt" -w -t filter -S OUTPUT 2>/dev/null | grep " -j HSG_LOCAL_DOT" | while IFS= read -r rl; do
                da="$(printf '%s' "$rl" | sed 's/^-A /-D /')"
                # shellcheck disable=SC2086
                "$ipt" -w -t filter $da 2>/dev/null
            done
            "$ipt" -w -t filter -S INPUT 2>/dev/null | grep " -j HSG_DNSP" | while IFS= read -r rl; do
                da="$(printf '%s' "$rl" | sed 's/^-A /-D /')"
                # shellcheck disable=SC2086
                "$ipt" -w -t filter $da 2>/dev/null
            done
            if [ "$ipt" = "iptables" ] || [ "$CAP_IP6_NAT" = "1" ]; then
                "$ipt" -w -t nat -S OUTPUT 2>/dev/null | grep " -j HSG_LOCAL_DNS" | while IFS= read -r rl; do
                    da="$(printf '%s' "$rl" | sed 's/^-A /-D /')"
                    # shellcheck disable=SC2086
                    "$ipt" -w -t nat $da 2>/dev/null
                done
            fi
        fi
        run_cmd "$ipt" -w -t filter -F HSG_LOCAL_DOT 2>/dev/null
        run_cmd "$ipt" -w -t filter -X HSG_LOCAL_DOT 2>/dev/null
        run_cmd "$ipt" -w -t filter -F HSG_DNSP 2>/dev/null
        run_cmd "$ipt" -w -t filter -X HSG_DNSP 2>/dev/null
        if [ "$ipt" = "iptables" ] || [ "$CAP_IP6_NAT" = "1" ]; then
            run_cmd "$ipt" -w -t nat -F HSG_LOCAL_DNS 2>/dev/null
            run_cmd "$ipt" -w -t nat -X HSG_LOCAL_DNS 2>/dev/null
        fi
    done
}

# Chuyển hướng DNS nội bộ máy chính (OUTPUT :53 -> dnsmasq :5354) 24/7 — có loại trừ owner chống DNS loop & fail-open
apply_local_adblock_rules() {
    hs_iface="${1:-}"
    clear_local_adblock_rules

    [ "$ENABLED" = "1" ] && [ "$ADBLOCK_LOCAL_ENABLED" = "1" ] || return 0
    # Fail-open tuyệt đối: chỉ cài redirect khi dnsmasq thực sự đang chạy!
    [ "$DNSMASQ_ACTIVE" = "1" ] || return 0

    pmode="$(get_private_dns_mode)"
    if [ "$pmode" = "hostname" ]; then
        log_msg "AdBlock 24/7 máy chính: phát hiện Private DNS cố định (hostname) -> tạm nhường Private DNS để tránh xung đột."
        apply_dnsmasq_port_guard "$hs_iface"
        return 0
    fi

    if [ "$DRY_RUN" != "1" ] && [ "$CAP_OWNER" != "1" ]; then
        log_msg "AdBlock 24/7 máy chính: kernel thiếu xt_owner -> bỏ qua redirect OUTPUT để chống vòng lặp DNS."
        apply_dnsmasq_port_guard "$hs_iface"
        return 0
    fi

    owner_args="-m owner --uid-owner 0"
    if [ "$DNSMASQ_GID" = "3004" ]; then
        owner_args="-m owner --uid-owner 0 --gid-owner 3004"
    fi

    # IPv4 OUTPUT -> dnsmasq :5354
    if [ "$DRY_RUN" = "1" ] || command -v iptables >/dev/null 2>&1; then
        run_cmd iptables -w -t nat -N HSG_LOCAL_DNS 2>/dev/null
        # BẮT BUỘC: Loại trừ chính tiến trình dnsmasq để chống lặp DNS vô hạn!
        # shellcheck disable=SC2086
        run_cmd iptables -w -t nat -A HSG_LOCAL_DNS $owner_args -j RETURN 2>/dev/null
        run_cmd iptables -w -t nat -A HSG_LOCAL_DNS -o lo -j RETURN 2>/dev/null
        run_cmd iptables -w -t nat -A HSG_LOCAL_DNS -d 127.0.0.0/8 -j RETURN 2>/dev/null
        run_cmd iptables -w -t nat -A HSG_LOCAL_DNS -p udp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
        run_cmd iptables -w -t nat -A HSG_LOCAL_DNS -p tcp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
        run_cmd iptables -w -t nat -I OUTPUT 1 -j HSG_LOCAL_DNS 2>/dev/null
    fi

    # IPv6 OUTPUT -> dnsmasq :5354 (chỉ khi kernel hỗ trợ ip6table_nat)
    if [ "$FILTER_IPV6" = "1" ] && { [ "$CAP_IP6_NAT" = "1" ] || [ "$DRY_RUN" = "1" ]; }; then
        if [ "$DRY_RUN" = "1" ] || command -v ip6tables >/dev/null 2>&1; then
            run_cmd ip6tables -w -t nat -N HSG_LOCAL_DNS 2>/dev/null
            # shellcheck disable=SC2086
            run_cmd ip6tables -w -t nat -A HSG_LOCAL_DNS $owner_args -j RETURN 2>/dev/null
            run_cmd ip6tables -w -t nat -A HSG_LOCAL_DNS -o lo -j RETURN 2>/dev/null
            run_cmd ip6tables -w -t nat -A HSG_LOCAL_DNS -d ::1/128 -j RETURN 2>/dev/null
            run_cmd ip6tables -w -t nat -A HSG_LOCAL_DNS -p udp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
            run_cmd ip6tables -w -t nat -A HSG_LOCAL_DNS -p tcp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
            run_cmd ip6tables -w -t nat -I OUTPUT 1 -j HSG_LOCAL_DNS 2>/dev/null
        fi
    fi

    # Xử lý tương thích Private DNS Opportunistic (Chế độ Tự động của Android): chặn TCP 853 NEW để rơi về DNS cục bộ đã lọc
    if [ "$pmode" = "opportunistic" ] && [ "$BLOCK_DOT" = "1" ]; then
        for ipt in iptables ip6tables; do
            [ "$ipt" = "ip6tables" ] && [ "$FILTER_IPV6" != "1" ] && continue
            [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || continue
            run_cmd "$ipt" -w -t filter -N HSG_LOCAL_DOT 2>/dev/null
            # shellcheck disable=SC2086
            run_cmd "$ipt" -w -t filter -A HSG_LOCAL_DOT $owner_args -j RETURN 2>/dev/null
            if ! run_cmd "$ipt" -w -t filter -A HSG_LOCAL_DOT -p tcp --dport 853 -m conntrack --ctstate NEW -j REJECT --reject-with tcp-reset 2>/dev/null; then
                run_cmd "$ipt" -w -t filter -A HSG_LOCAL_DOT -p tcp --dport 853 -j DROP 2>/dev/null
            fi
            run_cmd "$ipt" -w -t filter -I OUTPUT 1 -j HSG_LOCAL_DOT 2>/dev/null
        done
    fi

    apply_dnsmasq_port_guard "$hs_iface"
    : > "$LOCAL_DNS_FLAG" 2>/dev/null
}

apply_nat_dns_redirect() {
    iface="$1"
    [ "$DNSMASQ_ACTIVE" = "1" ] || return 0
    if [ "$ADBLOCK_HOSTS_ENABLED" != "1" ] && [ -z "$ADBLOCK_CUSTOM_DOMAINS" ]; then
        return 0
    fi
    [ "$DRY_RUN" = "1" ] || command -v iptables >/dev/null 2>&1 || return 0

    run_cmd iptables -w -t nat -N HSG_NAT_DNS 2>/dev/null
    if [ -n "$WHITELIST_MACS" ]; then
        for wmac in $(printf '%s' "$WHITELIST_MACS" | tr ',' ' '); do
            run_cmd iptables -w -t nat -A HSG_NAT_DNS -m mac --mac-source "$wmac" -j RETURN 2>/dev/null
        done
    fi
    run_cmd iptables -w -t nat -A HSG_NAT_DNS -p udp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
    run_cmd iptables -w -t nat -A HSG_NAT_DNS -p tcp --dport 53 -j REDIRECT --to-ports "$DNSMASQ_PORT" 2>/dev/null
    run_cmd iptables -w -t nat -I PREROUTING 1 -i "$iface" -j HSG_NAT_DNS 2>/dev/null

    run_cmd iptables -w -t filter -N HSG_INPUT_ALLOW 2>/dev/null
    run_cmd iptables -w -t filter -A HSG_INPUT_ALLOW -p udp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
    run_cmd iptables -w -t filter -A HSG_INPUT_ALLOW -p tcp --dport "$DNSMASQ_PORT" -j ACCEPT 2>/dev/null
    run_cmd iptables -w -t filter -I INPUT 1 -i "$iface" -j HSG_INPUT_ALLOW 2>/dev/null

    if [ "$DRY_RUN" != "1" ] && command -v iptables-save >/dev/null 2>&1; then
        iptables-save -t nat 2>/dev/null | grep -E "^-A PREROUTING.*-i ${iface} .*--dport 53.*-j DNAT" | while IFS= read -r line; do
            del_rule="$(printf '%s' "$line" | sed 's/^-A /-D /')"
            # shellcheck disable=SC2086
            iptables -w -t nat $del_rule 2>/dev/null
        done
    fi

    flush_dns_conntrack
}

# Chỉ gỡ chuỗi Hotspot (không đụng HSG_LOCAL_DNS / HSG_LOCAL_DOT khi đang chạy AdBlock 24/7)
flush_hotspot_ipt_family() {
    ipt="$1"
    [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || return 0

    # Fast batch flush bằng iptables-save + iptables-restore --noflush (1 syscall thay vì ~35 fork)
    if [ "$DRY_RUN" != "1" ] && command -v "${ipt}-save" >/dev/null 2>&1 && command -v "${ipt}-restore" >/dev/null 2>&1; then
        flush_script="$("${ipt}-save" 2>/dev/null | awk -v is_v6="$([ "$ipt" = "ip6tables" ] && echo 1 || echo 0)" '
            BEGIN {
                tbl = "";
                hs_re = "^HSG_(FWD_IN|FWD_OUT|DPI|DNS|UL_LIMIT|INPUT_ALLOW|V6_DNS|LOCAL|MANGLE_IN|MANGLE_OUT|MANGLE_DPI|MARK_THR|NAT_DNS)$";
            }
            /^\*(filter|mangle|nat)$/ {
                tbl = substr($0, 2);
                next;
            }
            /^:/ {
                if (is_v6 == 1 && tbl == "nat") next;
                ch = substr($1, 2);
                if (ch ~ hs_re) {
                    chains[tbl, ch] = 1;
                    has_tbl[tbl] = 1;
                }
                next;
            }
            /^-A / {
                if (is_v6 == 1 && tbl == "nat") next;
                if ($0 ~ / -j HSG_(FWD_IN|FWD_OUT|DPI|DNS|UL_LIMIT|INPUT_ALLOW|V6_DNS|LOCAL|MANGLE_|MARK_THR|NAT_DNS)($| )/) {
                    if ($2 ~ /^(FORWARD|tetherctrl_FORWARD|INPUT|OUTPUT|POSTROUTING|PREROUTING)$/) {
                        d = $0;
                        sub(/^-A /, "-D ", d);
                        dels[tbl] = dels[tbl] d "\n";
                        has_tbl[tbl] = 1;
                    }
                }
            }
            END {
                split("filter mangle nat", tlist, " ");
                for (i = 1; i <= 3; i++) {
                    t = tlist[i];
                    if (!has_tbl[t]) continue;
                    print "*" t;
                    if (dels[t] != "") printf "%s", dels[t];
                    for (k in chains) {
                        split(k, p, SUBSEP);
                        if (p[1] == t) {
                            print "-F " p[2];
                        }
                    }
                    for (k in chains) {
                        split(k, p, SUBSEP);
                        if (p[1] == t) {
                            print "-X " p[2];
                        }
                    }
                    print "COMMIT";
                }
            }
        ')"
        if [ -z "$flush_script" ]; then
            return 0
        fi
        if printf '%s\n' "$flush_script" | "${ipt}-restore" -w --noflush 2>/dev/null || printf '%s\n' "$flush_script" | "${ipt}-restore" --noflush 2>/dev/null; then
            return 0
        fi
    fi

    for tbl_chain in "filter:FORWARD" "filter:tetherctrl_FORWARD" "filter:INPUT" "filter:OUTPUT" "mangle:FORWARD" "mangle:POSTROUTING" "nat:PREROUTING"; do
        tbl="${tbl_chain%%:*}"
        ch="${tbl_chain##*:}"
        [ "$ipt" = "ip6tables" ] && [ "$tbl" = "nat" ] && continue
        if [ "$DRY_RUN" = "1" ]; then
            continue
        fi
        "$ipt" -w -t "$tbl" -S "$ch" 2>/dev/null | grep -E " -j HSG_(FWD_IN|FWD_OUT|DPI|DNS|UL_LIMIT|INPUT_ALLOW|V6_DNS|LOCAL|MANGLE_|MARK_THR|NAT_DNS)($| )" | while IFS= read -r rule_line; do
            del_args="$(printf '%s' "$rule_line" | sed 's/^-A /-D /')"
            # shellcheck disable=SC2086
            "$ipt" -w -t "$tbl" $del_args 2>/dev/null
        done
    done

    for ch in HSG_FWD_IN HSG_FWD_OUT HSG_DPI HSG_DNS HSG_UL_LIMIT HSG_INPUT_ALLOW HSG_V6_DNS HSG_LOCAL; do
        run_cmd "$ipt" -w -t filter -F "$ch" 2>/dev/null
        run_cmd "$ipt" -w -t filter -X "$ch" 2>/dev/null
    done

    for ch in HSG_MANGLE_IN HSG_MANGLE_OUT HSG_MANGLE_DPI HSG_MARK_THR; do
        run_cmd "$ipt" -w -t mangle -F "$ch" 2>/dev/null
        run_cmd "$ipt" -w -t mangle -X "$ch" 2>/dev/null
    done

    if [ "$ipt" = "iptables" ]; then
        run_cmd "$ipt" -w -t nat -F HSG_NAT_DNS 2>/dev/null
        run_cmd "$ipt" -w -t nat -X HSG_NAT_DNS 2>/dev/null
    fi
}

clear_tc_iface() {
    iface="$1"
    [ -n "$iface" ] || return 0
    [ "$DRY_RUN" = "1" ] || command -v tc >/dev/null 2>&1 || return 0
    run_cmd tc qdisc del dev "$iface" root 2>/dev/null
    run_cmd tc qdisc del dev "$iface" ingress 2>/dev/null
}

# $1 = mode: keep_live (1 = reload Hotspot tại chỗ) | hotspot_only (0 = tắt Hotspot nhưng giữ AdBlock 24/7 nếu bật) | full_stop (2 = gỡ sạch 100%)
clear_rules_unlocked() {
    mode="${1:-0}"
    prev_iface=""
    if [ -f "$STATE_FILE" ]; then
        prev_iface="$(awk -F'=' '$1=="ACTIVE_IFACE"{print $2}' "$STATE_FILE" 2>/dev/null)"
    fi

    if [ "$mode" = "2" ]; then
        clear_local_adblock_rules
        stop_dnsmasq_proxy
    fi

    flush_hotspot_ipt_family iptables
    flush_hotspot_ipt_family ip6tables

    if [ -n "$prev_iface" ]; then
        clear_tc_iface "$prev_iface"
    fi

    if [ "$mode" != "1" ]; then
        cur_if="$(detect_hotspot_iface 2>/dev/null || true)"
        if [ -n "$cur_if" ] && [ "$cur_if" != "$prev_iface" ]; then
            clear_tc_iface "$cur_if"
        fi
        restore_tether_offload
        rm -f "$HOTSPOT_ACTIVE_FLAG" "$TC_CLASSES_FILE" "$STATE_FILE" 2>/dev/null
        [ -f "$MODDIR/bin/battery.sh" ] && sh "$MODDIR/bin/battery.sh" hotspot-off >/dev/null 2>&1 || true
    fi
}

collect_domains_by_mode() {
    want_mode="$1"
    result=""
    for pair in \
        "tiktok:$APP_TIKTOK" \
        "youtube:$APP_YOUTUBE" \
        "facebook:$APP_FACEBOOK" \
        "instagram:$APP_INSTAGRAM" \
        "netflix:$APP_NETFLIX" \
        "twitch:$APP_TWITCH" \
        "shopee_live:$APP_SHOPEE_LIVE" \
        "bilibili:$APP_BILIBILI"
    do
        app_id="${pair%%:*}"
        app_mode="${pair##*:}"
        if [ "$app_mode" = "$want_mode" ]; then
            doms="$(get_app_domains "$app_id")"
            if [ -n "$doms" ]; then
                result="$result $doms"
            fi
        fi
    done

    if [ -n "$CUSTOM_DOMAINS" ] && [ "$CUSTOM_DOMAINS_MODE" = "$want_mode" ]; then
        custom_spaced="$(printf '%s' "$CUSTOM_DOMAINS" | tr ',' ' ')"
        result="$result $custom_spaced"
    fi

    printf '%s' "$result" | tr ' ' '\n' | awk 'NF && !seen[$0]++ {printf "%s ", $0}'
}

add_reject_tcp() {
    ipt="$1"
    shift
    if ! run_cmd "$ipt" -w "$@" -j REJECT --reject-with tcp-reset 2>/dev/null; then
        run_cmd "$ipt" -w "$@" -j DROP 2>/dev/null
    fi
}

add_reject_udp() {
    ipt="$1"
    shift
    if [ "$ipt" = "ip6tables" ]; then
        if ! run_cmd "$ipt" -w "$@" -j REJECT --reject-with icmp6-port-unreachable 2>/dev/null; then
            run_cmd "$ipt" -w "$@" -j DROP 2>/dev/null
        fi
    else
        if ! run_cmd "$ipt" -w "$@" -j REJECT --reject-with icmp-port-unreachable 2>/dev/null; then
            run_cmd "$ipt" -w "$@" -j DROP 2>/dev/null
        fi
    fi
}

add_hashlimit_rule() {
    ipt="$1"
    chain="$2"
    kbps="$3"
    mode="$4"
    hname="$5"
    extra="$6"
    mask_opt="${7:-}"

    kbytes=$((kbps / 8))
    [ "$kbytes" -lt 16 ] && kbytes=16
    burst=$((kbytes * 2))
    [ "$burst" -lt 32 ] && burst=32

    # shellcheck disable=SC2086
    if run_cmd "$ipt" -w -t filter -A "$chain" $extra -m hashlimit \
        --hashlimit-above "${kbytes}kb/s" --hashlimit-burst "${burst}kb" \
        --hashlimit-mode "$mode" $mask_opt --hashlimit-name "$hname" -j DROP 2>/dev/null
    then
        return 0
    fi

    if [ -n "$mask_opt" ]; then
        # shellcheck disable=SC2086
        if run_cmd "$ipt" -w -t filter -A "$chain" $extra -m hashlimit \
            --hashlimit-above "${kbytes}kb/s" --hashlimit-burst "${burst}kb" \
            --hashlimit-mode "$mode" --hashlimit-name "$hname" -j DROP 2>/dev/null
        then
            return 0
        fi
    fi

    pps=$(( (kbps * 128) / 1400 ))
    [ "$pps" -lt 10 ] && pps=10
    # shellcheck disable=SC2086
    run_cmd "$ipt" -w -t filter -A "$chain" $extra -m hashlimit \
        --hashlimit-above "${pps}/sec" --hashlimit-burst "$((pps * 2))" \
        --hashlimit-mode "$mode" --hashlimit-name "${hname}_p" -j DROP 2>/dev/null
}

populate_ul_limit_chain() {
    ipt="$1"
    run_cmd "$ipt" -w -t filter -F HSG_UL_LIMIT 2>/dev/null
    if [ -n "$CLIENT_LIMITS" ]; then
        uidx=0
        for entry in $(printf '%s' "$CLIENT_LIMITS" | tr ',' ' '); do
            cmac="$(printf '%s' "$entry" | cut -d'|' -f1)"
            cul="$(printf '%s' "$entry" | cut -d'|' -f3)"
            if is_mac_in_csv "$cmac" "$BLOCKED_MACS" || is_mac_in_csv "$cmac" "$WHITELIST_MACS"; then
                continue
            fi
            uidx=$((uidx + 1))
            if [ "$cul" -gt 0 ] 2>/dev/null; then
                add_hashlimit_rule "$ipt" HSG_UL_LIMIT "$cul" srcip "hsg_cul_${ipt}_${uidx}" "-m mac --mac-source $cmac"
            fi
            run_cmd "$ipt" -w -t filter -A HSG_UL_LIMIT -m mac --mac-source "$cmac" -j RETURN 2>/dev/null
        done
    fi

    if [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$UPLOAD_KBPS" -gt 0 ]; then
        if [ "$SPEED_LIMIT_SCOPE" = "per_device" ]; then
            add_hashlimit_rule "$ipt" HSG_UL_LIMIT "$UPLOAD_KBPS" srcip "hsg_ul_${ipt}" ""
        else
            if [ "$ipt" = "iptables" ]; then
                add_hashlimit_rule "$ipt" HSG_UL_LIMIT "$UPLOAD_KBPS" srcip "hsg_ul_${ipt}" "" "--hashlimit-srcmask 0"
            else
                add_hashlimit_rule "$ipt" HSG_UL_LIMIT "$UPLOAD_KBPS" srcip "hsg_ul_${ipt}" ""
            fi
        fi
    fi
}

setup_tc_shaping() {
    iface="$1"
    has_throttle_apps="$2"
    connected_pairs="$3"

    TC_DL_MODE="none"
    TC_THR_MODE="none"
    TC_UL_MODE="none"
    PER_DEVICE_COUNT=0
    : > "$TC_CLASSES_FILE" 2>/dev/null

    [ "$DRY_RUN" = "1" ] || command -v tc >/dev/null 2>&1 || {
        [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$DOWNLOAD_KBPS" -gt 0 ] && TC_DL_MODE="hashlimit"
        [ -n "$CLIENT_LIMITS" ] && TC_DL_MODE="hashlimit"
        [ "$has_throttle_apps" = "1" ] && TC_THR_MODE="hashlimit"
        if [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$UPLOAD_KBPS" -gt 0 ]; then TC_UL_MODE="hashlimit"; fi
        [ -n "$CLIENT_LIMITS" ] && TC_UL_MODE="hashlimit"
        return 0
    }

    need_dl=0
    if [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$DOWNLOAD_KBPS" -gt 0 ]; then
        need_dl=1
    fi
    has_custom_limits=0
    [ -n "$CLIENT_LIMITS" ] && has_custom_limits=1

    if [ "$need_dl" = "1" ] || [ "$has_throttle_apps" = "1" ] || [ "$has_custom_limits" = "1" ]; then
        clear_tc_iface "$iface"
        normal_rate="1000mbit"
        if [ "$need_dl" = "1" ]; then
            normal_rate="${DOWNLOAD_KBPS}kbit"
        fi
        thr_rate="${THROTTLE_KBPS}kbit"
        [ "$THROTTLE_KBPS" -lt 32 ] && thr_rate="32kbit"

        if run_cmd tc qdisc add dev "$iface" root handle 1: htb default 10 2>/dev/null; then
            run_cmd tc class add dev "$iface" parent 1: classid 1:1 htb rate 1000mbit ceil 1000mbit 2>/dev/null
            run_cmd tc class add dev "$iface" parent 1:1 classid 1:5 htb rate 1000mbit ceil 1000mbit prio 1 2>/dev/null
            run_cmd tc class add dev "$iface" parent 1:1 classid 1:10 htb rate "$normal_rate" ceil "$normal_rate" prio 2 2>/dev/null
            run_cmd tc qdisc add dev "$iface" parent 1:10 fq_codel 2>/dev/null || \
                run_cmd tc qdisc add dev "$iface" parent 1:10 sfq perturb 10 2>/dev/null || true

            if [ -n "$WHITELIST_MACS" ]; then
                for wmac in $(printf '%s' "$WHITELIST_MACS" | tr ',' ' '); do
                    wip="$(mac_to_ip "$wmac")"
                    if [ -n "$wip" ]; then
                        run_cmd tc filter add dev "$iface" parent 1: protocol ip prio 1 u32 match ip dst "${wip}/32" flowid 1:5 2>/dev/null || true
                    fi
                done
            fi

            if [ "$has_throttle_apps" = "1" ]; then
                run_cmd tc class add dev "$iface" parent 1:1 classid 1:20 htb rate "$thr_rate" ceil "$thr_rate" prio 3 2>/dev/null
                if run_cmd tc filter add dev "$iface" parent 1: protocol ip prio 3 handle "${HSG_FWMARK}/${HSG_FWMARK_MASK}" fw flowid 1:20 2>/dev/null; then
                    TC_THR_MODE="htb_fw"
                    if [ "$FILTER_IPV6" = "1" ]; then
                        run_cmd tc filter add dev "$iface" parent 1: protocol ipv6 prio 3 handle "${HSG_FWMARK}/${HSG_FWMARK_MASK}" fw flowid 1:20 2>/dev/null || true
                    fi
                else
                    TC_THR_MODE="hashlimit"
                fi
            fi

            class_id=100
            if [ -n "$connected_pairs" ]; then
                old_ifs="$IFS"
                IFS='
'
                for pair in $connected_pairs; do
                    IFS="$old_ifs"
                    set -- $pair
                    cip="$1"
                    cmac="$2"
                    [ -n "$cip" ] && [ -n "$cmac" ] || { IFS='
'; continue; }
                    if is_mac_in_csv "$cmac" "$BLOCKED_MACS" || is_mac_in_csv "$cmac" "$WHITELIST_MACS"; then
                        IFS='
'
                        continue
                    fi

                    dev_dl=""
                    has_dev_rule=0
                    custom_vals="$(get_client_limit "$cmac" 2>/dev/null || true)"
                    if [ -n "$custom_vals" ]; then
                        dev_dl="${custom_vals%% *}"
                        has_dev_rule=1
                    elif [ "$SPEED_LIMIT_SCOPE" = "per_device" ] && [ "$need_dl" = "1" ]; then
                        dev_dl="$DOWNLOAD_KBPS"
                        has_dev_rule=1
                    fi

                    if [ "$has_dev_rule" = "1" ] && [ "$class_id" -le 250 ]; then
                        if [ "$dev_dl" -gt 0 ] 2>/dev/null; then
                            dev_rate="${dev_dl}kbit"
                        else
                            dev_rate="1000mbit"
                        fi

                        f_prio=4
                        if [ "$has_throttle_apps" = "1" ] && [ "$dev_dl" -gt 0 ] 2>/dev/null && [ "$dev_dl" -lt "$THROTTLE_KBPS" ]; then
                            f_prio=2
                        fi

                        run_cmd tc class add dev "$iface" parent 1:1 classid "1:${class_id}" htb rate "$dev_rate" ceil "$dev_rate" prio 2 2>/dev/null
                        run_cmd tc qdisc add dev "$iface" parent "1:${class_id}" fq_codel 2>/dev/null || \
                            run_cmd tc qdisc add dev "$iface" parent "1:${class_id}" sfq perturb 10 2>/dev/null || true
                        run_cmd tc filter add dev "$iface" parent 1: protocol ip prio "$f_prio" u32 match ip dst "${cip}/32" flowid "1:${class_id}" 2>/dev/null
                        printf '%s %s %s\n' "$cmac" "$cip" "$class_id" >> "$TC_CLASSES_FILE" 2>/dev/null
                        class_id=$((class_id + 1))
                        PER_DEVICE_COUNT=$((PER_DEVICE_COUNT + 1))
                    fi
                    IFS='
'
                done
                IFS="$old_ifs"
            fi

            if [ "$SPEED_LIMIT_SCOPE" = "per_device" ] || [ "$has_custom_limits" = "1" ]; then
                TC_DL_MODE="htb_per_device"
            else
                TC_DL_MODE="htb"
            fi
        else
            if [ "$SPEED_LIMIT_SCOPE" = "per_device" ] || [ "$has_custom_limits" = "1" ]; then
                TC_DL_MODE="hashlimit"
            elif [ "$need_dl" = "1" ]; then
                burst=$((DOWNLOAD_KBPS / 8))
                [ "$burst" -lt 32 ] && burst=32
                if run_cmd tc qdisc replace dev "$iface" root tbf rate "${DOWNLOAD_KBPS}kbit" burst "${burst}kbit" latency 50ms 2>/dev/null; then
                    TC_DL_MODE="tbf"
                else
                    TC_DL_MODE="hashlimit"
                fi
            fi
            [ "$has_throttle_apps" = "1" ] && TC_THR_MODE="hashlimit"
        fi
    fi

    need_ul=0
    if [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$UPLOAD_KBPS" -gt 0 ]; then
        need_ul=1
    fi
    if [ "$need_ul" = "1" ] || [ "$has_custom_limits" = "1" ]; then
        if [ "$SPEED_LIMIT_SCOPE" = "shared" ] && [ "$has_custom_limits" = "0" ] && [ -z "$WHITELIST_MACS" ] && [ "$need_ul" = "1" ]; then
            ul_burst=$((UPLOAD_KBPS / 8))
            [ "$ul_burst" -lt 32 ] && ul_burst=32
            if run_cmd tc qdisc add dev "$iface" handle ffff: ingress 2>/dev/null && \
               run_cmd tc filter add dev "$iface" parent ffff: protocol all u32 match u32 0 0 police rate "${UPLOAD_KBPS}kbit" burst "${ul_burst}k" drop flowid :1 2>/dev/null
            then
                TC_UL_MODE="tc_ingress"
            else
                run_cmd tc qdisc del dev "$iface" ingress 2>/dev/null
                TC_UL_MODE="hashlimit"
            fi
        else
            TC_UL_MODE="hashlimit_per_device"
        fi
    fi
}

apply_ipv6_dns_leak_block() {
    iface="$1"
    [ "$BLOCK_IPV6_DNS" = "1" ] || return 0
    [ "$DRY_RUN" = "1" ] || command -v ip6tables >/dev/null 2>&1 || return 0

    run_cmd ip6tables -w -t filter -N HSG_V6_DNS 2>/dev/null
    if [ -n "$WHITELIST_MACS" ]; then
        for wmac in $(printf '%s' "$WHITELIST_MACS" | tr ',' ' '); do
            run_cmd ip6tables -w -t filter -A HSG_V6_DNS -m mac --mac-source "$wmac" -j RETURN 2>/dev/null
        done
    fi
    run_cmd ip6tables -w -t filter -A HSG_V6_DNS -p udp --dport 53 -j DROP 2>/dev/null
    run_cmd ip6tables -w -t filter -A HSG_V6_DNS -p tcp --dport 53 -j DROP 2>/dev/null

    run_cmd ip6tables -w -t filter -I FORWARD 1 -i "$iface" -j HSG_V6_DNS 2>/dev/null
    if [ "$DRY_RUN" = "1" ] || ip6tables -w -t filter -S tetherctrl_FORWARD >/dev/null 2>&1; then
        run_cmd ip6tables -w -t filter -I tetherctrl_FORWARD 1 -i "$iface" -j HSG_V6_DNS 2>/dev/null
    fi
}

# Tạo điều kiện nhảy vào chuỗi DPI siêu tiết kiệm CPU (chỉ quét 5 gói đầu của kết nối mới)
add_dpi_jump() {
    ipt="$1"
    tbl="$2"
    src_chain="$3"
    dst_chain="$4"

    if [ "$CAP_CONNBYTES" = "1" ] || [ "$DRY_RUN" = "1" ]; then
        if [ "$CAP_LENGTH" = "1" ] || [ "$DRY_RUN" = "1" ]; then
            if run_cmd "$ipt" -w -t "$tbl" -A "$src_chain" -p tcp -m connbytes --connbytes 0:5 --connbytes-dir original --connbytes-mode packets -m length --length 60:1500 -j "$dst_chain" 2>/dev/null; then
                return 0
            fi
        fi
        if run_cmd "$ipt" -w -t "$tbl" -A "$src_chain" -p tcp -m connbytes --connbytes 0:5 --connbytes-dir original --connbytes-mode packets -j "$dst_chain" 2>/dev/null; then
            return 0
        fi
    fi

    run_cmd "$ipt" -w -t "$tbl" -A "$src_chain" -p tcp --tcp-flags PSH,ACK PSH,ACK -j "$dst_chain" 2>/dev/null
}

apply_ipt_rules_family() {
    ipt="$1"
    iface="$2"
    blocked_domains="$3"
    throttled_domains="$4"

    [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || return 0

    has_blocked=0
    has_throttled=0
    [ -n "$blocked_domains" ] && has_blocked=1
    [ -n "$throttled_domains" ] && has_throttled=1

    run_cmd "$ipt" -w -t filter -N HSG_FWD_IN 2>/dev/null
    run_cmd "$ipt" -w -t filter -N HSG_FWD_OUT 2>/dev/null
    run_cmd "$ipt" -w -t filter -N HSG_DNS 2>/dev/null
    run_cmd "$ipt" -w -t filter -N HSG_UL_LIMIT 2>/dev/null

    # --- 1. Quản lý thiết bị theo MAC (Blocked / Whitelisted VIP) ---
    if [ -n "$BLOCKED_MACS" ]; then
        for bmac in $(printf '%s' "$BLOCKED_MACS" | tr ',' ' '); do
            run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -m mac --mac-source "$bmac" -j DROP 2>/dev/null
            run_cmd "$ipt" -w -t filter -A HSG_DNS -m mac --mac-source "$bmac" -j DROP 2>/dev/null
            if [ "$ipt" = "iptables" ]; then
                bip="$(mac_to_ip "$bmac")"
                if [ -n "$bip" ]; then
                    run_cmd "$ipt" -w -t filter -A HSG_FWD_OUT -d "$bip" -j DROP 2>/dev/null
                fi
            fi
        done
    fi

    if [ -n "$WHITELIST_MACS" ]; then
        for wmac in $(printf '%s' "$WHITELIST_MACS" | tr ',' ' '); do
            run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -m mac --mac-source "$wmac" -j RETURN 2>/dev/null
            run_cmd "$ipt" -w -t filter -A HSG_DNS -m mac --mac-source "$wmac" -j RETURN 2>/dev/null
            if [ "$ipt" = "iptables" ]; then
                wip="$(mac_to_ip "$wmac")"
                if [ -n "$wip" ]; then
                    run_cmd "$ipt" -w -t filter -A HSG_FWD_OUT -d "$wip" -j RETURN 2>/dev/null
                fi
            fi
        done
    fi

    # --- 2. Giới hạn Upload (nếu dùng hashlimit) đặt trước Fast-Path để kiểm soát mọi gói chiều lên ---
    if [ "$TC_UL_MODE" = "hashlimit" ] || [ "$TC_UL_MODE" = "hashlimit_per_device" ]; then
        populate_ul_limit_chain "$ipt"
        run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -j HSG_UL_LIMIT 2>/dev/null
    fi

    # --- 3. FAST-PATH chống nóng CPU khi phát Wi-Fi tốc độ cao ---
    # Mọi gói ESTABLISHED,RELATED sau 5 gói handshake đầu tiên thoát ngay O(1), giữ nguyên SNI DPI & thống kê tetherctrl_FORWARD!
    if [ "$CAP_CONNBYTES" = "1" ] || [ "$DRY_RUN" = "1" ]; then
        run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -m conntrack --ctstate ESTABLISHED,RELATED -m connbytes --connbytes 6: --connbytes-dir original --connbytes-mode packets -j RETURN 2>/dev/null || true
    fi
    if [ "$TC_DL_MODE" != "hashlimit" ] && [ "$TC_THR_MODE" != "hashlimit" ]; then
        run_cmd "$ipt" -w -t filter -A HSG_FWD_OUT -m conntrack --ctstate ESTABLISHED,RELATED -j RETURN 2>/dev/null || true
    fi

    # --- 4. Chặn DNS (Layer 1) bằng xt_string cho ứng dụng Hotspot ---
    need_ipt_dns_string=0
    if [ "$has_blocked" = "1" ] && { [ "$CAP_STRING" = "1" ] || [ "$DRY_RUN" = "1" ]; }; then
        if [ "$ipt" = "iptables" ]; then
            # Cần xt_string nếu dnsmasq không chạy HOẶC dnsmasq không chặn app để giữ máy chính mở
            if [ "$DNSMASQ_ACTIVE" != "1" ] || { [ "$ADBLOCK_LOCAL_ENABLED" = "1" ] && [ "$BLOCK_LOCAL_APPS" != "1" ]; }; then
                need_ipt_dns_string=1
            fi
        elif [ "$ipt" = "ip6tables" ] && [ "$BLOCK_IPV6_DNS" != "1" ]; then
            need_ipt_dns_string=1
        fi
    fi

    if [ "$need_ipt_dns_string" = "1" ]; then
        dns_batched=0
        if [ "$DRY_RUN" != "1" ] && command -v "${ipt}-restore" >/dev/null 2>&1; then
            dns_batch="$(printf '%s\n' "$blocked_domains" | tr ' ' '\n' | awk '
                BEGIN { print "*filter" }
                NF {
                    n = split($0, parts, ".");
                    hex = "";
                    for (i = 1; i <= n; i++) {
                        len = length(parts[i]);
                        if (len == 0 || len > 63) continue;
                        hex = hex sprintf("|%02x|%s", len, parts[i]);
                    }
                    if (hex != "") {
                        hex = hex "|00|";
                        print "-A HSG_DNS -p udp -m string --algo bm --from 28 --to 256 --hex-string \"" hex "\" -j DROP";
                        print "-A HSG_DNS -p tcp -m string --algo bm --from 40 --to 256 --hex-string \"" hex "\" -j DROP";
                    }
                }
                END { print "COMMIT" }
            ')"
            if printf '%s\n' "$dns_batch" | "${ipt}-restore" -w --noflush 2>/dev/null || printf '%s\n' "$dns_batch" | "${ipt}-restore" --noflush 2>/dev/null; then
                dns_batched=1
            fi
        fi
        if [ "$dns_batched" != "1" ]; then
            for dom in $blocked_domains; do
                dns_hex="$(domain_to_dns_hex "$dom")"
                [ -n "$dns_hex" ] || continue
                run_cmd "$ipt" -w -t filter -A HSG_DNS -p udp -m string --algo bm --from 28 --to 256 --hex-string "$dns_hex" -j DROP 2>/dev/null
                run_cmd "$ipt" -w -t filter -A HSG_DNS -p tcp -m string --algo bm --from 40 --to 256 --hex-string "$dns_hex" -j DROP 2>/dev/null
            done
        fi
        run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -p udp --dport 53 -j HSG_DNS 2>/dev/null
        run_cmd "$ipt" -w -t filter -A HSG_FWD_IN -p tcp --dport 53 -j HSG_DNS 2>/dev/null
    fi

    if [ "$BLOCK_DOT" = "1" ] && { [ "$has_blocked" = "1" ] || [ "$DNSMASQ_ACTIVE" = "1" ]; }; then
        add_reject_tcp "$ipt" -t filter -A HSG_FWD_IN -p tcp --dport 853
    fi

    # --- 5. Chặn QUIC (UDP 443) để ép YouTube/TikTok chuyển sang HTTPS TCP 443 ---
    if [ "$BLOCK_QUIC" = "1" ] && { [ "$has_blocked" = "1" ] || [ "$has_throttled" = "1" ]; }; then
        add_reject_udp "$ipt" -t filter -A HSG_FWD_IN -p udp --dport 443
    fi

    # --- 6. Chặn TLS SNI / HTTP (Layer 2) trong chuỗi HSG_DPI — CHỈ QUÉT 5 GÓI ĐẦU (xt_connbytes) ---
    if [ "$has_blocked" = "1" ] && { [ "$CAP_STRING" = "1" ] || [ "$DRY_RUN" = "1" ]; }; then
        run_cmd "$ipt" -w -t filter -N HSG_DPI 2>/dev/null
        dpi_batched=0
        if [ "$DRY_RUN" != "1" ] && command -v "${ipt}-restore" >/dev/null 2>&1; then
            dpi_batch="$(printf '%s\n' "$blocked_domains" | tr ' ' '\n' | awk '
                BEGIN { print "*filter" }
                NF {
                    print "-A HSG_DPI -p tcp --dport 443 -m string --algo bm --from 40 --to 512 --string \"" $0 "\" -j REJECT --reject-with tcp-reset";
                    print "-A HSG_DPI -p tcp --dport 80 -m string --algo bm --from 40 --to 360 --string \"" $0 "\" -j REJECT --reject-with tcp-reset";
                }
                END { print "COMMIT" }
            ')"
            if printf '%s\n' "$dpi_batch" | "${ipt}-restore" -w --noflush 2>/dev/null || printf '%s\n' "$dpi_batch" | "${ipt}-restore" --noflush 2>/dev/null; then
                dpi_batched=1
            fi
        fi
        if [ "$dpi_batched" != "1" ]; then
            for dom in $blocked_domains; do
                add_reject_tcp "$ipt" -t filter -A HSG_DPI -p tcp --dport 443 -m string --algo bm --from 40 --to 512 --string "$dom"
                add_reject_tcp "$ipt" -t filter -A HSG_DPI -p tcp --dport 80 -m string --algo bm --from 40 --to 360 --string "$dom"
            done
        fi
        add_dpi_jump "$ipt" filter HSG_FWD_IN HSG_DPI
    fi

    # --- 7. Đánh dấu kết nối (CONNMARK) cho ứng dụng THROTTLE — CHỈ QUÉT 5 GÓI ĐẦU ---
    if [ "$has_throttled" = "1" ] && { [ "$CAP_STRING" = "1" ] || [ "$DRY_RUN" = "1" ]; }; then
        run_cmd "$ipt" -w -t mangle -N HSG_MANGLE_IN 2>/dev/null
        run_cmd "$ipt" -w -t mangle -N HSG_MANGLE_OUT 2>/dev/null
        run_cmd "$ipt" -w -t mangle -N HSG_MANGLE_DPI 2>/dev/null
        run_cmd "$ipt" -w -t mangle -N HSG_MARK_THR 2>/dev/null

        run_cmd "$ipt" -w -t mangle -A HSG_MARK_THR -j MARK --set-xmark "${HSG_FWMARK}/${HSG_FWMARK_MASK}" 2>/dev/null
        run_cmd "$ipt" -w -t mangle -A HSG_MARK_THR -j CONNMARK --save-mark --mask "${HSG_FWMARK_MASK}" 2>/dev/null

        if [ -n "$WHITELIST_MACS" ]; then
            for wmac in $(printf '%s' "$WHITELIST_MACS" | tr ',' ' '); do
                run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_IN -m mac --mac-source "$wmac" -j RETURN 2>/dev/null
            done
        fi

        run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_IN -j CONNMARK --restore-mark --mask "${HSG_FWMARK_MASK}" 2>/dev/null
        run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_IN -m mark --mark "${HSG_FWMARK}/${HSG_FWMARK_MASK}" -j RETURN 2>/dev/null

        mangle_batched=0
        if [ "$DRY_RUN" != "1" ] && command -v "${ipt}-restore" >/dev/null 2>&1; then
            mangle_batch="$(printf '%s\n' "$throttled_domains" | tr ' ' '\n' | awk '
                BEGIN { print "*mangle" }
                NF {
                    print "-A HSG_MANGLE_DPI -p tcp --dport 443 -m string --algo bm --from 40 --to 512 --string \"" $0 "\" -j HSG_MARK_THR";
                    print "-A HSG_MANGLE_DPI -p tcp --dport 80 -m string --algo bm --from 40 --to 360 --string \"" $0 "\" -j HSG_MARK_THR";
                }
                END { print "COMMIT" }
            ')"
            if printf '%s\n' "$mangle_batch" | "${ipt}-restore" -w --noflush 2>/dev/null || printf '%s\n' "$mangle_batch" | "${ipt}-restore" --noflush 2>/dev/null; then
                mangle_batched=1
            fi
        fi
        if [ "$mangle_batched" != "1" ]; then
            for dom in $throttled_domains; do
                run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_DPI -p tcp --dport 443 -m string --algo bm --from 40 --to 512 --string "$dom" -j HSG_MARK_THR 2>/dev/null
                run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_DPI -p tcp --dport 80 -m string --algo bm --from 40 --to 360 --string "$dom" -j HSG_MARK_THR 2>/dev/null
            done
        fi
        add_dpi_jump "$ipt" mangle HSG_MANGLE_IN HSG_MANGLE_DPI

        run_cmd "$ipt" -w -t mangle -A HSG_MANGLE_OUT -j CONNMARK --restore-mark --mask "${HSG_FWMARK_MASK}" 2>/dev/null

        run_cmd "$ipt" -w -t mangle -I FORWARD 1 -i "$iface" -j HSG_MANGLE_IN 2>/dev/null
        run_cmd "$ipt" -w -t mangle -I POSTROUTING 1 -o "$iface" -j HSG_MANGLE_OUT 2>/dev/null

        if [ "$TC_THR_MODE" = "hashlimit" ]; then
            add_hashlimit_rule "$ipt" HSG_FWD_OUT "$THROTTLE_KBPS" dstip "hsg_thr_${ipt}" "-m connmark --mark ${HSG_FWMARK}/${HSG_FWMARK_MASK}"
        fi
    fi

    # --- 8. Giới hạn Download fallback bằng hashlimit ---
    if [ "$TC_DL_MODE" = "hashlimit" ]; then
        if [ "$ipt" = "iptables" ] && [ -n "$CLIENT_LIMITS" ]; then
            cidx=0
            for entry in $(printf '%s' "$CLIENT_LIMITS" | tr ',' ' '); do
                cmac="$(printf '%s' "$entry" | cut -d'|' -f1)"
                cdl="$(printf '%s' "$entry" | cut -d'|' -f2)"
                if is_mac_in_csv "$cmac" "$BLOCKED_MACS" || is_mac_in_csv "$cmac" "$WHITELIST_MACS"; then
                    continue
                fi
                cip="$(mac_to_ip "$cmac")"
                [ -n "$cip" ] || continue
                cidx=$((cidx + 1))
                if [ "$cdl" -gt 0 ] 2>/dev/null; then
                    add_hashlimit_rule "$ipt" HSG_FWD_OUT "$cdl" dstip "hsg_cdl_${cidx}" "-d $cip"
                fi
                run_cmd "$ipt" -w -t filter -A HSG_FWD_OUT -d "$cip" -j RETURN 2>/dev/null
            done
        fi

        if [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$DOWNLOAD_KBPS" -gt 0 ]; then
            if [ "$SPEED_LIMIT_SCOPE" = "per_device" ]; then
                add_hashlimit_rule "$ipt" HSG_FWD_OUT "$DOWNLOAD_KBPS" dstip "hsg_dl_${ipt}" ""
            else
                if [ "$ipt" = "iptables" ]; then
                    add_hashlimit_rule "$ipt" HSG_FWD_OUT "$DOWNLOAD_KBPS" dstip "hsg_dl_${ipt}" "" "--hashlimit-dstmask 0"
                else
                    add_hashlimit_rule "$ipt" HSG_FWD_OUT "$DOWNLOAD_KBPS" dstip "hsg_dl_${ipt}" ""
                fi
            fi
        fi
    fi

    # --- 9. Gắn các chain vào vị trí đầu tiên của FORWARD & INPUT ---
    run_cmd "$ipt" -w -t filter -I FORWARD 1 -i "$iface" -j HSG_FWD_IN 2>/dev/null
    run_cmd "$ipt" -w -t filter -I FORWARD 1 -o "$iface" -j HSG_FWD_OUT 2>/dev/null
    if [ "$need_ipt_dns_string" = "1" ] || [ -n "$BLOCKED_MACS" ]; then
        run_cmd "$ipt" -w -t filter -I INPUT 1 -i "$iface" -p udp --dport 53 -j HSG_DNS 2>/dev/null
        run_cmd "$ipt" -w -t filter -I INPUT 1 -i "$iface" -p tcp --dport 53 -j HSG_DNS 2>/dev/null
        if [ "$DNSMASQ_ACTIVE" = "1" ] && [ "$ipt" = "iptables" ]; then
            run_cmd "$ipt" -w -t filter -I INPUT 1 -i "$iface" -p udp --dport "$DNSMASQ_PORT" -j HSG_DNS 2>/dev/null
            run_cmd "$ipt" -w -t filter -I INPUT 1 -i "$iface" -p tcp --dport "$DNSMASQ_PORT" -j HSG_DNS 2>/dev/null
        fi
    fi
}

apply_local_app_blocks() {
    [ "$BLOCK_LOCAL_APPS" = "1" ] || return 0
    command -v pm >/dev/null 2>&1 || return 0

    uids=""
    pkg_list="$(pm list packages -U 2>/dev/null)"
    [ -n "$pkg_list" ] || return 0

    for pair in \
        "tiktok:$APP_TIKTOK" \
        "youtube:$APP_YOUTUBE" \
        "facebook:$APP_FACEBOOK" \
        "instagram:$APP_INSTAGRAM" \
        "netflix:$APP_NETFLIX" \
        "twitch:$APP_TWITCH" \
        "shopee_live:$APP_SHOPEE_LIVE" \
        "bilibili:$APP_BILIBILI"
    do
        app_id="${pair%%:*}"
        app_mode="${pair##*:}"
        [ "$app_mode" = "block" ] || continue
        for pkg in $(get_app_packages "$app_id"); do
            uid="$(printf '%s\n' "$pkg_list" | awk -v p="package:$pkg" '$1==p {sub(/^uid:/, "", $2); print $2; exit}')"
            if [ -n "$uid" ]; then
                uids="$uids $uid"
            fi
        done
    done

    [ -n "$uids" ] || return 0

    for ipt in iptables ip6tables; do
        [ "$ipt" = "ip6tables" ] && [ "$FILTER_IPV6" != "1" ] && continue
        [ "$DRY_RUN" = "1" ] || command -v "$ipt" >/dev/null 2>&1 || continue
        run_cmd "$ipt" -w -t filter -N HSG_LOCAL 2>/dev/null
        for u in $uids; do
            run_cmd "$ipt" -w -t filter -A HSG_LOCAL -m owner --uid-owner "$u" -j REJECT 2>/dev/null || \
                run_cmd "$ipt" -w -t filter -A HSG_LOCAL -m owner --uid-owner "$u" -j DROP 2>/dev/null
        done
        run_cmd "$ipt" -w -t filter -I OUTPUT 1 -j HSG_LOCAL 2>/dev/null
    done
    log_msg "Đã chặn ứng dụng cục bộ trên máy phát (UID:$uids)"
}

# Đồng bộ AdBlock 24/7 trên máy chính & Custom Domain Blocklist (không ngắt kết nối Hotspot)
sync_adblock_only() {
    acquire_lock || return 1
    load_config
    check_capabilities

    if [ "$ENABLED" != "1" ]; then
        clear_local_adblock_rules
        stop_dnsmasq_proxy
        update_module_prop_status inactive
        release_lock
        return 0
    fi

    cur_iface="${HSG_FORCE_IFACE:-$(detect_hotspot_iface 2>/dev/null || true)}"
    hs_active=0
    blocked_domains=""
    if [ -n "$cur_iface" ]; then
        hs_active=1
        blocked_domains="$(collect_domains_by_mode block)"
    fi

    start_dnsmasq_proxy "$blocked_domains" "$hs_active"
    apply_local_adblock_rules "$cur_iface"

    if [ "$hs_active" = "1" ]; then
        update_module_prop_status active "$cur_iface"
    else
        update_module_prop_status ready
    fi
    release_lock
    return 0
}

# Fail-open khẩn cấp nếu daemon phát hiện dnsmasq bị dừng đột ngột
fail_open_local_dns() {
    acquire_lock || return 1
    clear_local_adblock_rules
    log_msg "Fail-open: đã tạm gỡ chuyển hướng DNS cục bộ do dnsmasq không phản hồi."
    release_lock
    return 0
}

# Cập nhật tốc độ riêng cho 1 MAC ngay lập tức bằng `tc class change` (không làm rớt mạng máy khác!)
client_update_mac() {
    target_mac="$(sanitize_macs "$1" | cut -d',' -f1)"
    [ -n "$target_mac" ] || return 1

    acquire_lock || return 1
    load_config
    check_capabilities

    if [ "$ENABLED" != "1" ]; then
        release_lock
        return 0
    fi

    iface="${HSG_FORCE_IFACE:-$(detect_hotspot_iface 2>/dev/null || true)}"
    if [ -z "$iface" ]; then
        release_lock
        return 0
    fi

    # Kiểm tra có thể áp dụng tức thì bằng `tc class change` mà không cần rebuild toàn bộ root qdisc
    tc_dl_mode=""
    tc_ul_mode=""
    if [ -f "$STATE_FILE" ]; then
        tc_dl_mode="$(awk -F'=' '$1=="TC_DL_MODE"{print $2}' "$STATE_FILE" 2>/dev/null)"
        tc_ul_mode="$(awk -F'=' '$1=="TC_UL_MODE"{print $2}' "$STATE_FILE" 2>/dev/null)"
    fi

    saved_cid=""
    saved_ip=""
    if [ -r "$TC_CLASSES_FILE" ]; then
        row="$(awk -v m="$target_mac" '$1==m {print $2, $3; exit}' "$TC_CLASSES_FILE" 2>/dev/null)"
        if [ -n "$row" ]; then
            saved_ip="${row%% *}"
            saved_cid="${row##* }"
        fi
    fi

    cur_ip="$(mac_to_ip "$target_mac")"
    if [ "$tc_dl_mode" = "htb_per_device" ] && [ -n "$saved_cid" ] && [ -n "$cur_ip" ] && [ "$cur_ip" = "$saved_ip" ] \
       && ! is_mac_in_csv "$target_mac" "$BLOCKED_MACS" && ! is_mac_in_csv "$target_mac" "$WHITELIST_MACS"
    then
        custom_vals="$(get_client_limit "$target_mac" 2>/dev/null || true)"
        if [ -n "$custom_vals" ]; then
            new_dl="${custom_vals%% *}"
        elif [ "$SPEED_LIMIT_ENABLED" = "1" ] && [ "$SPEED_LIMIT_SCOPE" = "per_device" ]; then
            new_dl="$DOWNLOAD_KBPS"
        else
            new_dl=0
        fi

        if [ "$new_dl" -gt 0 ] 2>/dev/null; then
            new_rate="${new_dl}kbit"
        else
            new_rate="1000mbit"
        fi

        if run_cmd tc class change dev "$iface" parent 1:1 classid "1:${saved_cid}" htb rate "$new_rate" ceil "$new_rate" prio 2 2>/dev/null; then
            if [ "$tc_ul_mode" = "hashlimit" ] || [ "$tc_ul_mode" = "hashlimit_per_device" ]; then
                populate_ul_limit_chain iptables
                [ "$FILTER_IPV6" = "1" ] && populate_ul_limit_chain ip6tables
            fi
            log_msg "Cập nhật tốc độ tức thì cho $target_mac ($cur_ip, class 1:${saved_cid}) -> DL=${new_rate} (không ngắt kết nối máy khác)."
            release_lock
            return 0
        fi
    fi

    # Fallback: nạp lại đầy đủ nếu thiết bị chưa có class HTB hoặc thay đổi chế độ
    release_lock
    apply_rules
}

apply_rules() {
    acquire_lock || return 1
    load_config
    check_capabilities

    if [ "$ENABLED" != "1" ]; then
        clear_rules_unlocked 2
        update_module_prop_status inactive
        release_lock
        log_msg "H&B đang ở trạng thái TẮT -> đã gỡ toàn bộ quy tắc mạng & AdBlock."
        return 0
    fi

    iface="${HSG_FORCE_IFACE:-$(detect_hotspot_iface 2>/dev/null || true)}"
    if [ -z "$iface" ]; then
        clear_rules_unlocked 0
        # Ngay cả khi TẮT Hotspot, vẫn chạy AdBlock 24/7 trên máy chính nếu ADBLOCK_LOCAL_ENABLED=1
        start_dnsmasq_proxy "" 0
        apply_local_adblock_rules ""
        update_module_prop_status ready
        release_lock
        return 0
    fi

    clear_rules_unlocked 1
    : > "$HOTSPOT_ACTIVE_FLAG" 2>/dev/null

    blocked_domains="$(collect_domains_by_mode block)"
    throttled_domains="$(collect_domains_by_mode throttle)"

    has_throttle=0
    [ -n "$throttled_domains" ] && has_throttle=1

    # Chỉ tắt BPF/Hardware Tether Offload khi thực sự có giới hạn tốc độ, chặn MAC hoặc lọc app
    if [ "$SPEED_LIMIT_ENABLED" = "1" ] || [ -n "$CLIENT_LIMITS" ] || [ -n "$BLOCKED_MACS" ] || [ -n "$blocked_domains" ] || [ -n "$throttled_domains" ]; then
        set_tether_offload_disabled
    else
        restore_tether_offload
    fi

    # Kích hoạt Hotspot Cool Mode & Thermal Guard shift (-1.0°C khi vừa phát vừa sạc)
    [ -f "$MODDIR/bin/battery.sh" ] && sh "$MODDIR/bin/battery.sh" hotspot-on >/dev/null 2>&1 || true

    connected_pairs="$(list_connected_client_pairs "$iface")"

    # 1. Khởi chạy / giữ nguyên 1 tiến trình dnsmasq duy nhất (:5354) cho cả máy chính + Hotspot
    start_dnsmasq_proxy "$blocked_domains" 1

    # 2. Áp dụng AdBlock 24/7 trên máy chính (OUTPUT -> :5354) + Port guard INPUT :5354
    apply_local_adblock_rules "$iface"

    # 3. Thiết lập giới hạn tốc độ (tc HTB per-device / shared)
    setup_tc_shaping "$iface" "$has_throttle" "$connected_pairs"

    # 4. Áp dụng tường lửa IPv4 (Fast-Path ESTABLISHED + DPI 5 gói đầu)
    apply_ipt_rules_family iptables "$iface" "$blocked_domains" "$throttled_domains"

    # 5. Chuyển hướng DNS Hotspot sang dnsmasq :5354
    apply_nat_dns_redirect "$iface"

    # 6. Áp dụng tường lửa IPv6 & chặn rò rỉ DNS IPv6
    if [ "$FILTER_IPV6" = "1" ]; then
        apply_ipt_rules_family ip6tables "$iface" "$blocked_domains" "$throttled_domains"
    fi
    apply_ipv6_dns_leak_block "$iface"

    # 7. Tùy chọn chặn app trên máy phát
    apply_local_app_blocks

    cat > "$STATE_FILE" <<EOF
ACTIVE_IFACE=$iface
TC_DL_MODE=$TC_DL_MODE
TC_THR_MODE=$TC_THR_MODE
TC_UL_MODE=$TC_UL_MODE
PER_DEVICE_COUNT=$PER_DEVICE_COUNT
DNSMASQ_ACTIVE=$DNSMASQ_ACTIVE
DPI_CONNBYTES=$CAP_CONNBYTES
APPLIED_AT=$(date '+%s' 2>/dev/null || echo 0)
EOF

    update_module_prop_status active "$iface"
    log_msg "Áp dụng trên $iface [${SPEED_LIMIT_SCOPE}] | DL=${DOWNLOAD_KBPS}k(${TC_DL_MODE},${PER_DEVICE_COUNT}dev) UL=${UPLOAD_KBPS}k(${TC_UL_MODE}) AdBlock=${DNSMASQ_ACTIVE} LocalAdBlock=${ADBLOCK_LOCAL_ENABLED} Cool=${HOTSPOT_COOL_MODE}"
    release_lock
    return 0
}

clear_rules() {
    acquire_lock || return 1
    load_config
    check_capabilities
    if [ "$ENABLED" = "1" ] && [ "$ADBLOCK_LOCAL_ENABLED" = "1" ]; then
        clear_rules_unlocked 0
        start_dnsmasq_proxy "" 0
        apply_local_adblock_rules ""
        update_module_prop_status ready
        log_msg "Đã gỡ quy tắc Hotspot (giữ nguyên AdBlock 24/7 trên máy chính)."
    else
        clear_rules_unlocked 2
        if [ "$ENABLED" = "1" ]; then
            update_module_prop_status ready
        else
            update_module_prop_status inactive
        fi
        log_msg "Đã gỡ toàn bộ quy tắc H&B."
    fi
    release_lock
    return 0
}

clear_all_rules() {
    acquire_lock || return 1
    load_config
    check_capabilities
    clear_rules_unlocked 2
    update_module_prop_status inactive
    log_msg "Đã gỡ sạch 100% quy tắc Hotspot, AdBlock 24/7 và dnsmasq."
    release_lock
    return 0
}

verify_rules() {
    [ -f "$STATE_FILE" ] || return 1
    active_if="$(awk -F'=' '$1=="ACTIVE_IFACE"{print $2}' "$STATE_FILE" 2>/dev/null)"
    [ -n "$active_if" ] || return 1
    is_sysfs_iface_up "$active_if" || return 1
    iptables -w -t filter -C FORWARD -i "$active_if" -j HSG_FWD_IN 2>/dev/null || return 1
    want_dnsmasq="$(awk -F'=' '$1=="DNSMASQ_ACTIVE"{print $2}' "$STATE_FILE" 2>/dev/null)"
    if [ "$want_dnsmasq" = "1" ]; then
        is_dnsmasq_running || return 1
        if [ "$ADBLOCK_HOSTS_ENABLED" = "1" ] || [ -n "$ADBLOCK_CUSTOM_DOMAINS" ]; then
            iptables -w -t nat -C PREROUTING -i "$active_if" -j HSG_NAT_DNS 2>/dev/null || return 1
        fi
    fi
    return 0
}

case "$1" in
    apply) apply_rules ;;
    clear) clear_rules ;;
    clear-all) clear_all_rules ;;
    sync-adblock) sync_adblock_only ;;
    fail-open-dns) fail_open_local_dns ;;
    client-update) client_update_mac "$2" ;;
    verify) verify_rules ;;
    *)
        echo "Usage: $0 {apply|clear|clear-all|sync-adblock|fail-open-dns|client-update <mac>|verify}" >&2
        exit 1
        ;;
esac
