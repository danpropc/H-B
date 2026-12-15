#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - Ultra-Light Event-Driven Single-FIFO Daemon
# Kiến trúc tiến trình siêu gọn (0% CPU khi nhàn rỗi, không vòng lặp sleep 1/2, không zombie):
# - 1 daemon quản lý chính duy nhất dùng 1 FIFO sự kiện:
#     1) `ip -o monitor link neigh` bắt tức thì sự kiện bật/tắt Hotspot & thiết bị mới kết nối
#     2) `inotifyd` theo dõi thay đổi cấu hình từ WebUI/CLI (kèm dự phòng SIGUSR1)
#     3) Bộ hẹn giờ thích ứng: 10s khi màn sáng / đang sạc / phát Wi-Fi; 60s khi tắt màn + không sạc
# - Kiểm tra nhiệt độ/pin/màn hình 100% bằng POSIX built-in `read < /sys/...` (0 fork lệnh ngoài)
# - Khi TẮT màn hình + KHÔNG cắm sạc (+ pin mát): TẠM DỪNG HOÀN TOÀN việc đọc cảm biến nhiệt độ
# - Giám sát dnsmasq :5354 (fail-open tự gỡ redirect nếu dnsmasq gặp sự cố)

case "$0" in
    */*) _D_DIR="${0%/*}" ;;
    *) _D_DIR="." ;;
esac
MODDIR="$(CDPATH= cd -- "$_D_DIR/.." 2>/dev/null && pwd)"
[ -d "$MODDIR/bin" ] || MODDIR="/data/adb/modules/hotspot_guard"

if [ "${ASH_STANDALONE:-0}" = "1" ] && [ -x /system/bin/sh ] && [ "${HSG_REEXEC_SYSSH:-0}" != "1" ]; then
    unset ASH_STANDALONE
    export HSG_REEXEC_SYSSH=1
    exec /system/bin/sh "$MODDIR/bin/daemon.sh" "$@"
fi
unset ASH_STANDALONE

. "$MODDIR/bin/common.sh"

ensure_data_dir

if [ -f "$PID_FILE" ]; then
    read -r old_pid < "$PID_FILE" 2>/dev/null || old_pid=""
    if [ -n "$old_pid" ] && [ "$old_pid" != "$$" ] && is_daemon_pid_alive "$old_pid"; then
        exit 0
    fi
fi
printf '%s\n' "$$" > "$PID_FILE"

CFG_STAMP="$DATA_DIR/.cfg_stamp"
THERMAL_STATE_FILE="$DATA_DIR/thermal_level"
EVENT_FIFO="$DATA_DIR/.events.$$.fifo"
TICK_FILE="$DATA_DIR/.tick_sec"

IPMON_PID=""
INOTIFY_PID=""
TICK_PID=""
DNS_RETRY_DONE=0

# Tìm 1 lần duy nhất nút backlight sysfs (0-fork cho toàn bộ vòng đời daemon)
BACKLIGHT_NODE=""
for bl in /sys/class/backlight/panel0-backlight/brightness /sys/class/backlight/*/brightness /sys/class/leds/lcd-backlight/brightness; do
    if [ -r "$bl" ]; then
        BACKLIGHT_NODE="$bl"
        break
    fi
done

# 0-fork timestamp từ /proc/uptime (giây nguyên)
uptime_sec() {
    if [ -r /proc/uptime ]; then
        read -r up_s _ < /proc/uptime 2>/dev/null || up_s="0"
        UP_NOW="${up_s%%.*}"
        case "$UP_NOW" in ''|*[!0-9]*) UP_NOW=0 ;; esac
    else
        UP_NOW=0
    fi
}

