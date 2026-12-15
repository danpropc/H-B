#!/system/bin/sh
# H&B (Hotspot and Battery manager) v2.0.0 - 24/7 Extreme Battery, Hotspot Cool Mode & 4-Stage Thermal Guard (35–45°C)
# Tối ưu ổn định cho ColorOS 15.0.0.861 (Android 15 / Snapdragon 8 Gen 2 / oplus_chg) & pin chai ~78%:
# - KHÔNG khóa tần số quét 60Hz (giữ nguyên 120Hz/LTPO thích ứng mượt mà 100%)
# - Thermal Guard 4 cấp nội suy tỷ lệ thuận theo mức nhiệt tối đa người dùng chọn (35°C – 45°C, bước 0.5°C)
# - Hotspot Cool Mode: tự hạ nhẹ trần Big/Prime, hạn chế đồng bộ nền & hạ ngưỡng Thermal Guard sớm hơn 1.0°C khi vừa phát Wi-Fi vừa sạc
# - Tương thích Android 15 Doze (cmd device_config device_idle), KHÔNG force-idle gây trễ thông báo
# - Không placebo, không chmod 444, khôi phục 100% thiết lập gốc khi tắt/gỡ

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

DRY_RUN="${HSG_DRY_RUN:-0}"
BAT_BACKUP_DIR="$DATA_DIR/bat_backup"
BAT_APPLIED_FLAG="$DATA_DIR/.bat_applied"
BAT_HOTSPOT_FLAG="$DATA_DIR/.bat_hotspot_applied"
BAT_HS_COOL_FLAG="$DATA_DIR/.hotspot_cool_active"
BAT_HS_COOL_STANDBY_FLAG="$DATA_DIR/.hotspot_cool_standby"
BAT_CHARGE_PAUSED_FLAG="$DATA_DIR/.bat_charge_paused"
BAT_THERMAL_STATE_FILE="$DATA_DIR/thermal_level"
BAT_THERMAL_CHG_PAUSED="$DATA_DIR/.thermal_chg_paused"
BAT_SCREEN_SLEEP_FLAG="$DATA_DIR/.screen_sleep"
V2_MIGRATED_FLAG="$DATA_DIR/.v2_migrated"
GPU_MAX_BACKUP_FILE="$DATA_DIR/.gpu_max_orig"
CHG_CURR_BACKUP_FILE="$DATA_DIR/.chg_curr_orig"
USB_CURR_BACKUP_FILE="$DATA_DIR/.usb_curr_orig"

run_cmd() {
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: %s\n' "$*"
        return 0
    fi
    "$@" >/dev/null 2>&1
}

backup_setting() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && return 0
    command -v settings >/dev/null 2>&1 || return 0
    mkdir -p "$BAT_BACKUP_DIR" 2>/dev/null
    bf="$BAT_BACKUP_DIR/${ns}_${key}.orig"
    if [ ! -f "$bf" ]; then
        orig="$(settings get "$ns" "$key" 2>/dev/null)"
        [ -z "$orig" ] && orig="null"
        printf '%s' "$orig" > "$bf" 2>/dev/null
    fi
}

restore_setting() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && { run_cmd settings delete "$ns" "$key"; return 0; }
    command -v settings >/dev/null 2>&1 || return 0
    bf="$BAT_BACKUP_DIR/${ns}_${key}.orig"
    [ -f "$bf" ] || return 0
    orig="$(cat "$bf" 2>/dev/null)"
    if [ "$orig" = "null" ] || [ -z "$orig" ]; then
        settings delete "$ns" "$key" >/dev/null 2>&1
    else
        settings put "$ns" "$key" "$orig" >/dev/null 2>&1
    fi
    rm -f "$bf" 2>/dev/null
}

backup_devcfg() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && return 0
    command -v cmd >/dev/null 2>&1 || return 0
    mkdir -p "$BAT_BACKUP_DIR" 2>/dev/null
    bf="$BAT_BACKUP_DIR/devcfg_${ns}_${key}.orig"
    if [ ! -f "$bf" ]; then
        orig="$(cmd device_config get "$ns" "$key" 2>/dev/null)"
        [ -z "$orig" ] && orig="null"
        printf '%s' "$orig" > "$bf" 2>/dev/null
    fi
}

restore_devcfg() {
    ns="$1"
    key="$2"
    [ "$DRY_RUN" = "1" ] && { run_cmd cmd device_config delete "$ns" "$key"; return 0; }
    command -v cmd >/dev/null 2>&1 || return 0
    bf="$BAT_BACKUP_DIR/devcfg_${ns}_${key}.orig"
    [ -f "$bf" ] || return 0
    orig="$(cat "$bf" 2>/dev/null)"
    if [ "$orig" = "null" ] || [ -z "$orig" ]; then
        cmd device_config delete "$ns" "$key" >/dev/null 2>&1
    else
        cmd device_config put "$ns" "$key" "$orig" >/dev/null 2>&1
    fi
    rm -f "$bf" 2>/dev/null
}

write_sysfs() {
    path="$1"
    val="$2"
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: write %s -> %s\n' "$val" "$path"
        return 0
    fi
    if [ -w "$path" ]; then
        printf '%s' "$val" > "$path" 2>/dev/null || true
    fi
}

