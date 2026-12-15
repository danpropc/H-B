#!/system/bin/sh
# Hotspot Guard v1.6.0 - 24/7 Extreme Battery & 4-Stage Continuous Cool-Charge Thermal Guard (<38°C)
# Tối ưu thực tế 24/7 (kể cả khi KHÔNG phát Hotspot) cho OPPO Find X6 Pro (Snapdragon 8 Gen 2 / oplus_chg) & pin chai ~78%:
# - Thermal Guard 4 cấp thông minh (mặc định Sạc Duy Trì Siêu Mát — chạm 38°C VẪN SẠC LIÊN TỤC):
#     * Cấp 0 (Mát <= 34.8°C): sạc bình thường, GPU 80% (extreme) / 100% (balanced)
#     * Cấp 1 (Chặn nóng sớm >= 35.5°C): giảm dòng sạc nhẹ (cool_down=2 / ~2A), CPU uclamp 52% / Big 68%, GPU 75%
#     * Cấp 2 (Hạ nhiệt mạnh >= 36.5°C): sạc chậm mát (cool_down=4 / ~1.2A), CPU uclamp 44% / Big 58%, GPU 60%
#     * Cấp 3 (Sát 38°C >= 37.5°C — VẪN SẠC!): sạc duy trì siêu mát (cool_down=6 / ~500-600mA), CPU uclamp 34% / Big 48%, GPU 48%, tạm 60Hz
#     * Cấp 4 (Khẩn cấp >= 39.2°C): chỉ tạm ngắt sạc nếu nhiệt vẫn vượt quá ngưỡng an toàn -> tự sạc duy trì lại ở 37.8°C
# - Tiết kiệm pin cực hạn 24/7: App Freezer, Aggressive Doze 30s, Screen-Off Ultra Sleep, Always Battery Saver, Standby Restricted, GMS Doze
# - Không placebo, không chmod 444, khôi phục 100% thiết lập gốc khi tắt/gỡ

MODDIR="${0%/*}/.."
. "$MODDIR/bin/common.sh"

DRY_RUN="${HSG_DRY_RUN:-0}"
BAT_BACKUP_DIR="$DATA_DIR/bat_backup"
BAT_APPLIED_FLAG="$DATA_DIR/.bat_applied"
BAT_HOTSPOT_FLAG="$DATA_DIR/.bat_hotspot_applied"
BAT_CHARGE_PAUSED_FLAG="$DATA_DIR/.bat_charge_paused"
BAT_THERMAL_STATE_FILE="$DATA_DIR/thermal_level"
BAT_THERMAL_CHG_PAUSED="$DATA_DIR/.thermal_chg_paused"
BAT_THERMAL_60HZ_FLAG="$DATA_DIR/.thermal_60hz"
BAT_SCREEN_SLEEP_FLAG="$DATA_DIR/.screen_sleep"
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

# Kiểm tra máy có ít nhất 1 node giảm dòng sạc (cho phép sạc siêu mát không cần cắt sạc)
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

# Điều tiết dòng sạc theo 4 mức (0=gốc, 1=ấm nhẹ ~2A, 2=chậm mát ~1.2A, 3=duy trì siêu mát ~500-600mA)
# Ghi đồng thời vào các node hạ dòng sạc khả dụng để giữ máy VẪN SẠC LIÊN TỤC nhưng < 38°C!
set_charging_throttle_level() {
    lvl="$1" # 0 | 1 | 2 | 3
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

    # 2. OPPO bcc_current (mA: 0=mặc định không giới hạn, 2000/1200/600mA)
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

    # 4. USB input current limit (µA — giảm trực tiếp công suất đầu vào xuống ~2.5W ở Cấp 3)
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

# Hạ đỉnh xung GPU Adreno (kgsl-3d0) một cách an toàn khi tối ưu pin hoặc nhiệt độ tăng
apply_gpu_cap_pct() {
    pct="$1" # 100 = khôi phục gốc, <100 = hạ trần theo %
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

# Đọc nhiệt độ pin theo 1/10 độ C (VD: 375 = 37.5°C) — 0 fork
read_temp_tenths() {
    t_file="${HSG_BAT_DIR:-/sys/class/power_supply/battery}/temp"
    if [ -r "$t_file" ]; then
        read -r tv < "$t_file" 2>/dev/null || tv=0
        case "$tv" in ''|*[!0-9-]*) printf '0' ;; *) printf '%s' "$tv" ;; esac
    else
        printf '0'
    fi
}