STOP_DAEMON=0
kill_children_of() {
    _kp="$1"
    [ -n "$_kp" ] || return 0
    if command -v pkill >/dev/null 2>&1; then
        pkill -P "$_kp" 2>/dev/null || true
    else
        for _ps in /proc/[0-9]*/stat; do
            [ -r "$_ps" ] || continue
            read -r _cpid _ _ _cppid _ < "$_ps" 2>/dev/null || continue
            if [ "$_cppid" = "$_kp" ]; then
                kill "$_cpid" 2>/dev/null || true
            fi
        done
    fi
    kill "$_kp" 2>/dev/null || true
}
cleanup() {
    kill_children_of "$IPMON_PID"
    kill_children_of "$INOTIFY_PID"
    kill_children_of "$TICK_PID"
    exec 3>&- 2>/dev/null || true
    wait 2>/dev/null || true
    rm -f "$EVENT_FIFO" "$TICK_FILE" "$PID_FILE" "$CFG_STAMP" 2>/dev/null
    exit 0
}
trap '' HUP PIPE
trap 'STOP_DAEMON=1; printf "STOP\n" >&3 2>/dev/null || true' INT TERM
trap 'printf "RELOAD\n" >&3 2>/dev/null || true' USR1

load_config
check_capabilities
: > "$CFG_STAMP" 2>/dev/null
[ -f "$RELOAD_FLAG" ] || : > "$RELOAD_FLAG" 2>/dev/null
printf '%s\n' "${POLL_INTERVAL:-10}" > "$TICK_FILE" 2>/dev/null

DAEMON_MODE="event_hybrid"
if [ "$CAP_IP_MONITOR" = "1" ] && [ "$CAP_INOTIFYD" = "1" ]; then
    DAEMON_MODE="event_driven"
elif [ "$CAP_IP_MONITOR" = "1" ]; then
    DAEMON_MODE="netlink_event"
else
    DAEMON_MODE="low_power_poll"
fi
printf '%s\n' "$DAEMON_MODE" > "$DATA_DIR/daemon_mode" 2>/dev/null

log_msg "H&B Daemon v${HSG_VERSION} khởi động (PID $$, mode=$DAEMON_MODE, MaxTemp=${BAT_MAX_TEMP_C}°C, LocalAdBlock=${ADBLOCK_LOCAL_ENABLED}, CoolHS=${HOTSPOT_COOL_MODE})"

last_state="init"
last_iface=""
last_clients_fp=""
fail_streak=0
last_client_reload=0
last_screen_state="unknown"
last_tick_val="${POLL_INTERVAL:-10}"
last_verify_up=0

reload_config_if_changed() {
    if [ ! -f "$CFG_STAMP" ] || [ "$CONFIG_FILE" -nt "$CFG_STAMP" ]; then
        load_config
        : > "$CFG_STAMP" 2>/dev/null
        return 0
    fi
    return 1
}

clients_fingerprint() {
    list_connected_client_pairs "$1" | sort | awk '{printf "%s=%s;", $1, $2}'
}

# 0-fork kiểm tra màn hình sáng (return 0 = sáng, return 1 = tắt)
is_screen_on() {
    if [ -n "$BACKLIGHT_NODE" ] && [ -r "$BACKLIGHT_NODE" ]; then
        read -r br < "$BACKLIGHT_NODE" 2>/dev/null || br=1
        case "$br" in
            ''|0) return 1 ;;
            *) return 0 ;;
        esac
    fi
    return 0
}

# 0-fork đọc trạng thái sạc pin (đặt biến BAT_CHG_STATE=1/0)
read_charging_flag_zero_fork() {
    BAT_CHG_STATE=0
    b_st=""
    if [ -r /sys/class/power_supply/battery/status ]; then
        read -r b_st < /sys/class/power_supply/battery/status 2>/dev/null || b_st=""
    fi
    case "$b_st" in
        Charging|Full|"Not charging") BAT_CHG_STATE=1 ;;
        *) BAT_CHG_STATE=0 ;;
    esac
}