# Tự động gỡ bỏ mọi thiết lập ép 60Hz cũ & force-idle sót lại từ phiên bản trước (1.x -> 2.0)
cleanup_legacy_refresh_and_doze() {
    rm -f "$DATA_DIR/.thermal_60hz" 2>/dev/null

    if [ "$DRY_RUN" = "1" ]; then
        run_cmd settings delete system peak_refresh_rate
        run_cmd settings delete system min_refresh_rate
        run_cmd dumpsys deviceidle unforce
        return 0
    fi

    if command -v settings >/dev/null 2>&1; then
        for rkey in peak_refresh_rate min_refresh_rate; do
            bf="$BAT_BACKUP_DIR/system_${rkey}.orig"
            if [ -f "$bf" ]; then
                restore_setting system "$rkey"
            else
                cur_rr="$(settings get system "$rkey" 2>/dev/null || true)"
                case "$cur_rr" in
                    60|60.0|60.00)
                        settings delete system "$rkey" >/dev/null 2>&1 || true
                        ;;
                esac
            fi
        done

        # Chỉ khôi phục oplus_customize_screen_refresh_rate nếu từng có bản sao lưu trước đó
        for ons in secure system; do
            obf="$BAT_BACKUP_DIR/${ons}_oplus_customize_screen_refresh_rate.orig"
            if [ -f "$obf" ]; then
                restore_setting "$ons" oplus_customize_screen_refresh_rate
            fi
        done
    fi

    if command -v dumpsys >/dev/null 2>&1; then
        dumpsys deviceidle unforce >/dev/null 2>&1 || true
    fi
}

migrate_legacy_once() {
    ensure_data_dir
    if [ "$DRY_RUN" = "1" ] || [ ! -f "$V2_MIGRATED_FLAG" ]; then
        cleanup_legacy_refresh_and_doze
        if [ "$DRY_RUN" != "1" ]; then
            : > "$V2_MIGRATED_FLAG" 2>/dev/null
            log_msg "H&B v2.0.0: đã khôi phục thiết lập tần số quét gốc (gỡ khóa 60Hz) & unforce Doze."
        fi
    fi
}

# Tìm nút ngắt/mở sạc (hỗ trợ OPPO/OnePlus oplus_chg & Android chuẩn)
find_charge_ctrl_node() {
    if [ -n "${HSG_MOCK_CHG_NODE:-}" ]; then
        printf '%s' "$HSG_MOCK_CHG_NODE"
        return 0
    fi
    for node in \
        /sys/class/oplus_chg/battery/mmi_charging_enable \
        /sys/class/power_supply/battery/mmi_charging_enable \
        /sys/class/power_supply/battery/charging_enabled \
        /sys/class/power_supply/battery/input_suspend
    do
        if [ -w "$node" ]; then
            printf '%s' "$node"
            return 0
        fi
    done
    return 1
}

# Kiểm tra máy có ít nhất 1 node giảm dòng sạc (sạc duy trì siêu mát)
find_charge_throttle_node() {
    if [ -n "${HSG_MOCK_COOLDOWN_NODE:-}" ]; then
        printf '%s' "$HSG_MOCK_COOLDOWN_NODE"
        return 0
    fi
    if [ -n "${HSG_MOCK_CURR_NODE:-}" ]; then
        printf '%s' "$HSG_MOCK_CURR_NODE"
        return 0
    fi
    for node in \
        /sys/class/oplus_chg/battery/cool_down \
        /sys/class/power_supply/battery/cool_down \
        /sys/class/oplus_chg/battery/bcc_current \
        /sys/class/power_supply/battery/constant_charge_current_max \
        /sys/class/power_supply/usb/current_max \
        /sys/class/power_supply/usb/input_current_limit
    do
        if [ -w "$node" ]; then
            printf '%s' "$node"
            return 0
        fi
    done
    return 1
}

set_charging_state() {
    want="$1" # enable | disable
    node="$(find_charge_ctrl_node 2>/dev/null || true)"
    [ -n "$node" ] || return 1

    case "$node" in
        *input_suspend)
            if [ "$want" = "disable" ]; then
                write_sysfs "$node" "1"
            else
                write_sysfs "$node" "0"
            fi
            ;;
        *)
            if [ "$want" = "disable" ]; then
                write_sysfs "$node" "0"
            else
                write_sysfs "$node" "1"
            fi
            ;;
    esac
    return 0
}

