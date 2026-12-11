#!/bin/sh

board_name=$(cat /tmp/sysinfo/board_name)

# 默认 SSID 命名，与 wrt_core/modules/target_fixes.sh 的
# update_default_wifi_ssid()（闭源 mtwifi 构建期补丁）保持一致。
XWALL_SSID_2G='XWall'
XWALL_SSID_5G='XWall-5G'
XWALL_SSID_5G8='XWall-6E'   # 雅典娜 5.8G (UNII-3, ch149+)
XWALL_SSID_6G='XWall-6E'

# 按频段/信道返回 SSID。雅典娜三频需把 5.2G 与 5.8G 分开命名。
xwall_ssid() {
	local band=$1 channel=$2
	case "$band" in
		2g) printf '%s' "$XWALL_SSID_2G" ;;
		6g) printf '%s' "$XWALL_SSID_6G" ;;
		5g)
			if [ "$board_name" = "jdcloud,re-cs-02" ]; then
				case "$channel" in
					149|153|157|161|165) printf '%s' "$XWALL_SSID_5G8" ;;
					*) printf '%s' "$XWALL_SSID_5G" ;;
				esac
			else
				printf '%s' "$XWALL_SSID_5G"
			fi
			;;
		*) printf '%s' "$XWALL_SSID_5G" ;;
	esac
}

# 兜底：遍历所有 wifi-iface，按 device 的 band/channel 统一刷新 SSID。
# uci-defaults 只在首次启动执行一次，不会覆盖用户后续修改。
apply_xwall_ssid() {
	local ifaces iface dev band channel ssid
	ifaces=$(uci show wireless 2>/dev/null | sed -n 's/^wireless\.\([^.]*\)=wifi-iface$/\1/p')
	for iface in $ifaces; do
		dev=$(uci -q get wireless."$iface".device) || continue
		[ -n "$dev" ] || continue
		band=$(uci -q get wireless."$dev".band)
		channel=$(uci -q get wireless."$dev".channel)
		ssid=$(xwall_ssid "$band" "$channel")
		[ -n "$ssid" ] && uci -q set wireless."$iface".ssid="$ssid"
	done
}

configure_wifi() {
	local radio=$1
	local channel=$2
	local htmode=$3
	local txpower=$4
	local ssid=$5
	local key=$6
	local encryption=${7:-"psk2+ccmp"} # 新增 encryption 参数，如果为空则默认为 psk2+ccmp
	local now_encryption=$(uci get wireless.default_radio${radio}.encryption)
	if [ -n "$now_encryption" ] && [ "$now_encryption" != "none" ]; then
		return 0
	fi
	uci -q batch <<EOF
set wireless.radio${radio}.channel="${channel}"
set wireless.radio${radio}.htmode="${htmode}"
set wireless.radio${radio}.mu_beamformer='1'
set wireless.radio${radio}.country='US'
set wireless.radio${radio}.txpower="${txpower}"
set wireless.radio${radio}.cell_density='0'
set wireless.radio${radio}.disabled='0'
set wireless.default_radio${radio}.ssid="${ssid}"
set wireless.default_radio${radio}.encryption="${encryption}"
set wireless.default_radio${radio}.key="${key}"
set wireless.default_radio${radio}.ieee80211k='1'
set wireless.default_radio${radio}.time_advertisement='2'
set wireless.default_radio${radio}.time_zone='CST-8'
set wireless.default_radio${radio}.bss_transition='1'
set wireless.default_radio${radio}.wnm_sleep_mode='1'
set wireless.default_radio${radio}.wnm_sleep_mode_no_keys='1'
EOF
}

configure_wifi7() {
	local radio=$1
	local channel=$2
	local htmode=$3
	local txpower=$4
	local ssid=$5
	local key=$6
	local encryption=${7:-"psk2"} # 新增 encryption 参数，如果为空则默认为 psk2
	local now_encryption=$(uci -q get wireless.default_radio${radio}.encryption)
	local bandmode=$(uci -q get wireless.radio${radio}.band)
	if [ "$bandmode" = "6g" ] && [ "$now_encryption" = "$encryption" ]; then
		return 0
	fi
	if [ "$bandmode" != "6g" ] && [ -n "$now_encryption" ] && [ "$now_encryption" != "none" ]; then
		return 0
	fi
	uci -q batch <<EOF
set wireless.radio${radio}.channel="${channel}"
set wireless.radio${radio}.htmode="${htmode}"
set wireless.radio${radio}.disabled='0'
set wireless.radio${radio}.country='US'
set wireless.radio${radio}.sku_idx='0'
set wireless.radio${radio}.he_twt_responder='1'
set wireless.radio${radio}.cell_density='0'
set wireless.radio${radio}.txpower="${txpower}"
set wireless.radio${radio}.noscan='0'
set wireless.default_radio${radio}.ssid="${ssid}"
set wireless.default_radio${radio}.encryption="${encryption}"
set wireless.default_radio${radio}.key="${key}"
set wireless.default_radio${radio}.vif_txpower="${txpower}"
set wireless.default_radio${radio}.ieee80211k='1'
set wireless.default_radio${radio}.time_zone='CST-8'
set wireless.default_radio${radio}.bss_transition='1'
set wireless.default_radio${radio}.wmm='1'
EOF
	if [ "$bandmode" = "2g" ]; then
		uci -q batch <<EOF
set wireless.radio${radio}.legacy_rates='1'
set wireless.radio${radio}.sr_enable='1'
set wireless.radio${radio}.etxbfen='1'
EOF
	elif [ "$bandmode" = "5g" ]; then
		uci -q batch <<EOF
set wireless.radio${radio}.background_radar='0'
EOF
	elif [ "$bandmode" = "6g" ]; then
		uci -q batch <<EOF
set wireless.radio${radio}.lpi_enable='0'
EOF
	fi
}