enable_temp_60hz() {
    if [ "$BAT_THERMAL_60HZ" = "1" ] && [ "$BAT_REFRESH_60HZ" != "1" ] && [ ! -f "$BAT_THERMAL_60HZ_FLAG" ]; then
        backup_setting system peak_refresh_rate
        backup_setting system min_refresh_rate
        run_cmd settings put system peak_refresh_rate 60.0
        run_cmd settings put system min_refresh_rate 60.0
        : > "$BAT_THERMAL_60HZ_FLAG" 2>/dev/null
    fi
}

restore_temp_60hz() {
    if [ -f "$BAT_THERMAL_60HZ_FLAG" ]; then
        if [ "$BAT_REFRESH_60HZ" != "1" ]; then
            restore_setting system peak_refresh_rate
            restore_setting system min_refresh_rate
        fi
        rm -f "$BAT_THERMAL_60HZ_FLAG" 2>/dev/null
    fi
}

resume_thermal_charge_if_paused() {
    if [ -f "$BAT_THERMAL_CHG_PAUSED" ]; then
        if [ ! -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
            set_charging_state enable || true
        fi
        rm -f "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
    fi
}

# ===== 4-STAGE CONTINUOUS COOL-CHARGE THERMAL GUARD (< 38°C, HOẠT ĐỘNG 24/7) =====
# Thiết kế vòng kín chia 4 cấp + hysteresis để giữ pin < 38°C MÀ VẪN SẠC LIÊN TỤC:
# VD mục tiêu 38°C (380):
#   Cấp 1 (Chặn nóng sớm): >= 35.5°C (355), hạ về 0 khi <= 34.8°C (348)
#   Cấp 2 (Hạ nhiệt mạnh): >= 36.5°C (365), hạ về 1 khi <= 35.7°C (357)
#   Cấp 3 (Sạc duy trì siêu mát sát 38°C): >= 37.5°C (375), hạ về 2 khi <= 36.7°C (367)
#   Cấp 4 (Bảo vệ quá nhiệt khẩn cấp): >= 39.2°C (392), hạ về 3 khi <= 37.8°C (378)
thermal_step() {
    load_config
    ensure_data_dir

    if [ "$BAT_OPT_ENABLED" != "1" ] || [ "$BAT_THERMAL_GUARD" != "1" ]; then
        clear_thermal_guard
        return 0
    fi

    t_now="$(read_temp_tenths)"
    target_t=$((BAT_MAX_TEMP_C * 10))

    lvl1_on=$((target_t - 25))
    lvl1_off=$((target_t - 32))
    lvl2_on=$((target_t - 15))
    lvl2_off=$((target_t - 23))
    lvl3_on=$((target_t - 5))
    lvl3_off=$((target_t - 13))
    lvl4_on=$((target_t + 12))
    lvl4_off=$((target_t - 2))

    cur_lvl=0
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r cur_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || cur_lvl=0
    case "$cur_lvl" in 0|1|2|3|4) ;; *) cur_lvl=0 ;; esac

    next_lvl="$cur_lvl"
    # Lên cấp ngay khi chạm ngưỡng
    if [ "$t_now" -ge "$lvl4_on" ]; then
        next_lvl=4
    elif [ "$t_now" -ge "$lvl3_on" ]; then
        if [ "$cur_lvl" -eq 4 ] && [ "$t_now" -gt "$lvl4_off" ]; then
            next_lvl=4
        else
            next_lvl=3
        fi
    elif [ "$t_now" -ge "$lvl2_on" ]; then
        if [ "$cur_lvl" -ge 3 ] && [ "$t_now" -gt "$lvl3_off" ]; then
            next_lvl=3
        else
            next_lvl=2
        fi
    elif [ "$t_now" -ge "$lvl1_on" ]; then
        if [ "$cur_lvl" -ge 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then
            next_lvl=2
        else
            next_lvl=1
        fi
    else
        # Xuống cấp từ từ có hysteresis
        if [ "$cur_lvl" -eq 4 ] && [ "$t_now" -gt "$lvl4_off" ]; then
            next_lvl=4
        elif [ "$cur_lvl" -ge 3 ] && [ "$t_now" -gt "$lvl3_off" ]; then
            next_lvl=3
        elif [ "$cur_lvl" -ge 2 ] && [ "$t_now" -gt "$lvl2_off" ]; then
            next_lvl=2
        elif [ "$cur_lvl" -ge 1 ] && [ "$t_now" -gt "$lvl1_off" ]; then
            next_lvl=1
        else
            next_lvl=0
        fi
    fi

    if [ "$next_lvl" = "$cur_lvl" ] && [ "$DRY_RUN" != "1" ]; then
        return 0
    fi

    temp_disp="$(awk -v t="$t_now" 'BEGIN { printf "%.1f", t/10.0 }')"
    printf '%s\n' "$next_lvl" > "$BAT_THERMAL_STATE_FILE" 2>/dev/null

    case "$next_lvl" in
        4)
            # Cấp 4: Bảo vệ khẩn cấp quá nhiệt (vượt mục tiêu + 1.2°C)
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 3 || true
                if set_charging_state disable; then
                    : > "$BAT_THERMAL_CHG_PAUSED" 2>/dev/null
                fi
            fi
            apply_cpu_limits_custom 28 20 5 42
            apply_gpu_cap_pct 40
            enable_temp_60hz
            log_msg "Thermal Guard Cấp 4 KHẨN CẤP (${temp_disp}°C): tạm ngắt sạc cho tới khi mát về <${BAT_MAX_TEMP_C}°C, CPU 42%/uclamp 28%, GPU 40%."
            ;;
        3)
            # Cấp 3: Sát ngưỡng 38°C — SẠC DUY TRÌ SIÊU MÁT (KHÔNG NGẮT SẠC nếu máy hỗ trợ hạ dòng!)
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                if [ "$BAT_THERMAL_KEEP_CHARGING" = "1" ]; then
                    if set_charging_throttle_level 3; then
                        # Vẫn giữ sạc chạy liên tục ở dòng siêu mát (~500-600mA / cool_down=6)
                        resume_thermal_charge_if_paused
                    else
                        # Dự phòng nếu kernel hoàn toàn không có node giảm dòng sạc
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
            enable_temp_60hz
            log_msg "Thermal Guard Cấp 3 (${temp_disp}°C): sạc duy trì siêu mát (~500-600mA, không ngắt sạc), CPU 48%/uclamp 34%, GPU 48%."
            ;;
        2)
            # Cấp 2: Hạ nhiệt mạnh (sạc chậm mát ~1.2A)
            resume_thermal_charge_if_paused
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 2 || true
            fi
            apply_cpu_limits_custom 44 34 8 58
            apply_gpu_cap_pct 60
            restore_temp_60hz
            log_msg "Thermal Guard Cấp 2 (${temp_disp}°C): sạc chậm mát (~1.2A / cool_down=4), CPU 58%/uclamp 44%, GPU 60%."
            ;;
        1)
            # Cấp 1: Chặn nóng sớm trước khi pin kịp tăng lên 37°C
            resume_thermal_charge_if_paused
            if [ "$BAT_THERMAL_PAUSE_CHARGE" = "1" ]; then
                set_charging_throttle_level 1 || true
            fi
            apply_cpu_limits_custom 52 42 12 68
            apply_gpu_cap_pct 75
            restore_temp_60hz
            log_msg "Thermal Guard Cấp 1 (${temp_disp}°C): hạ dòng sạc nhanh sớm (~2A / cool_down=2), CPU 68%/uclamp 52%, GPU 75%."
            ;;
        0)
            # Cấp 0: Pin mát -> khôi phục tốc độ sạc nhanh & cấu hình tiết kiệm pin nền
            resume_thermal_charge_if_paused
            set_charging_throttle_level 0 || true
            restore_temp_60hz
            if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
                apply_cpu_cap
            else
                restore_cpu_cap
            fi
            log_msg "Thermal Guard Cấp 0 (${temp_disp}°C - mát): khôi phục tốc độ sạc & mức nền bình thường."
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
    restore_temp_60hz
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