# Điều tiết dòng sạc theo 4 mức (0=gốc, 1=~2A, 2=~1.2A, 3=duy trì siêu mát ~500-600mA)
set_charging_throttle_level() {
    lvl="$1"
    wrote=0

    # 1. OPPO/OnePlus oplus_chg cool_down
    cd_val=0
    case "$lvl" in
        1) cd_val=2 ;;
        2) cd_val=4 ;;
        3) cd_val=6 ;;
        *) cd_val=0 ;;
    esac
    if [ -n "${HSG_MOCK_COOLDOWN_NODE:-}" ]; then
        write_sysfs "$HSG_MOCK_COOLDOWN_NODE" "$cd_val"
        wrote=1
    else
        for node in /sys/class/oplus_chg/battery/cool_down /sys/class/power_supply/battery/cool_down; do
            if [ -w "$node" ]; then
                write_sysfs "$node" "$cd_val"
                wrote=1
                break
            fi
        done
    fi

    # 2. OPPO bcc_current (mA)
    bcc_val=0
    case "$lvl" in
        1) bcc_val=2000 ;;
        2) bcc_val=1200 ;;
        3) bcc_val=600 ;;
        *) bcc_val=0 ;;
    esac
    if [ -w "/sys/class/oplus_chg/battery/bcc_current" ]; then
        write_sysfs "/sys/class/oplus_chg/battery/bcc_current" "$bcc_val"
        wrote=1
    fi

    # 3. Battery constant_charge_current_max (µA)
    cc_node="${HSG_MOCK_CURR_NODE:-/sys/class/power_supply/battery/constant_charge_current_max}"
    if [ -n "${HSG_MOCK_CURR_NODE:-}" ] || [ -w "$cc_node" ]; then
        if [ "$DRY_RUN" != "1" ] && [ ! -f "$CHG_CURR_BACKUP_FILE" ] && [ -r "$cc_node" ]; then
            read -r orig_cc < "$cc_node" 2>/dev/null || orig_cc=""
            case "$orig_cc" in ''|*[!0-9]*) ;; *) printf '%s\n' "$orig_cc" > "$CHG_CURR_BACKUP_FILE" 2>/dev/null ;; esac
        fi
        cc_orig="5000000"
        [ -r "$CHG_CURR_BACKUP_FILE" ] && read -r cc_orig < "$CHG_CURR_BACKUP_FILE" 2>/dev/null || cc_orig="5000000"
        case "$lvl" in
            1) cc_val=2000000 ;;
            2) cc_val=1200000 ;;
            3) cc_val=600000 ;;
            *) cc_val="$cc_orig" ;;
        esac
        write_sysfs "$cc_node" "$cc_val"
        wrote=1
    fi

    # 4. USB input current limit (µA)
    for unode in /sys/class/power_supply/usb/current_max /sys/class/power_supply/usb/input_current_limit; do
        if [ -w "$unode" ]; then
            if [ "$DRY_RUN" != "1" ] && [ ! -f "$USB_CURR_BACKUP_FILE" ] && [ -r "$unode" ]; then
                read -r orig_uc < "$unode" 2>/dev/null || orig_uc=""
                case "$orig_uc" in ''|*[!0-9]*) ;; *) printf '%s\n' "$orig_uc" > "$USB_CURR_BACKUP_FILE" 2>/dev/null ;; esac
            fi
            uc_orig="3000000"
            [ -r "$USB_CURR_BACKUP_FILE" ] && read -r uc_orig < "$USB_CURR_BACKUP_FILE" 2>/dev/null || uc_orig="3000000"
            case "$lvl" in
                1) uc_val=1500000 ;;
                2) uc_val=1000000 ;;
                3) uc_val=500000 ;;
                *) uc_val="$uc_orig" ;;
            esac
            write_sysfs "$unode" "$uc_val"
            wrote=1
            break
        fi
    done

    [ "$wrote" = "1" ] && return 0
    return 1
}

# Hạ đỉnh xung GPU Adreno (kgsl-3d0) an toàn
apply_gpu_cap_pct() {
    pct="$1"
    gpu_dir="${HSG_GPU_DIR:-/sys/class/kgsl/kgsl-3d0/devfreq}"
    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: gpu cap %s%% (%s)\n' "$pct" "$gpu_dir"
        return 0
    fi
    [ -d "$gpu_dir" ] || return 0
    [ -w "$gpu_dir/max_freq" ] || return 0

    if [ ! -f "$GPU_MAX_BACKUP_FILE" ] && [ -r "$gpu_dir/max_freq" ]; then
        read -r gorig < "$gpu_dir/max_freq" 2>/dev/null || gorig=""
        [ -n "$gorig" ] && printf '%s\n' "$gorig" > "$GPU_MAX_BACKUP_FILE" 2>/dev/null
    fi
    [ -f "$GPU_MAX_BACKUP_FILE" ] || return 0
    read -r gmax < "$GPU_MAX_BACKUP_FILE" 2>/dev/null || return 0
    case "$gmax" in ''|*[!0-9]*) return 0 ;; esac

    if [ "$pct" -ge 100 ]; then
        write_sysfs "$gpu_dir/max_freq" "$gmax"
        return 0
    fi

    target=$(( (gmax * pct) / 100 ))
    if [ -r "$gpu_dir/available_frequencies" ]; then
        picked="$(tr ' ' '\n' < "$gpu_dir/available_frequencies" | awk -v t="$target" '$1+0 > 0 && $1+0 <= t { if ($1+0 > best) best = $1+0 } END { if (best > 0) print best }')"
        [ -n "$picked" ] && target="$picked"
    fi
    write_sysfs "$gpu_dir/max_freq" "$target"
}

# Áp dụng trần CPU theo thông số cụ thể (u_top, u_fg, u_bg, big_freq_pct) — KHÔNG chmod 444!
apply_cpu_limits_custom() {
    u_top="$1"
    u_fg="$2"
    u_bg="$3"
    freq_pct="$4"

    write_sysfs "/dev/cpuctl/top-app/cpu.uclamp.max" "$u_top"
    write_sysfs "/dev/cpuctl/foreground/cpu.uclamp.max" "$u_fg"
    write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "$u_bg"
    write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "$u_bg"

    if [ "$DRY_RUN" = "1" ]; then
        printf 'DRY_RUN: cap big/prime cpufreq to %s%% (writable, no chmod 444)\n' "$freq_pct"
        return 0
    fi

    for pol in /sys/devices/system/cpu/cpufreq/policy*; do
        [ -d "$pol" ] || continue
        pname="${pol##*/}"
        [ "$pname" = "policy0" ] && continue
        [ -r "$pol/cpuinfo_max_freq" ] && [ -w "$pol/scaling_max_freq" ] || continue
        read -r fmax < "$pol/cpuinfo_max_freq" 2>/dev/null || continue
        case "$fmax" in ''|*[!0-9]*) continue ;; esac
        if [ "$freq_pct" -ge 100 ]; then
            write_sysfs "$pol/scaling_max_freq" "$fmax"
            continue
        fi
        target=$(( (fmax * freq_pct) / 100 ))
        if [ -r "$pol/scaling_available_frequencies" ]; then
            picked="$(tr ' ' '\n' < "$pol/scaling_available_frequencies" | awk -v t="$target" '$1+0 > 0 && $1+0 <= t { if ($1+0 > best) best = $1+0 } END { if (best > 0) print best }')"
            [ -n "$picked" ] && target="$picked"
        fi
        write_sysfs "$pol/scaling_max_freq" "$target"
    done
}