jdc_ax1800_pro_wifi_cfg() {
	configure_wifi 0 149 HE80 20 'JDC_AX1800PRO_5G' '12345678'
	configure_wifi 1 1 HE20 20 'JDC_AX1800PRO' '12345678'
}

jdc_ax6600_wifi_cfg() {
	# radio0: 5.8G (ch149) / radio1: 2.4G (ch1) / radio2: 5.2G (ch44)
	configure_wifi 0 149 HE80 22 "$XWALL_SSID_5G8" '12345678'
	configure_wifi 1 1 HE20 22 "$XWALL_SSID_2G" '12345678'
	configure_wifi 2 44 HE160 23 "$XWALL_SSID_5G" '12345678'
}

redmi_ax5_wifi_cfg() {
	configure_wifi 0 149 HE80 20 'Redmi_AX5_5G' '12345678'
	configure_wifi 1 1 HE20 20 'Redmi_AX5' '12345678'
}

aliyun_ap8220_wifi_cfg() {
	configure_wifi 0 149 HE80 26 'Aliyun_AP8220_5G' '12345678'
	configure_wifi 1 1 HE20 23 'Aliyun_AP8220' '12345678'
}

cmcc_rax3000m_wifi_cfg() {
	configure_wifi 0 1 HE20 23 'CMCC_RAX3000M' '12345678'
	configure_wifi 1 44 HE160 25 'CMCC_RAX3000M_5G' '12345678'
}

redmi_ax6_wifi_cfg() {
	configure_wifi 0 149 HE80 22 'Redmi_AX6_5G' '12345678'
	configure_wifi 1 1 HE20 21 'Redmi_AX6' '12345678'
}

qihoo_360v6_wifi_cfg() {
	configure_wifi 0 1 HE80 20 'Qihoo_360V6' '12345678'
	configure_wifi 1 149 HE20 20 'Qihoo_360V6_5G' '12345678'
}

linksys_mx4x00_wifi_cfg() {
	configure_wifi 0 1 HE20 22 'Linksys_MX4X00' '12345678'
	configure_wifi 1 149 HE80 21 'Linksys_MX4X00_5G1' '12345678'
	configure_wifi 2 44 HE80 21 'Linksys_MX4X00_5G2' '12345678'
}

gemtek_w1701k_wifi_cfg() {
	configure_wifi7 0 1 EHT20 23 'Gemtek_W1701K' '12345678'
	configure_wifi7 1 44 EHT160 23 'Gemtek_W1701K_5G' '12345678'
	configure_wifi7 2 1 EHT320 23 'Gemtek_W1701K_6G' '12345678' 'sae'
	uci set wireless.radio2.disabled='1'
}

link_nn6000_wifi_cfg() {
	configure_wifi 0 149 HE80 19 'Link_NN6000_5G' '12345678'
	configure_wifi 1 1 HT20 19 'Link_NN6000' '12345678'
}

case "${board_name}" in
jdcloud,ax1800-pro | \
	jdcloud,re-ss-01)
	jdc_ax1800_pro_wifi_cfg
	;;
jdcloud,ax6600 | \
	jdcloud,re-cs-02)
	jdc_ax6600_wifi_cfg
	;;
clx,s20p | \
	supergateway,s20p)
	: # S20P 的 wireless 由 wifi config 生成，统一在下方 apply_xwall_ssid 处理
	;;
redmi,ax5 | \
	redmi,ax5-jdcloud)
	redmi_ax5_wifi_cfg
	;;
aliyun,ap8220)
	aliyun_ap8220_wifi_cfg
	;;
cmcc,rax3000m)
	cmcc_rax3000m_wifi_cfg
	;;
redmi,ax6 | \
	redmi,ax6-stock)
	redmi_ax6_wifi_cfg
	;;
qihoo,360v6)
	qihoo_360v6_wifi_cfg
	;;
linksys,mx4200v1 | \
	linksys,mx4200v2 | \
	linksys,mx4300)
	linksys_mx4x00_wifi_cfg
	;;
gemtek,w1701k-ubi)
	gemtek_w1701k_wifi_cfg
	;;
link,nn6000-v2)
	link_nn6000_wifi_cfg
	;;
*)
	exit 0
	;;
esac

# 统一兜底：覆盖机型函数未显式设置或 channel/band 与预设不一致的 iface。
apply_xwall_ssid
uci commit wireless
/etc/init.d/network restart