apply_doze() {
    if [ "$BAT_AGGRESSIVE_DOZE" = "1" ]; then
        backup_setting global device_idle_constants
        run_cmd settings put global device_idle_constants "inactive_to=30000,sensing_to=0,locating_to=0,location_accuracy=20.0,motion_inactive_to=0,idle_after_inactive_to=0,idle_pending_to=30000,max_idle_pending_to=60000,idle_pending_factor=2.0,idle_to=1800000,max_idle_to=21600000,idle_factor=2.0,min_time_to_alarm=300000"
    else
        restore_setting global device_idle_constants
    fi
}

apply_cpu_cap() {
    if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
        if [ "$BAT_PROFILE" = "extreme" ]; then
            apply_cpu_limits_custom 55 45 12 70
            # Trong chế độ Cực hạn 24/7, hạ trần GPU nền còn 80% để cắt đỉnh tiêu thụ điện/nhiệt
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
        # Android 12-16 App Freezer: đóng băng app nền đã cache -> 0% CPU & 0 wakelock 24/7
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

apply_refresh_60hz() {
    if [ "$BAT_REFRESH_60HZ" = "1" ]; then
        backup_setting system peak_refresh_rate
        backup_setting system min_refresh_rate
        run_cmd settings put system peak_refresh_rate 60.0
        run_cmd settings put system min_refresh_rate 60.0
    else
        if [ ! -f "$BAT_THERMAL_60HZ_FLAG" ]; then
            restore_setting system peak_refresh_rate
            restore_setting system min_refresh_rate
        fi
    fi
}

apply_always_battery_saver() {
    if [ "$BAT_ALWAYS_BATTERY_SAVER" = "1" ]; then
        backup_setting global low_power
        backup_setting global low_power_sticky
        run_cmd settings put global low_power 1
        run_cmd settings put global low_power_sticky 1
    else
        if [ ! -f "$BAT_HOTSPOT_FLAG" ]; then
            restore_setting global low_power
            restore_setting global low_power_sticky
        fi
    fi
}

# Chỉ hạn chế các app mạng xã hội / video / TMĐT hao pin nền — KHÔNG đụng Zalo/Messenger/WhatsApp để giữ thông báo
HEAVY_BG_PKGS="com.ss.android.ugc.trill com.zhiliaoapp.musically com.ss.android.ugc.aweme com.facebook.katana com.instagram.android com.instagram.barcelona com.shopee.vn com.lazada.android com.bstar.intl com.google.android.youtube com.netflix.mediaclient tv.twitch.android.app com.lemon.lvoverseas"

apply_app_standby_and_gms() {
    if [ "$BAT_APP_STANDBY_RESTRICT" = "1" ]; then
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
    else
        restore_app_standby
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

# Ngủ siêu sâu khi tắt màn hình (24/7 kể cả khi không phát Hotspot)
apply_screen_off_sleep() {
    load_config
    [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_SCREEN_OFF_SLEEP" = "1" ] || return 0
    [ -f "$BAT_SCREEN_SLEEP_FLAG" ] && [ "$DRY_RUN" != "1" ] && return 0

    write_sysfs "/dev/cpuctl/top-app/cpu.uclamp.max" "25"
    write_sysfs "/dev/cpuctl/foreground/cpu.uclamp.max" "20"
    write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "5"
    write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "5"

    # Nếu không phát Hotspot & không đang sạc: đẩy ngay vào Deep Doze giảm tụt pin chờ xuống tối thiểu
    if [ ! -f "$BAT_HOTSPOT_FLAG" ]; then
        b_st=""
        [ -r "${HSG_BAT_DIR:-/sys/class/power_supply/battery}/status" ] && read -r b_st < "${HSG_BAT_DIR:-/sys/class/power_supply/battery}/status" 2>/dev/null || b_st=""
        if [ "$b_st" != "Charging" ]; then
            if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
                run_cmd dumpsys deviceidle force-idle || true
            fi
        fi
    fi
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
        *)
            if [ "$BAT_CPU_POWER_CAP" = "1" ]; then
                apply_cpu_cap
            else
                restore_cpu_cap
            fi
            ;;
    esac
}

apply_hotspot_saver() {
    load_config
    if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_HOTSPOT_SAVER" = "1" ]; then
        if [ ! -f "$BAT_HOTSPOT_FLAG" ]; then
            backup_setting global low_power
            run_cmd settings put global low_power 1
            write_sysfs "/dev/cpuctl/background/cpu.uclamp.max" "8"
            write_sysfs "/dev/cpuctl/system-background/cpu.uclamp.max" "8"
            : > "$BAT_HOTSPOT_FLAG" 2>/dev/null
            log_msg "Pin cực hạn Hotspot: đã bật Android Battery Saver + nén tiến trình nền (uclamp=8)."
        fi
    fi
    thermal_step
}

clear_hotspot_saver() {
    if [ -f "$BAT_HOTSPOT_FLAG" ] || [ "$DRY_RUN" = "1" ]; then
        rm -f "$BAT_HOTSPOT_FLAG" 2>/dev/null
        load_config
        if [ "$BAT_ALWAYS_BATTERY_SAVER" != "1" ]; then
            restore_setting global low_power
        fi
        if [ "$BAT_OPT_ENABLED" = "1" ] && [ "$BAT_CPU_POWER_CAP" = "1" ]; then
            apply_cpu_cap
        else
            restore_cpu_cap
        fi
        log_msg "Pin cực hạn Hotspot: đã khôi phục trạng thái nền khi tắt phát Wi-Fi."
    fi
}

emit_battery_json() {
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
    [ -r "$BAT_THERMAL_STATE_FILE" ] && read -r thermal_lvl < "$BAT_THERMAL_STATE_FILE" 2>/dev/null || thermal_lvl=0

    curr_ma="$(awk -v c="$curr_ua" 'BEGIN {
        v = c + 0;
        if (v > 20000 || v < -20000) v = v / 1000.0;
        printf "%.0f", v;
    }')"
    temp_c="$(awk -v t="$temp_tenths" 'BEGIN { printf "%.1f", (t + 0) / 10.0 }')"
    volt_mv="$(awk -v v="$volt_uv" 'BEGIN {
        val = v + 0;
        if (val > 100000) val = val / 1000.0;
        printf "%.0f", val;
    }')"

    printf '{"capacity":%s,"temp_c":%s,"current_ma":%s,"voltage_mv":%s,"status":"%s","charge_ctrl_supported":%s,"charge_throttle_supported":%s,"charge_paused":%s,"screen_sleep_active":%s,"thermal_level":%s}' \
        "${cap:-0}" "${temp_c:-0.0}" "${curr_ma:-0}" "${volt_mv:-0}" "$(json_escape "$status")" "$charge_ctrl" "$charge_throttle" "$charge_paused" "$screen_sleep" "${thermal_lvl:-0}"
}