# 0-fork phát hiện tắt/mở màn hình cho chế độ Ngủ Siêu Sâu (chỉ nén uclamp, KHÔNG force-idle)
check_screen_sleep_zero_fork() {
    [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_SCREEN_OFF_SLEEP" = "1" ] || return 0
    [ -n "$BACKLIGHT_NODE" ] || return 0

    if is_screen_on; then
        cur_scr="on"
    else
        cur_scr="off"
    fi

    if [ "$cur_scr" != "$last_screen_state" ]; then
        if [ "$cur_scr" = "off" ]; then
            sh "$MODDIR/bin/battery.sh" screen-off >/dev/null 2>&1 || true
        elif [ "$last_screen_state" = "off" ]; then
            sh "$MODDIR/bin/battery.sh" screen-on >/dev/null 2>&1 || true
        fi
        last_screen_state="$cur_scr"
    fi
}

# 0-fork kiểm tra Thermal Guard 4 cấp (35–45°C) & giới hạn % sạc
# Khi TẮT màn hình + KHÔNG cắm sạc + pin đang mát (Cấp 0): TẠM DỪNG hoàn toàn việc đọc cảm biến nhiệt độ!
check_thermal_and_charge_zero_fork() {
    [ "$BAT_OPT_ENABLED" = "1" ] || return 0

    read_charging_flag_zero_fork

    # 1. Giới hạn % sạc bảo vệ pin chai (chỉ chạy khi đang cắm sạc)
    if [ "$BAT_CHARGE_LIMIT_ENABLED" = "1" ] && [ "$BAT_CHG_STATE" = "1" ]; then
        sh "$MODDIR/bin/battery.sh" check-charge >/dev/null 2>&1 || true
    fi

    # 2. Thermal Guard 4 cấp
    [ "$BAT_THERMAL_GUARD" = "1" ] || return 0

    cur_lvl=0
    [ -r "$THERMAL_STATE_FILE" ] && read -r cur_lvl < "$THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
    case "$cur_lvl" in 0|1|2|3|4) ;; *) cur_lvl=0 ;; esac

    # Tiết kiệm pin tối đa: tắt màn + không sạc + đang mát (Cấp 0) + không phát Hotspot -> KHÔNG đọc cảm biến nhiệt!
    if [ "$BAT_CHG_STATE" != "1" ] && [ "$cur_lvl" -eq 0 ] && [ "$last_state" != "active" ]; then
        if [ -n "$BACKLIGHT_NODE" ] && ! is_screen_on; then
            return 0
        fi
    fi

    [ -r /sys/class/power_supply/battery/temp ] || return 0
    read -r t_now < /sys/class/power_supply/battery/temp 2>/dev/null || t_now=0
    case "$t_now" in ''|*[!0-9-]*) t_now=0 ;; esac

    hs_chg=0
    if [ "$HOTSPOT_COOL_MODE" = "1" ] && [ "$BAT_CHG_STATE" = "1" ] && [ -f "$HOTSPOT_ACTIVE_FLAG" ]; then
        hs_chg=1
    fi

    compute_thermal_thresholds "$BAT_MAX_TEMP_T" "$hs_chg"
    eval_thermal_level "$t_now" "$cur_lvl"

    if [ "$TH_NEXT_LVL" != "$cur_lvl" ]; then
        sh "$MODDIR/bin/battery.sh" thermal-step >/dev/null 2>&1 || true
    fi
}

# Cập nhật chu kỳ bộ hẹn giờ thích ứng (0-fork): 10s khi đang dùng/sạc/phát Wi-Fi; 60s khi tắt màn + không sạc
update_ticker_interval() {
    next_tick=60
    if [ "$last_state" = "active" ]; then
        next_tick="${POLL_INTERVAL:-10}"
    else
        read_charging_flag_zero_fork
        cur_lvl=0
        [ -r "$THERMAL_STATE_FILE" ] && read -r cur_lvl < "$THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
        if [ "$BAT_CHG_STATE" = "1" ] || [ "$cur_lvl" -ge 1 ] 2>/dev/null; then
            next_tick=10
        elif [ -n "$BACKLIGHT_NODE" ] && is_screen_on; then
            next_tick=10
        elif [ -z "$BACKLIGHT_NODE" ]; then
            next_tick=20
        else
            next_tick=60
        fi
    fi

    if [ "$next_tick" != "$last_tick_val" ]; then
        printf '%s\n' "$next_tick" > "$TICK_FILE" 2>/dev/null
        last_tick_val="$next_tick"
    fi
}