# Đọc nhiệt độ pin theo 1/10 độ C (0 fork)
read_temp_tenths() {
    t_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/temp"
    if [ -r "$t_file" ]; then
        read -r tv < "$t_file" 2>/dev/null || tv=0
        case "$tv" in ''|*[!0-9-]*) printf '0' ;; *) printf '%s' "$tv" ;; esac
    else
        printf '0'
    fi
}

is_battery_charging() {
    s_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/status"
    [ -r "$s_file" ] || return 1
    read -r bst < "$s_file" 2>/dev/null || bst=""
    case "$bst" in
        Charging|"Not charging"|Full) return 0 ;;
        *) return 1 ;;
    esac
}

is_hotspot_and_charging() {
    [ "$HOTSPOT_COOL_MODE" = "1" ] || return 1
    if [ -f "$HOTSPOT_ACTIVE_FLAG" ] || [ -f "$BAT_HS_COOL_FLAG" ]; then
        is_battery_charging && return 0
    fi
    return 1
}

resume_thermal_charge_if_paused() {
    if [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
    fi
}

apply_baseline_cpu_gpu() {
    if [ -f "$BAT_HS_COOL_FLAG" ] && [ "$HOTSPOT_COOL_MODE" = "1" ]; then
        # Trong Hotspot Cool Mode: giữ trần Big/Prime dịu hơn (72% / uclamp 60/50/8) hoặc giữ mức extreme nếu thấp hơn
        if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_CPU_POWER_CAP" = "1" ] && [ "$BAT_PROFILE" = "extreme" ]; then
            apply_cpu_limits_custom 55 45 8 70
            apply_gpu_cap_pct 80
        else
            apply_cpu_limits_custom 60 50 8 72
            apply_gpu_cap_pct 80
        fi
        return 0
    fi
    if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_CPU_POWER_CAP" = "1" ]; then
        apply_cpu_cap
    else
        restore_cpu_cap
    fi
}

# ===== 4-STAGE CONTINUOUS COOL-CHARGE THERMAL GUARD (35°C – 45°C, KHÔNG KHÓA 60Hz) =====
thermal_step() {
    load_config
    ensure_data_dir

    if [ "$BAT_OPT_ENABLED" != "1" ] || [ "$BAT_THERMAL_GUARD" != "1" ]; then
        clear_thermal_guard
        return 0
    fi

    t_now="$(read_temp_tenths)"
    hs_chg=0
    is_hotspot_and_charging && hs_chg=1
    compute_thermal_thresholds "$BAT_MAX_TEMP_T" "$hs_chg"

    cur_lvl=0
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
    case "$cur_lvl" in 0|1|2|3|4) ;; *) cur_lvl=0 ;; esac

    eval_thermal_level "$t_now" "$cur_lvl"
    next_lvl="$TH_NEXT_LVL"

    if [ "$next_lvl" = "$cur_lvl" ] && [ "$DRY_RUN" != "1" ]; then
        return 0
    fi

    temp_disp="$((t_now / 10)).$(( (t_now < 0 ? -t_now : t_now) % 10 ))"
    eff_disp="$((TH_EFF_T / 10)).$((TH_EFF_T % 10))"
    printf '%s\n' "$next_lvl" > "$BAT_THERMAL_STATE_FILE" 2>/dev/null

    case "$next_lvl" in
        4)
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 3 || true
                if set_charging_state disable; then
                    : > "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
                fi
            fi
            apply_cpu_limits_custom 28 20 5 42
            apply_gpu_cap_pct 40
            log_msg "Thermal Guard Cấp 4 KHẨN CẤP (${temp_disp}°C / mục tiêu ${eff_disp}°C): tạm ngắt sạc làm mát, CPU 42%/uclamp 28%, GPU 40% (giữ nguyên 120Hz)."
            ;;
        3)
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                if [ "$BAT_THERMAL_KEEP_CHARGING" = "1" ]; then
                    if set_charging_throttle_level 3; then
                        resume_thermal_charge_if_paused
                    else
                        if set_charging_state disable; then
                            : > "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
                        fi
                    fi
                else
                    set_charging_throttle_level 3 || true
                    if set_charging_state disable; then
                        : > "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
                    fi
                fi
            fi
            apply_cpu_limits_custom 34 24 5 48
            apply_gpu_cap_pct 48
            log_msg "Thermal Guard Cấp 3 (${temp_disp}°C / mục tiêu ${eff_disp}°C): sạc duy trì siêu mát (~500-600mA), CPU 48%/uclamp 34%, GPU 48%."
            ;;
        2)
            resume_thermal_charge_if_paused
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 2 || true
            fi
            apply_cpu_limits_custom 44 34 8 58
            apply_gpu_cap_pct 60
            log_msg "Thermal Guard Cấp 2 (${temp_disp}°C / mục tiêu ${eff_disp}°C): sạc chậm mát (~1.2A / cool_down=4), CPU 58%/uclamp 44%, GPU 60%."
            ;;
        1)
            resume_thermal_charge_if_paused
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 1 || true
            fi
            apply_cpu_limits_custom 52 42 12 68
            apply_gpu_cap_pct 75
            log_msg "Thermal Guard Cấp 1 (${temp_disp}°C / mục tiêu ${eff_disp}°C): giảm sạc sớm (~2A / cool_down=2), CPU 68%/uclamp 52%, GPU 75%."
            ;;
        0)
            resume_thermal_charge_if_paused
            set_charging_throttle_level 0 || true
            apply_baseline_cpu_gpu
            log_msg "Thermal Guard Cấp 0 (${temp_disp}°C - mát): khôi phục dòng sạc & mức nền bình thường."
            ;;
    esac
}