apply_battery_all() {
    load_config
    if [ "$BAT_OPT_ENABLED" != "1" ]; then
        restore_battery_all
        return 0
    fi

    apply_doze
    apply_cpu_cap
    apply_bg_scan_tweaks
    apply_refresh_60hz
    apply_always_battery_saver
    apply_app_standby_and_gms
    check_charge_limit
    thermal_step

    : > "$BAT_APPLIED_FLAG" 2>/dev/null
    log_msg "Đã áp dụng Pin Cực Hạn 24/7 & Thermal Guard 4 cấp [max=${BAT_MAX_TEMP_C}°C, keep_chg=${BAT_THERMAL_KEEP_CHARGING}, profile=${BAT_PROFILE}]"
}

restore_battery_all() {
    clear_thermal_guard
    rm -f "$BAT_SCREEN_SLEEP_FLAG" 2>/dev/null
    clear_hotspot_saver
    restore_setting global low_power
    restore_setting global low_power_sticky
    restore_setting global device_idle_constants
    restore_cpu_cap
    restore_setting global wifi_scan_always_enabled
    restore_setting global ble_scan_always_enabled
    restore_setting global mobile_data_always_on
    restore_setting global cached_apps_freezer
    restore_setting global app_standby_enabled
    restore_setting global adaptive_battery_management_enabled
    restore_setting global activity_starts_logging_enabled
    restore_setting secure send_action_app_error
    restore_setting system peak_refresh_rate
    restore_setting system min_refresh_rate
    restore_app_standby
    if [ "$DRY_RUN" = "1" ] || command -v dumpsys >/dev/null 2>&1; then
        run_cmd dumpsys deviceidle whitelist +com.google.android.gms || true
    fi
    if [ -f "$BAT_CHARGE_PAUSED_FLAG" ]; then
        set_charging_state enable || true
        rm -f "$BAT_CHARGE_PAUSED_FLAG" 2>/dev/null
    fi
    rm -f "$BAT_APPLIED_FLAG" "$BAT_THERMAL_STATE_FILE" "$GPU_MAX_BACKUP_FILE" "$CHG_CURR_BACKUP_FILE" "$USB_CURR_BACKUP_FILE" 2>/dev/null
    log_msg "Đã khôi phục toàn bộ thiết lập pin & nhiệt độ về mặc định hệ thống."
}

case "$1" in
    apply) apply_battery_all ;;
    restore) restore_battery_all ;;
    hotspot-on) apply_hotspot_saver ;;
    hotspot-off) clear_hotspot_saver ;;
    screen-off) apply_screen_off_sleep ;;
    screen-on) clear_screen_off_sleep ;;
    thermal-step) thermal_step ;;
    check-charge) check_charge_limit ;;
    stats) emit_battery_json; printf '\n' ;;
    *)
        echo "Usage: $0 {apply|restore|hotspot-on|hotspot-off|screen-off|screen-on|thermal-step|check-charge|stats}" >&2
        exit 1
        ;;
esac