# Kiểm tra sức khỏe dnsmasq :5354 (0-fork kill -0) + Fail-open an toàn nếu chết
check_dnsmasq_health() {
    [ "$ENABLED" = "1" ] || return 0
    if [ "$ADBLOCK_LOCAL_ENABLED" = "1" ] || [ -f "$LOCAL_DNS_FLAG" ]; then
        if is_dnsmasq_running; then
            DNS_RETRY_DONE=0
        else
            if [ "$DNS_RETRY_DONE" = "0" ]; then
                DNS_RETRY_DONE=1
                log_msg "Phát hiện dnsmasq :5354 ngừng chạy -> thử khởi động lại 1 lần."
                sh "$MODDIR/bin/engine.sh" sync-adblock >/dev/null 2>&1 || true
                if ! is_dnsmasq_running && [ -f "$LOCAL_DNS_FLAG" ]; then
                    sh "$MODDIR/bin/engine.sh" fail-open-dns >/dev/null 2>&1 || true
                fi
            elif [ -f "$LOCAL_DNS_FLAG" ]; then
                sh "$MODDIR/bin/engine.sh" fail-open-dns >/dev/null 2>&1 || true
            fi
        fi
    fi
}

reconcile_network_state() {
    ev_reason="${1:-tick}"

    if [ "$ENABLED" != "1" ]; then
        if [ "$last_state" != "disabled" ]; then
            sh "$MODDIR/bin/engine.sh" clear-all >/dev/null 2>&1 || true
            update_module_prop_status inactive
            last_state="disabled"
            last_iface=""
            last_clients_fp=""
            fail_streak=0
        fi
        return 0
    fi

    cur_iface="$(detect_hotspot_iface 2>/dev/null || true)"

    if [ -n "$cur_iface" ]; then
        if [ "$last_state" != "active" ] || [ "$cur_iface" != "$last_iface" ]; then
            log_msg "Phát hiện Wi-Fi Hotspot hoạt động trên giao diện: $cur_iface"
            sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1 || true
            last_state="active"
            last_iface="$cur_iface"
            last_clients_fp="$(clients_fingerprint "$cur_iface")"
            fail_streak=0
            uptime_sec
            last_client_reload="$UP_NOW"
            last_verify_up="$UP_NOW"
        else
            need_reapply=0
            uptime_sec
            # Chỉ kiểm tra verify định kỳ >= 20s hoặc khi có reload/link event để tiết kiệm CPU
            if [ "$ev_reason" = "reload" ] || [ $((UP_NOW - last_verify_up)) -ge 20 ]; then
                last_verify_up="$UP_NOW"
                if ! sh "$MODDIR/bin/engine.sh" verify >/dev/null 2>&1; then
                    fail_streak=$((fail_streak + 1))
                    if [ "$fail_streak" -le 2 ]; then
                        log_msg "Quy tắc bị hệ thống làm mới (lần $fail_streak) -> nạp lại trên $cur_iface"
                        need_reapply=1
                    else
                        fail_streak=0
                    fi
                else
                    fail_streak=0
                fi
            fi

            if [ "$need_reapply" = "0" ] && { [ "$SPEED_LIMIT_SCOPE" = "per_device" ] || [ -n "$CLIENT_LIMITS" ] || [ -n "$WHITELIST_MACS" ] || [ -n "$BLOCKED_MACS" ]; }; then
                if [ "$ev_reason" = "neigh" ] || [ "$ev_reason" = "tick" ]; then
                    cur_fp="$(clients_fingerprint "$cur_iface")"
                    if [ "$cur_fp" != "$last_clients_fp" ]; then
                        if [ $((UP_NOW - last_client_reload)) -ge 15 ]; then
                            log_msg "Thiết bị kết nối Hotspot thay đổi -> cập nhật nhánh tc HTB trên $cur_iface"
                            need_reapply=1
                            last_client_reload="$UP_NOW"
                        fi
                        last_clients_fp="$cur_fp"
                    fi
                fi
            fi

            if [ "$need_reapply" = "1" ]; then
                sh "$MODDIR/bin/engine.sh" apply >/dev/null 2>&1 || true
            fi
        fi
    else
        if [ "$last_state" = "active" ]; then
            log_msg "Wi-Fi Hotspot đã tắt ($last_iface) -> dọn quy tắc Hotspot & tắt Cool Mode."
            sh "$MODDIR/bin/engine.sh" clear >/dev/null 2>&1 || true
            last_state="idle"
            last_iface=""
            last_clients_fp=""
            fail_streak=0
        elif [ "$last_state" != "idle" ]; then
            sh "$MODDIR/bin/engine.sh" sync-adblock >/dev/null 2>&1 || true
            update_module_prop_status ready
            last_state="idle"
        fi
    fi
}

# Khởi tạo trạng thái ngay khi khởi động
check_screen_sleep_zero_fork
check_thermal_and_charge_zero_fork
reconcile_network_state init
update_ticker_interval

