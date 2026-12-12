#!/bin/sh

board_name=$(cat /tmp/sysinfo/board_name)

# 默认 SSID 命名，与 wrt_core/modules/target_fixes.sh 的
# update_default_wifi_ssid()（闭源 mtwifi 构建期补丁）保持一致。
XWALL_SSID_2G='XWall'
XWALL_SSID_5G='XWall-5G'
XWALL_SSID_6G='XWall-6E'

# 按频段返回 SSID。
xwall_ssid() {
	local band=$1
	case "$band" in
		2g) printf '%s' "$XWALL_SSID_2G" ;;
		6g) printf '%s' "$XWALL_SSID_6G" ;;
		*)  printf '%s' "$XWALL_SSID_5G" ;;
	esac
}

# 兜底：遍历所有 wifi-iface，按 device 的 band 统一刷新 SSID。
# uci-defaults 只在首次启动执行一次，不会覆盖用户后续修改。
apply_xwall_ssid() {
	local ifaces iface dev band ssid
	ifaces=$(uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.]*\)=wifi-iface$/\1/p')
	for iface in $ifaces; do
		dev=$(uci -q get wireless."$iface".device) || continue
		[ -n "$dev" ] || continue
		band=$(uci -q get wireless."$dev".band)
		ssid=$(xwall_ssid "$band")
		[ -n "$ssid" ] && uci -q set wireless."$iface".ssid="$ssid"
	done
}

case "${board_name}" in
clx,s20p | \
	supergateway,s20p)
	: # S20P 的 wireless 由 wifi config 生成，统一在下方 apply_xwall_ssid 处理
	;;
*)
	exit 0
	;;
esac

apply_xwall_ssid
uci commit wireless
/etc/init.d/network restart
