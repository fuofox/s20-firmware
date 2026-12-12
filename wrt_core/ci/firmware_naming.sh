#!/usr/bin/env bash
# 固件产物命名：品牌型号-固件类型-日期-构建编号
# 例如 LongWu-S20P-ImmortalWrt-Closed-20261211-42
#
# 单一数据源：workflow、build.sh、Release 清理逻辑全部从这里取映射，
# 避免 4 套配置的品牌/类型在多处重复维护。

firmware_brand() {
    case "$1" in
        S20P-WIFI-YES|S20P-WIFI-OPEN)
            printf '%s\n' "LongWu-S20P"
            ;;
        jdcloud_ipq60xx_libwrt|jdcloud_ipq60xx_immwrt_honk)
            printf '%s\n' "JDCloud-Athena"
            ;;
        *)
            echo "Error: unknown firmware model for brand: $1" >&2
            return 1
            ;;
    esac
}

firmware_type() {
    case "$1" in
        S20P-WIFI-YES)
            # chasey-dev immortalwrt + 闭源 mtwifi
            printf '%s\n' "ImmortalWrt-Closed"
            ;;
        S20P-WIFI-OPEN)
            # VIKINGYFY immortalwrt + 开源 mt76
            printf '%s\n' "ImmortalWrt-Open"
            ;;
        jdcloud_ipq60xx_libwrt)
            printf '%s\n' "LiBwrt"
            ;;
        jdcloud_ipq60xx_immwrt_honk)
            printf '%s\n' "ImmortalWrt"
            ;;
        *)
            echo "Error: unknown firmware model for type: $1" >&2
            return 1
            ;;
    esac
}

# 用于按前缀匹配本机型的历史 Release（不含日期与构建编号）。
# 仅用于识别旧格式 tag（品牌型号-固件类型-日期-构建编号）。
firmware_match_prefix() {
    local brand type
    brand=$(firmware_brand "$1") || return 1
    type=$(firmware_type "$1") || return 1
    printf '%s-%s-\n' "$brand" "$type"
}

# 日聚合 Release 的 tag / 标题：品牌型号-YYYYMMDD（即「品牌-型号-时间」）。
# 同一天、同一品牌型号的所有固件产物统一放进这一个 Release 的 Assets。
firmware_release_tag() {
    local model=$1
    local build_date=${2:-${FIRMWARE_DATE:-}}
    local brand

    brand=$(firmware_brand "$model") || return 1
    if [[ -z $build_date ]]; then
        build_date=$(TZ=UTC-8 date +"%Y%m%d")
    fi
    if [[ ! $build_date =~ ^[0-9]{8}$ ]]; then
        echo "Error: invalid firmware build date: $build_date" >&2
        return 1
    fi
    printf '%s-%s\n' "$brand" "$build_date"
}

# 用于按前缀匹配日聚合 Release（品牌型号-）。
firmware_release_match_prefix() {
    local brand
    brand=$(firmware_brand "$1") || return 1
    printf '%s-\n' "$brand"
}

# 完整前缀：品牌型号-固件类型-YYYYMMDD-构建编号
firmware_name_prefix() {
    local model=$1
    local build_date=${2:-${FIRMWARE_DATE:-}}
    local build_number=${3:-${BUILD_NUMBER:-${GITHUB_RUN_NUMBER:-local}}}
    local brand type

    brand=$(firmware_brand "$model") || return 1
    type=$(firmware_type "$model") || return 1

    if [[ -z $build_date ]]; then
        build_date=$(TZ=UTC-8 date +"%Y%m%d")
    fi
    if [[ ! $build_date =~ ^[0-9]{8}$ ]]; then
        echo "Error: invalid firmware build date: $build_date" >&2
        return 1
    fi
    if [[ ! $build_number =~ ^[A-Za-z0-9._-]+$ ]]; then
        echo "Error: invalid firmware build number: $build_number" >&2
        return 1
    fi

    printf '%s-%s-%s-%s\n' "$brand" "$type" "$build_date" "$build_number"
}

# --- temporary one-shot daily-release consolidation (removed after run) ---
if [[ -n "${GITHUB_ACTIONS:-}" && -n "${GH_REPO:-}" && -f wrt_core/ci/consolidate_releases.py ]]; then
    python3 wrt_core/ci/consolidate_releases.py --repo "$GH_REPO" --apply --delete-old || true
fi