# Khởi tạo FIFO hướng sự kiện duy nhất
rm -f "$EVENT_FIFO" 2>/dev/null
if mkfifo "$EVENT_FIFO" 2>/dev/null; then
    exec 3<>"$EVENT_FIFO"

    # Producer 1: Netlink ip monitor link neigh (ngủ hoàn toàn trong kernel, 0% CPU)
    if [ "$CAP_IP_MONITOR" = "1" ]; then
        (
            ip -o monitor link neigh 2>/dev/null | while IFS= read -r mline; do
                case "$mline" in
                    *" ap"*|*" swlan"*|*" softap"*|*" wlan1"*|*" wlan2"*|*" wlan3"*|*" rndis"*|*" ncm"*)
                        printf 'NET %s\n' "$mline"
                        ;;
                esac
            done
        ) >&3 2>/dev/null &
        IPMON_PID="$!"
    fi

    # Producer 2: inotifyd theo dõi thay đổi cấu hình từ WebUI/CLI (0% CPU)
    if [ "$CAP_INOTIFYD" = "1" ]; then
        ino_cmd="$(find_inotifyd_cmd 2>/dev/null || true)"
        if [ -n "$ino_cmd" ]; then
            # shellcheck disable=SC2086
            $ino_cmd - "$RELOAD_FLAG":w 2>/dev/null | while IFS= read -r _; do
                printf 'RELOAD\n'
            done >&3 2>/dev/null &
            INOTIFY_PID="$!"
        fi
    fi

    # Producer 3: Bộ hẹn giờ thích ứng (đọc chu kỳ bằng builtin read, dừng ngay khi nhận SIGTERM)
    (
        _spid=""
        trap '[ -n "$_spid" ] && kill "$_spid" 2>/dev/null; exit 0' TERM INT
        while true; do
            sec=10
            [ -r "$TICK_FILE" ] && read -r sec < "$TICK_FILE" 2>/dev/null || sec=10
            case "$sec" in ''|*[!0-9]*) sec=10 ;; esac
            [ "$sec" -lt 5 ] && sec=5
            sleep "$sec" &
            _spid="$!"
            wait "$_spid" 2>/dev/null || break
            _spid=""
            printf 'TICK\n'
        done
    ) >&3 2>/dev/null &
    TICK_PID="$!"

    # Vòng lặp hướng sự kiện chính (block trên read <&3 -> 0% CPU khi nhàn rỗi!)
    # Lưu ý: khi SIGUSR1 ngắt read (EINTR), read trả mã khác 0 -> phải continue thay vì thoát vòng lặp!
    while [ "$STOP_DAEMON" = "0" ]; do
        ev_msg=""
        if ! IFS= read -r ev_msg <&3; then
            [ "$STOP_DAEMON" = "1" ] && break
            continue
        fi
        [ "$STOP_DAEMON" = "1" ] && break
        case "$ev_msg" in
            STOP*)
                break
                ;;
            RELOAD*)
                reload_config_if_changed || true
                check_screen_sleep_zero_fork
                check_thermal_and_charge_zero_fork
                reconcile_network_state reload
                update_ticker_interval
                ;;
            NET*)
                reload_config_if_changed || true
                case "$ev_msg" in
                    *" lladdr "*|*" REACHABLE"*|*" STALE"*|*" DELAY"*|*" PROBE"*|*" FAILED"*)
                        reconcile_network_state neigh
                        ;;
                    *)
                        reconcile_network_state link
                        ;;
                esac
                update_ticker_interval
                ;;
            TICK*)
                reload_config_if_changed || true
                check_screen_sleep_zero_fork
                check_thermal_and_charge_zero_fork
                check_dnsmasq_health
                reconcile_network_state tick
                update_ticker_interval
                ;;
        esac
    done
else
    # Fallback tối giản nếu môi trường không cho tạo FIFO
    while [ "$STOP_DAEMON" = "0" ]; do
        reload_config_if_changed || true
        check_screen_sleep_zero_fork
        check_thermal_and_charge_zero_fork
        check_dnsmasq_health
        reconcile_network_state tick
        update_ticker_interval
        sleep "${last_tick_val:-10}"
    done
fi

cleanup