clear_thermal_guard() {
    if [ -f "$BAT_THERMAL_CHG_PAUSED" ] || [ "$DRY_RUN" = "1" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
    fi
    set_charging_throttle_level 0 || true
    apply_gpu_cap_pct 100
    printf '0\n' > "$BAT_THERMAL_STATE_FILE" 2>/dev/null
}

# Kiểm tra ngưỡng % sạc bảo vệ pin chai (hysteresis 3%)
check_charge_limit() {
    load_config
    if [ "$BAT_OPT_ENABLED" != "1" ] || [ "$BAT_CHARGE_LIMIT_ENABLED" != "1" ]; then
        if [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            if [ ! -f "$BAT_THERMAL_CHG_PAUSED" ]; then
                set_charging_state enable || true
            fi
            rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
            log_msg "Đã mở lại sạc pin (tắt giới hạn % sạc)."
        fi
        return 0
    fi

    cap_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/capacity"
    [ -r "$cap_file" ] || return 0
    read -r cap < "$cap_file" 2>/dev/null || return 0
    case "$cap" in ''|*[!0-9]*) return 0 ;; esac

    limit="$BAT_CHARGE_LIMIT_PCT"
    resume=$((limit - 3))
    [ "$resume" -lt 50 ] && resume=50

    if [ "$cap" -ge "$limit" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            if set_charging_state disable; then
                : > "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
                log_msg "Bảo vệ pin: Đạt ${cap}% (>= ${limit}%) -> tạm ngắt sạc."
            fi
        fi
    elif [ "$cap" -le "$resume" ] && [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
        if [ ! -f "$BAT_THERMAL_CHG_PAUSED" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
        log_msg "Bảo vệ pin: Pin còn ${cap}% (<= ${resume}%) -> cho phép sạc lại."
    fi
}

# Android 15 / ColorOS 15.0.0.861 Doze: áp dụng cả device_config (Android 12-15) & device_idle_constants
apply_doze() {
    if [ "$BAT_AGGRESSIVE_DOZE" = "1" ]; then
        backup_setting global device_idle_constants
        run_cmd settings put global device_idle_constants "inactive_to=30000,sensing_to=0,locating_to=0,location_accuracy=20.0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=30000,max_idle_pending_to=60000,idle_pending_factor=2.0,idle_to=1800000,max_idle_to=21600000,idle_factor=2.0,min_time_to_alarm=300000"

        if [ "$DRY_RUN" = "1" ] || command -v cmd >/dev/null 2>&1; then
            for kv in \
                "inactive_to:30000" \
                "sensing_to:0" \
                "locating_to:0" \
                "motion_inactive_to:0" \
                "idle_after_inactive_to:0" \
                "idle_pending_to:30000"
            do
                dk="${kv%%:*}"
                dv="${kv##*:}"
                backup_devcfg device_idle "$dk"
                run_cmd cmd device_config put device_idle "$dk" "$dv" || true
            done
        fi
    else
        restore_doze
    fi
}

restore_doze() {
    restore_setting global device_idle_constants
    for dk in inactive_to sensing_to locating_to motion_inactive_to idle_after_inactive_to idle_pending_to; do
        restore_devcfg device_idle "$dk"
    done
}

apply_cpu_cap() {
    if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
        if [ "$BAT_PROFILE" = "extreme" ]; then
            apply_cpu_limits_custom 55 45 12 70
            apply_gpu_cap_pct 80
        else
            apply_cpu_limits_custom 75 65 25 85
            apply_gpu_cap_pct 100
        fi
    else
        restore_cpu_cap
    fi
}

restore_cpu_cap() {
    apply_cpu_limits_custom max max max 100
    apply_gpu_cap_pct 100
}

apply_bg_scan_tweaks() {
    if [ "$BAT_DISABLE_BG_SCAN" = "1" ]; then
        backup_setting global wifi_scan_always_enabled
        backup_setting global ble_scan_always_enabled
        backup_setting global mobile_data_always_on
        backup_setting global cached_apps_freezer
        backup_setting global app_standby_enabled
        backup_setting global adaptive_battery_management_enabled
        backup_setting global activity_starts_logging_enabled
        backup_setting secure send_action_app_error

        run_cmd settings put global wifi_scan_always_enabled 0
        run_cmd settings put global ble_scan_always_enabled 0
        run_cmd settings put global mobile_data_always_on 0
        run_cmd settings put global cached_apps_freezer enabled
        run_cmd settings put global app_standby_enabled 1
        run_cmd settings put global adaptive_battery_management_enabled 1
        run_cmd settings put global activity_starts_logging_enabled 0
        run_cmd settings put secure send_action_app_error 0
    else
        restore_setting global wifi_scan_always_enabled
        restore_setting global ble_scan_always_enabled
        restore_setting global mobile_data_always_on
        restore_setting global cached_apps_freezer
        restore_setting global app_standby_enabled
        restore_setting global adaptive_battery_management_enabled
        restore_setting global activity_starts_logging_enabled
        restore_setting secure send_action_app_error
    fi
}

set_android_power_saver() {
    want="$1" # 1 | 0
    if [ "$DRY_RUN" = "1" ]; then
        run_cmd cmd power set-mode "$want"
        return 0
    fi
    if command -v cmd >/dev/null 2>&1; then
        cmd power set-mode "$want" >/dev/null 2>&1 && return 0
    fi
    if command -v settings >/dev/null 2>&1; then
        settings put global low_power "$want" >/dev/null 2>&1 || true
    fi
}

apply_always_battery_saver() {
    if [ "$BAT_ALWAYS_BATTERY_SAVER" = "1" ]; then
        backup_setting global low_power
        backup_setting global low_power_sticky
        set_android_power_saver 1
        run_cmd settings put global low_power_sticky 1
    else
        if [ ! -f "$BAT_HOTSPOT_FLAG" ]; then
            if [ -f "$BAT_BACKUP_DIR/global_low_power.orig" ] || [ "$DRY_RUN" = "1" ]; then
                set_android_power_saver 0
            fi
            restore_setting global low_power
            restore_setting global low_power_sticky
        fi
    fi
}

# Chỉ hạn chế các app mạng xã hội / video / TMĐT hao pin nền — KHÔNG đụng Zalo/Messenger/WhatsApp để giữ thông báo
HEAVY_BG_PKGS="com.ss.android.ugc.trill com.zhiliaoapp.musically com.ss.android.ugc.aweme com.facebook.katana com.instagram.android com.instagram.barcelona com.shopee.vn com.lazada.android com.bstar.intl com.google.android.youtube com.netflix.mediaclient tv.twitch.android.app com.lemon.lvoverseas"

apply_heavy_standby_buckets() {
    if [ "$DRY_RUN" = "1" ] || command -v am >/dev/null 2>&1; then
        pkg_list=""
        [ "$DRY_RUN" != "1" ] && command -v pm >/dev/null 2>&1 && pkg_list="$(pm list packages 2>/dev/null)"
        for pkg in $HEAVY_BG_PKGS; do
            if [ "$DRY_RUN" = "1" ] || printf '%s\n' "$pkg_list" | grep -qx "package:$pkg"; then
                run_cmd am set-standby-bucket "$pkg" restricted || true
                if [ "$DRY_RUN" = "1" ] || command -v cmd >/dev/null 2>&1; then
                    run_cmd cmd appops set "$pkg" RUN_ANY_IN_BACKGROUND ignore || true
                fi
            fi
        done
    fi
}

apply_app_standby_and_gms() {
    if [ "$BAT_APP_STANDBY_RESTRICT" = "1" ]; then
        apply_heavy_standby_buckets
    else
        if [ ! -f "$BAT_HS_COOL_STANDBY_FLAG" ]; then
            restore_app_standby
        fi
    fi

    if [ "$BAT_GMS_DOZE" = "1" ]; then
        if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
            run_cmd dumpsys deviceidle whitelist -com.google.android.gms || true
        fi
    else
        if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
            run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
        fi
    fi
}

restore_app_standby() {
    if [ "$DRY_RUN" = "1" ] || command -v am >/dev/null 2>&1; then
        pkg_list=""
        [ "$DRY_RUN" != "1" ] && command -v pm >/dev/null 2>&1 && pkg_list="$(pm list packages 2>/dev/null)"
        for pkg in $HEAVY_BG_PKGS; do
            if [ "$DRY_RUN" = "1" ] || printf '%s\n' "$pkg_list" | grep -qx "package:$pkg"; then
                run_cmd am set-standby-bucket "$pkg" active || true
                if [ "$DRY_RUN" = "1" ] || command -v cmd >/dev/null 2>&1; then
                    run_cmd cmd appops set "$pkg" RUN_ANY_IN_BACKGROUND allow || true
                fi
            fi
        done
    fi
}

# Ngủ siêu sâu khi tắt màn hình (ColorOS 15 safe: chỉ nén uclamp CPU, KHÔNG force-idle để giữ thông báo tức thì!)
apply_screen_off_sleep() {
    load_config
    [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_SCREEN_OFF_SLEEP" = "1" ] || return 0
    [ -f "$BAT_SCREEN_SLEEP_FLAG" ] && [ "$DRY_RUN" != "1" ] && return 0

    write_sysfs "/dev/cpuctl/top-app/cpu.uclamp.max" "25"
    write_sysfs "/dev/cpuctl/foreground/cpu.uclamp.max" "20"
    write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "5"
    write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "5"
    : > "$BAT_SCREEN_SLEEP_FLAG" 2>/dev/null
}

clear_screen_off_sleep() {
    [ -f "$BAT_SCREEN_SLEEP_FLAG" ] || [ "$DRY_RUN" = "1" ] || return 0
    rm -f "$BAT_SCREEN_SLEEP_FLAG" 2>/dev/null
    load_config
    if [ "$BAT_OPT_ENABLED" != "1" ]; then
        restore_cpu_cap
        return 0
    fi
    cur_lvl=0
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
    case "$cur_lvl" in
        4) apply_cpu_limits_custom 28 20 5 42 ;;
        3) apply_cpu_limits_custom 34 24 5 48 ;;
        2) apply_cpu_limits_custom 44 34 8 58 ;;
        1) apply_cpu_limits_custom 52 42 12 68 ;;
        *) apply_baseline_cpu_gpu ;;
    esac
}

# Hồ sơ tản nhiệt chủ động khi phát Wi-Fi Hotspot (Hotspot Cool Mode)
apply_hotspot_saver() {
    load_config
    ensure_data_dir
    : > "$HOTSPOT_ACTIVE_FLAG" 2>/dev/null

    if [ "$HOTSPOT_COOL_MODE" = "1" ]; then
        if [ ! -f "$BAT_HS_COOL_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
            : > "$BAT_HS_COOL_FLAG" 2>/dev/null
            cur_lvl=0
            [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
            if [ "$cur_lvl" -eq 0 ] 2>/dev/null; then
                apply_baseline_cpu_gpu
            fi
            if [ "$BAT_APP_STANDBY_RESTRICT" != "1" ]; then
                apply_heavy_standby_buckets
                : > "$BAT_HS_COOL_STANDBY_FLAG" 2>/dev/null
            fi
            log_msg "Hotspot Cool Mode BẬT: hạ nhẹ trần Big/Prime, hạn chế đồng bộ nền (giữ 120Hz) & giảm ngưỡng nhiệt -1.0°C khi sạc."
        fi
    fi

    if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_HOTSPOT_SAVER" = "1" ]; then
        if [ ! -f "$BAT_HOTSPOT_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
            backup_setting global low_power
            set_android_power_saver 1
            : > "$BAT_HOTSPOT_FLAG" 2>/dev/null
            log_msg "Hotspot Battery Saver: đã bật Android Battery Saver trong lúc phát Wi-Fi."
        fi
    fi

    thermal_step
}

clear_hotspot_saver() {
    rm -f "$HOTSPOT_ACTIVE_FLAG" 2>/dev/null
    changed=0

    if [ -f "$BAT_HS_COOL_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
        rm -f "$BAT_HS_COOL_FLAG" 2>/dev/null
        if [ -f "$BAT_HS_COOL_STANDBY_FLAG" ]; then
            rm -f "$BAT_HS_COOL_STANDBY_FLAG" 2>/dev/null
            load_config
            [ "$BAT_APP_STANDBY_RESTRICT" != "1" ] && restore_app_standby
        fi
        changed=1
    fi

    if [ -f "$BAT_HOTSPOT_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
        rm -f "$BAT_HOTSPOT_FLAG" 2>/dev/null
        load_config
        if [ "$BAT_ALWAYS_BATTERY_SAVER" != "1" ]; then
            set_android_power_saver 0
            restore_setting global low_power
        fi
        changed=1
    fi

    if [ "$changed" = "1" ]; then
        load_config
        cur_lvl=0
        [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
        if [ "$cur_lvl" -eq 0 ] 2>/dev/null; then
            apply_baseline_cpu_gpu
        fi
        thermal_step
        log_msg "Hotspot Cool Mode TẮT: đã khôi phục trạng thái nền sau khi tắt phát Wi-Fi."
    fi
}

emit_battery_json() {
    load_config
    bdir="${HSG_BAT_DIR:-/sys/class/power_supply/battery}"
    cap=0
    temp_tenths=0
    curr_ua=0
    volt_uv=0
    status="Unknown"
    charge_ctrl="false"
    charge_throttle="false"
    charge_paused="false"
    screen_sleep="false"
    hs_cool="false"
    thermal_lvl=0

    [ -r "$bdir/capacity" ] && read -r cap < "$bdir/capacity" 2>/dev/null || cap=0
    [ -r "$bdir/temp" ] && read -r temp_tenths < "$bdir/temp" 2>/dev/null || temp_tenths=0
    [ -r "$bdir/current_now" ] && read -r curr_ua < "$bdir/current_now" 2>/dev/null || curr_ua=0
    [ -r "$bdir/voltage_now" ] && read -r volt_uv < "$bdir/voltage_now" 2>/dev/null || volt_uv=0
    [ -r "$bdir/status" ] && read -r status < "$bdir/status" 2>/dev/null || status="Unknown"

    find_charge_ctrl_node >/dev/null 2>&1 && charge_ctrl="true"
    find_charge_throttle_node >/dev/null 2>&1 && charge_throttle="true"
    if [ -f "$BAT_CHARGE_PAUSED_FLAG" ] || [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
        charge_paused="true"
    fi
    [ -f "$BAT_SCREEN_SLEEP_FLAG" ] && screen_sleep="true"
    [ -f "$BAT_HS_COOL_FLAG" ] && hs_cool="true"
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r thermal_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || thermal_lvl=0

    hs_chg=0
    is_hotspot_and_charging && hs_chg=1
    compute_thermal_thresholds "$BAT_MAX_TEMP_T" "$hs_chg"
    eff_c="$((TH_EFF_T / 10)).$((TH_EFF_T % 10))"

    # Pure POSIX shell arithmetic (0 forks thay vì 3 awk)
    case "$curr_ua" in ''|*[!0-9-]*) curr_ua=0 ;; esac
    if [ "$curr_ua" -gt 20000 ] || [ "$curr_ua" -lt -20000 ]; then
        curr_ma=$((curr_ua / 1000))
    else
        curr_ma="$curr_ua"
    fi
    case "$temp_tenths" in ''|*[!0-9-]*) temp_tenths=0 ;; esac
    _tabs="$temp_tenths"
    _tsign=""
    if [ "$_tabs" -lt 0 ]; then
        _tsign="-"
        _tabs=$(( -_tabs ))
    fi
    temp_c="${_tsign}$((_tabs / 10)).$((_tabs % 10))"
    case "$volt_uv" in ''|*[!0-9-]*) volt_uv=0 ;; esac
    if [ "$volt_uv" -gt 100000 ]; then
        volt_mv=$((volt_uv / 1000))
    else
        volt_mv="$volt_uv"
    fi

    printf '{"capacity":%s,"temp_c":%s,"current_ma":%s,"voltage_mv":%s,"status":"%s","charge_ctrl_supported":%s,"charge_throttle_supported":%s,"charge_paused":%s,"screen_sleep_active":%s,"hotspot_cool_active":%s,"hotspot_charging_shift":%s,"effective_max_temp_c":%s,"thermal_level":%s}' \
        "${cap:-0}" "${temp_c:-0.0}" "${curr_ma:-0}" "${volt_mv:-0}" "$(json_escape "$status")" \
        "$charge_ctrl" "$charge_throttle" "$charge_paused" "$screen_sleep" "$hs_cool" \
        "$([ "$hs_chg" = "1" ] && printf 'true' || printf 'false')" "$eff_c" "${thermal_lvl:-0}"
}

BAT_STATE_CACHE="$DATA_DIR/.bat_applied_state"

apply_battery_all() {
    force_all="${1:-0}"
    load_config
    migrate_legacy_once
    if [ "$BAT_OPT_ENABLED" != "1" ]; then
        restore_battery_all
        return 0
    fi

    PREV_DOZE=""
    PREV_CPU=""
    PREV_BG=""
    PREV_SAVER=""
    PREV_STANDBY=""
    PREV_GMS=""
    if [ "$DRY_RUN" != "1" ] && [ "$force_all" != "1" ] && [ -r "$BAT_STATE_CACHE" ]; then
        # shellcheck disable=SC1090
        . "$BAT_STATE_CACHE" 2>/dev/null || true
    fi

    cur_cpu_sig="${BAT_CPU_POWER_CAP}:${BAT_PROFILE}"

    # Chỉ gọi các nhánh Android IPC (settings/device_config/pm/am/appops) khi tùy chọn thực sự đổi!
    if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_AGGRESSIVE_DOZE" != "$PREV_DOZE" ]; then
        apply_doze
    fi
    if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$cur_cpu_sig" != "$PREV_CPU" ]; then
        apply_cpu_cap
    fi
    if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_DISABLE_BG_SCAN" != "$PREV_BG" ]; then
        apply_bg_scan_tweaks
    fi
    if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_ALWAYS_BATTERY_SAVER" != "$PREV_SAVER" ]; then
        apply_always_battery_saver
    fi
    if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_APP_STANDBY_RESTRICT" != "$PREV_STANDBY" ] || [ "$BAT_GMS_DOZE" != "$PREV_GMS" ]; then
        if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_APP_STANDBY_RESTRICT" != "$PREV_STANDBY" ]; then
            if [ "$BAT_APP_STANDBY_RESTRICT" = "1" ]; then
                apply_heavy_standby_buckets
            elif [ ! -f "$BAT_HS_COOL_STANDBY_FLAG" ]; then
                restore_app_standby
            fi
        fi
        if [ "$DRY_RUN" = "1" ] || [ "$force_all" = "1" ] || [ "$BAT_GMS_DOZE" != "$PREV_GMS" ]; then
            if [ "$BAT_GMS_DOZE" = "1" ]; then
                if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
                    run_cmd dumpsys deviceidle whitelist -com.google.android.gms || true
                fi
            else
                if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
                    run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
                fi
            fi
        fi
    fi

    check_charge_limit
    thermal_step

    if [ "$DRY_RUN" != "1" ]; then
        cat > "$BAT_STATE_CACHE" <<EOF
PREV_DOZE="$BAT_AGGRESSIVE_DOZE"
PREV_CPU="$cur_cpu_sig"
PREV_BG="$BAT_DISABLE_BG_SCAN"
PREV_SAVER="$BAT_ALWAYS_BATTERY_SAVER"
PREV_STANDBY="$BAT_APP_STANDBY_RESTRICT"
PREV_GMS="$BAT_GMS_DOZE"
EOF
    fi

    : > "$BAT_APPLIED_FLAG" 2>/dev/null
    log_msg "H&B Pin Cực Hạn 24/7 & Thermal Guard 4 cấp [max=${BAT_MAX_TEMP_C}°C, keep_chg=${BAT_THERMAL_KEEP_CHARGING}, cool_hs=${HOTSPOT_COOL_MODE}, profile=${BAT_PROFILE}, 120Hz=preserved]"
}

restore_battery_all() {
    clear_thermal_guard
    rm -f "$BAT_SCREEN_SLEEP_FLAG" 2>/dev/null
    clear_hotspot_saver
    set_android_power_saver 0
    restore_setting global low_power
    restore_setting global low_power_sticky
    restore_doze
    restore_cpu_cap
    restore_setting global wifi_scan_always_enabled
    restore_setting global ble_scan_always_enabled
    restore_setting global mobile_data_always_on
    restore_setting global cached_apps_freezer
    restore_setting global app_standby_enabled
    restore_setting global adaptive_battery_management_enabled
    restore_setting global activity_starts_logging_enabled
    restore_setting secure send_action_app_error
    cleanup_legacy_refresh_and_doze
    restore_app_standby
    if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
        run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
    fi
    if [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
        set_charging_state enable || true
        rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
    fi
    rm -f "$BAT_APPLIED_FLAG" "$BAT_STATE_CACHE" "$BAT_THERMAL_STATE_FILE" "$GPU_MAX_BACKUP_FILE" "$CHG_CURR_BACKUP_FILE" "$USB_CURR_BACKUP_FILE" "$HOTSPOT_ACTIVE_FLAG" "$BAT_HS_COOL_FLAG" "$BAT_HS_COOL_STANDBY_FLAG" 2>/dev/null
    log_msg "Đã khôi phục toàn bộ thiết lập pin & nhiệt độ về mặc định hệ thống (bao gồm tần số quét gốc)."
}

case "$1" in
    apply) apply_battery_all 0 ;;
    force-apply) apply_battery_all 1 ;;
    restore) restore_battery_all ;;
    migrate) migrate_legacy_once ;;
    hotspot-on) apply_hotspot_saver ;;
    hotspot-off) clear_hotspot_saver ;;
    screen-off) apply_screen_off_sleep ;;
    screen-on) clear_screen_off_sleep ;;
    thermal-step) thermal_step ;;
    check-charge) check_charge_limit ;;
    stats) emit_battery_json; printf '\n' ;;
    *)
        echo "Usage: $0 {apply|force-apply|restore|migrate|hotspot-on|hotspot-off|screen-off|screen-on|thermal-step|check-charge|stats}" >&2
        exit 1
        ;;
esac
