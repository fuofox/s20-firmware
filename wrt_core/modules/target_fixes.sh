#!/usr/bin/env bash
# target、kernel 与 base system 源码修正。

set_official_openwrt_apk_repo() {
    local version_makefile="$BUILD_DIR/include/version.mk"

    if [ ! -f "$version_makefile" ]; then
        echo "错误：当前源码缺少 include/version.mk。" >&2
        return 1
    fi

    python3 - "$version_makefile" <<'PY'
from pathlib import Path
import re
import sys

path = Path(sys.argv[1])
lines = path.read_text().splitlines(keepends=True)
matches = [
    index
    for index, line in enumerate(lines)
    if line.startswith("VERSION_REPO:=")
    and (
        "https://downloads.immortalwrt.org" in line
        or "https://downloads.openwrt.org" in line
    )
]
if len(matches) != 1:
    raise SystemExit("include/version.mk 中未找到唯一的 VERSION_REPO 定义")

index = matches[0]
line = lines[index]
if "https://downloads.openwrt.org" in line:
    raise SystemExit(0)
if "https://downloads.immortalwrt.org" not in line:
    raise SystemExit("include/version.mk 的 VERSION_REPO 不是可识别的官方仓库")

lines[index], count = re.subn(
    r"https://downloads\.immortalwrt\.org",
    "https://downloads.openwrt.org",
    line,
    count=1,
)
if count != 1:
    raise SystemExit("无法替换 include/version.mk 中的 VERSION_REPO")
path.write_text("".join(lines))
PY

    echo "已将 APK 默认软件源切换为 OpenWrt 官方仓库。"
}

disable_default_apk_mirror() {
    local settings_path="$BUILD_DIR/package/emortal/default-settings/files/99-default-settings-chinese"

    if [ ! -f "$settings_path" ]; then
        echo "错误：当前源码缺少 99-default-settings-chinese。" >&2
        return 1
    fi

    python3 - "$settings_path" <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
start_marker = "if uci -q get system.@imm_init[0].opkg_mirror"
end_marker = 'sed -i.bak "s,https://downloads.immortalwrt.org,$apk_mirror,g" "/etc/apk/repositories.d/distfeeds.list"'

if start_marker not in text and end_marker not in text:
    raise SystemExit(0)
if start_marker not in text or end_marker not in text:
    raise SystemExit("99-default-settings-chinese 中的 APK 镜像替换逻辑不完整")

start = text.index(start_marker)
end = text.index(end_marker, start) + len(end_marker)
while end < len(text) and text[end] in "\r\n":
    end += 1

path.write_text(text[:start].rstrip() + "\n\n" + text[end:].lstrip("\r\n"))
PY

    if grep -qE 'mirrors\.vsean\.net/openwrt|downloads\.immortalwrt\.org,\$apk_mirror' "$settings_path"; then
        echo "错误：ImmortalWrt APK 国内镜像替换逻辑仍然存在。" >&2
        return 1
    fi

    echo "已禁用 APK 国内镜像替换，保留 OpenWrt 官方软件源。"
}

fix_autocore_mtwifi_temperature() {
    local tempinfo="$BUILD_DIR/package/emortal/autocore/files/tempinfo"
    local patch_file="$BASE_PATH/patches/autocore-tempinfo-mtwifi.patch"

    [ -f "$tempinfo" ] && [ -f "$patch_file" ] || return 0
    grep -q 'get_mtwifi_temp()' "$tempinfo" || return 0
    grep -q 'local mtwifi_present=0' "$tempinfo" && return 0

    if (cd "$BUILD_DIR" && patch -p1 -N -r - -s < "$patch_file"); then
        echo "Applied autocore-tempinfo-mtwifi patch"
    else
        echo "ERROR: autocore-tempinfo-mtwifi.patch failed to apply cleanly" >&2
        return 1
    fi
}

fix_default_set() {
    # 注入默认主题、系统设置和目标平台通用补丁。
    if [ -d "$BUILD_DIR/feeds/luci/collections/" ]; then
        find "$BUILD_DIR/feeds/luci/collections/" -type f -name "Makefile" -exec sed -i "s/luci-theme-bootstrap/luci-theme-$THEME_SET/g" {} \;
    fi

    set_official_openwrt_apk_repo
    disable_default_apk_mirror

    if [[ $THEME_SET == argon ]]; then
        install -Dm544 "$BASE_PATH/patches/990_set_argon_primary" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/990_set_argon_primary"
    elif [[ $THEME_SET == vantage ]]; then
        install -Dm544 "$BASE_PATH/patches/990_repair_vantage_selection" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/990_repair_vantage_selection"
    fi
    install -Dm544 "$BASE_PATH/patches/991_custom_settings" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/991_custom_settings"
    install -Dm544 "$BASE_PATH/patches/992_set-wifi-uci.sh" "$BUILD_DIR/package/base-files/files/etc/uci-defaults/992_set-wifi-uci.sh"

    if [ -f "$BUILD_DIR/package/emortal/autocore/files/tempinfo" ] && [ -f "$BASE_PATH/patches/autocore-tempinfo-hwmon.patch" ]; then
        if grep -q "hwmon driver name" "$BUILD_DIR/package/emortal/autocore/files/tempinfo"; then
            : # already applied
        elif (cd "$BUILD_DIR" && patch -p1 -N -r - -s < "$BASE_PATH/patches/autocore-tempinfo-hwmon.patch"); then
            echo "Applied autocore-tempinfo-hwmon patch"
        else
            echo "WARNING: autocore-tempinfo-hwmon.patch failed to apply cleanly - rebase needed" >&2
        fi
    fi

    fix_autocore_mtwifi_temperature || return 1

    # rpcd: legacy iStoreOS backends (quickstartd) require values.token in
    # session data. Dropping the patch file into the package's patches/ dir
    # lets the package build apply it to the extracted source.
    if [[ ${LUCI_STACK:-none} == istore ]] &&
       [ -d "$BUILD_DIR/package/system/rpcd" ] && [ -f "$BASE_PATH/patches/rpcd-session-values-token.patch" ]; then
        mkdir -p "$BUILD_DIR/package/system/rpcd/patches"
        \cp -f "$BASE_PATH/patches/rpcd-session-values-token.patch" \
            "$BUILD_DIR/package/system/rpcd/patches/999-session-values-token.patch"
    fi
}

# Applied in stage_post_install_package_fixes (after feeds are fully
# installed; running this earlier can silently miss the feed dir).
apply_custom_feed_patches() {
    # istore home-page CPU temperature fallback (coreboot has no
    # thermal_zone0; C2558 coretemp exposes only temp2..temp5). A reject here
    # means the feed file drifted - rebase the patch, don't shadow it.
    local istore_lua="$BUILD_DIR/feeds/custom_feed/luci-app-quickstart/luasrc/controller/istore_backend.lua"
    if [[ ${LUCI_STACK:-none} == istore ]] &&
       [ -f "$istore_lua" ] && [ -f "$BASE_PATH/patches/istore_backend-lua.patch" ]; then
        (cd "$BUILD_DIR/feeds/custom_feed/luci-app-quickstart" && patch -p1 -N -r - -s < "$BASE_PATH/patches/istore_backend-lua.patch") \
            && echo "Applied istore_backend.lua CPU temperature fallback patch" \
            || echo "WARNING: istore_backend-lua.patch failed to apply cleanly - rebase needed" >&2
    fi

    # appfilter bundles the LuCI ACL json that luci-app-oaf also ships;
    # apk rejects the duplicate file. The LuCI app is the proper owner.
    local oaf_mk="$BUILD_DIR/feeds/custom_feed/open-app-filter/Makefile"
    if [ -f "$oaf_mk" ] && [ -f "$BASE_PATH/patches/open-app-filter-no-bundled-acl.patch" ]; then
        if (cd "$BUILD_DIR/feeds/custom_feed/open-app-filter" && patch -p1 -N -r - -s < "$BASE_PATH/patches/open-app-filter-no-bundled-acl.patch"); then
            echo "Applied open-app-filter no-bundled-acl patch"
            # force rebuild+repackage: drop build dir and the stale apk
            rm -rf "$BUILD_DIR"/build_dir/target-*/open-app-filter* 2>/dev/null
            rm -f "$BUILD_DIR"/bin/packages/*/custom_feed/appfilter-*.apk 2>/dev/null
        else
            echo "WARNING: open-app-filter-no-bundled-acl.patch failed to apply cleanly - rebase needed" >&2
        fi
    fi

    # argon base font is 0.975rem (15.6px vs bootstrap 13px); use 0.875rem
    # (14px). The sidenav brand title (1.8rem) overflows its column; use
    # 1.4rem. Match bare values: upstream ships both minified and formatted
    # variants of cascade.css and each value appears exactly once.
    local argon_css="$BUILD_DIR/feeds/custom_feed/luci-theme-argon/htdocs/luci-static/argon/css/cascade.css"
    if [ -f "$argon_css" ]; then
        if grep -q "0\.975rem" "$argon_css"; then
            sed -i 's/0\.975rem/0.875rem/g' "$argon_css"
            echo "Patched argon base font-size 0.975rem -> 0.875rem"
        fi
        if grep -q "1\.8rem" "$argon_css"; then
            sed -i 's/1\.8rem/1.4rem/g' "$argon_css"
            echo "Patched argon sidenav brand 1.8rem -> 1.4rem"
        fi
    fi

    # argon-config ships font_weight '600' (bold) as the default, both in the
    # uci config and the settings form default; normal is the sane default.
    local argon_cfg="$BUILD_DIR/feeds/custom_feed/luci-app-argon-config/root/etc/config/argon"
    if [ -f "$argon_cfg" ] && grep -q "font_weight '600'" "$argon_cfg"; then
        sed -i "s/option font_weight '600'/option font_weight 'normal'/" "$argon_cfg"
        echo "Patched argon default font_weight 600 -> normal"
    fi
    local argon_js="$BUILD_DIR/feeds/custom_feed/luci-app-argon-config/htdocs/luci-static/resources/view/argon-config.js"
    if [ -f "$argon_js" ] && grep -q "default = '600'\|o.default='600'" "$argon_js"; then
        sed -i "s/default = '600'/default = 'normal'/; s/o.default='600'/o.default='normal'/" "$argon_js"
        echo "Patched argon-config form default font -> normal"
    fi

    # smartdns 1.2025.47: git-repack tarball is on no mirror and its hash is
    # not reproducible across toolchains; fetch the commit tarball from
    # codeload instead (identical bytes everywhere). Self-retires when the
    # feed bumps the version (grep guard stops matching).
    local sd_mk="$BUILD_DIR/feeds/packages/net/smartdns/Makefile"
    if [ -f "$sd_mk" ] && [ -f "$BASE_PATH/patches/smartdns-codeload.patch" ] \
        && ! grep -q "codeload.github.com/pymumu/smartdns" "$sd_mk"; then
        (cd "$BUILD_DIR/feeds/packages/net/smartdns" && patch -p1 -N -r - -s < "$BASE_PATH/patches/smartdns-codeload.patch") \
            && echo "Applied smartdns codeload patch" \
            || echo "WARNING: smartdns-codeload.patch failed to apply cleanly - rebase needed" >&2
    fi
}


change_dnsmasq2full() {
    if ! grep -q "dnsmasq-full" $BUILD_DIR/include/target.mk; then
        sed -i 's/dnsmasq/dnsmasq-full/g' ./include/target.mk
    fi
}


fix_mk_def_depends() {
    sed -i 's/libustream-mbedtls/libustream-openssl/g' $BUILD_DIR/include/target.mk 2>/dev/null
    if [ -f $BUILD_DIR/target/linux/qualcommax/Makefile ]; then
        sed -i 's/wpad-openssl/wpad-mesh-openssl/g' $BUILD_DIR/target/linux/qualcommax/Makefile
    fi
}


fix_kconfig_recursive_dependency() {
    local file="$BUILD_DIR/scripts/package-metadata.pl"
    if [ -f "$file" ]; then
        sed -i 's/<PACKAGE_\$pkgname/!=y/g' "$file"
        echo "已修复 package-metadata.pl 的 Kconfig 递归依赖生成逻辑。"
    fi
}


fix_kernel_noninteractive_config() {
    # Kernel/Configure/Default 只是把 .config.set 复制成 .config，不会调用
    # olddefconfig。testing kernel 6.18.66 新增的 Kconfig 符号（如 ARM64_BRBE）
    # 未在 target/linux/*/config-6.18 中定义时，target/linux/compile 触发的
    # syncconfig 会打印 "Restart config..." 并进入交互式问答，CI 读到 EOF
    # 后以 "scripts/kconfig/Makefile:85: syncconfig Error 1" 失败。
    # 注入一次非交互 olddefconfig，让新增符号按默认值落到内核 .config。
    local defaults_mk="$BUILD_DIR/include/kernel-defaults.mk"
    [ -f "$defaults_mk" ] || return 0

    if ! python3 - "$defaults_mk" <<'PY'
import pathlib
import sys

path = pathlib.Path(sys.argv[1])
text = path.read_text(encoding="utf-8")
needle = "\t$(_SINGLE)$(KERNEL_MAKE) olddefconfig"
if needle in text:
    sys.exit(0)
marker = "\tgrep '=[ym]' $(LINUX_DIR)/.config.set"
if marker not in text:
    print("Warning: kernel-defaults.mk Configure marker not found; skip olddefconfig injection", file=sys.stderr)
    sys.exit(0)
path.write_text(text.replace(marker, needle + "\n" + marker, 1), encoding="utf-8")
PY
    then
        echo "警告：注入内核 olddefconfig 失败，继续构建" >&2
        return 0
    fi
    echo "已为内核配置阶段注入非交互 olddefconfig。"
}


update_default_lan_addr() {
    local CFG_PATH="$BUILD_DIR/package/base-files/files/bin/config_generate"
    if [ -f $CFG_PATH ]; then
        sed -i 's/192\.168\.[0-9]*\.[0-9]*/'$LAN_ADDR'/g' $CFG_PATH
    fi
}

update_default_hostname() {
    local CFG_PATH="$BUILD_DIR/package/base-files/files/bin/config_generate"
    local target="${HOSTNAME_DEFAULT:-Wall-WRT}"
    [ -f "$CFG_PATH" ] || return 0
    # ImmortalWrt/OpenWrt 首次启动生成器里的写法为 @system[-1]（个别版本为 @system[0]）
    local count
    count=$(grep -cE "set system\.@system\[-?[01]\]\.hostname='[^']*'" "$CFG_PATH" 2>/dev/null || true)
    if [ "$count" -lt 1 ]; then
        echo "警告: 未在 config_generate 中定位默认 hostname，跳过主机名修改" >&2
        return 0
    fi
    sed -i -E "s/(set system\.@system\[-?[01]\]\.hostname=')[^']*'/\1${target}'/" "$CFG_PATH"
    echo "默认主机名已设为: $target"
}

update_default_wifi_ssid() {
    # 默认 SSID 分两条链路，命名须一致（见 patches/992_set-wifi-uci.sh 顶部常量）：
    # 1) 闭源 mtwifi (S20P-WIFI-YES)：首次启动由 mtwifi.uc 的
    #    get_band_defaults() 生成 /etc/config/wireless，必须在构建期改源码；
    #    /etc/config/wireless 生成晚于 uci-defaults，运行时改会被覆盖。
    # 2) 其余 3 套 (mac80211/ath11k)：由 uci-defaults 992_set-wifi-uci.sh
    #    在首次启动时设置；雅典娜 5.8G 单独命名 XWall-6E。
    local mtwifi_uc="$BUILD_DIR/package/mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc"
    local dat_dir="$BUILD_DIR/package/mtk/drivers/wifi-profile/files/mt7986"
    local count

    if [ -f "$mtwifi_uc" ]; then
        sed -i \
            -e 's/ssid: "ImmortalWrt-2\.4G"/ssid: "XWall"/' \
            -e 's/ssid: "ImmortalWrt-5G"/ssid: "XWall-5G"/' \
            -e 's/ssid: "ImmortalWrt-6G"/ssid: "XWall-6E"/' \
            "$mtwifi_uc"
        count=$(grep -c 'ssid: "XWall' "$mtwifi_uc" 2>/dev/null || true)
        if [ "$count" -lt 3 ]; then
            echo "警告: mtwifi.uc 默认 SSID 仅替换 $count 处（预期 3 处），请检查上游写法" >&2
        else
            echo "闭源 mtwifi 默认 SSID 已设为 XWall / XWall-5G / XWall-6E"
        fi
    fi

    # 兜底：L2 dat 的 SSID1 默认值。converter.uc 会用 uci 的 ssid 覆盖它，
    # 但直接读 dat 的路径仍会用到该默认值。
    if [ -d "$dat_dir" ]; then
        local dat
        for dat in "$dat_dir"/*.dat; do
            [ -f "$dat" ] || continue
            sed -i -e 's/^SSID1=MT7986_AX6000_2\.4G$/SSID1=XWall/' \
                   -e 's/^SSID1=MT7986_AX6000_5G$/SSID1=XWall-5G/' "$dat"
        done
    fi
}


remove_something_nss_kmod() {
    local ipq_mk_path="$BUILD_DIR/target/linux/qualcommax/Makefile"
    local target_mks=("$BUILD_DIR/target/linux/qualcommax/ipq60xx/target.mk" "$BUILD_DIR/target/linux/qualcommax/ipq807x/target.mk")

    for target_mk in "${target_mks[@]}"; do
        if [ -f "$target_mk" ]; then
            sed -i 's/kmod-qca-nss-crypto//g' "$target_mk"
        fi
    done

    if [ -f "$ipq_mk_path" ]; then
        sed -i '/kmod-qca-nss-drv-eogremgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-gre/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-map-t/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-match/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-mirror/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tun6rd/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-tunipip6/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-vxlanmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-drv-wifi-meshmgr/d' "$ipq_mk_path"
        sed -i '/kmod-qca-nss-macsec/d' "$ipq_mk_path"

        sed -i 's/automount //g' "$ipq_mk_path"
        sed -i 's/cpufreq //g' "$ipq_mk_path"
    fi
}


update_affinity_script() {
    local affinity_script_dir="$BUILD_DIR/target/linux/qualcommax"

    if [ -d "$affinity_script_dir" ]; then
        find "$affinity_script_dir" -name "set-irq-affinity" -exec rm -f {} \;
        find "$affinity_script_dir" -name "smp_affinity" -exec rm -f {} \;
        install -Dm755 "$BASE_PATH/patches/smp_affinity" "$affinity_script_dir/base-files/etc/init.d/smp_affinity"
    fi
}


fix_hash_value() {
    local makefile_path="$1"
    local old_hash="$2"
    local new_hash="$3"
    local package_name="$4"

    if [ -f "$makefile_path" ]; then
        sed -i "s/$old_hash/$new_hash/g" "$makefile_path"
        echo "已修正 $package_name 的哈希值。"
    fi
}


apply_hash_fixes() {
    fix_hash_value \
        "$BUILD_DIR/package/feeds/packages/smartdns/Makefile" \
        "860a816bf1e69d5a8a2049483197dbebe8a3da2c9b05b2da68c85ef7dee7bdde" \
        "582021891808442b01f551bc41d7d95c38fb00c1ec78a58ac3aaaf898fbd2b5b" \
        "smartdns"

    fix_hash_value \
        "$BUILD_DIR/package/feeds/packages/smartdns/Makefile" \
        "320c99a65ca67a98d11a45292aa99b8904b5ebae5b0e17b302932076bf62b1ec" \
        "43e58467690476a77ce644f9dc246e8a481353160644203a1bd01eb09c881275" \
        "smartdns"
}


sync_ath11k_fw_package_names() {
    # 覆盖后的 Makefile 只提供 *-ddwrt 包名（VIKINGYFY/immortalwrt main），而上游
    # qualcommax 的 target.mk / image/*.mk 里仍引用旧包名，例如
    # image/ipq60xx.mk 的 Device/jdcloud_re-cs-02:
    #   DEVICE_PACKAGES := ipq-wifi-jdcloud_re-cs-02 ath11k-firmware-qcn9074
    # 该名字会进入 per-device rootfs 的 `apk add`，报
    # "ath11k-firmware-qcn9074 (no such package): required by: world[...]"。
    # 从新 Makefile 自动推导 *-ddwrt 包名，同步所有 qualcommax 引用，
    # 上游若改回普通包名或新增固件变体时无需再改这里。
    local makefile="$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"
    local target_dir="$BUILD_DIR/target/linux/qualcommax"
    local pkg old target_file
    local -a target_files=()

    [[ -f $makefile && -d $target_dir ]] || return 0

    for target_file in \
        "$target_dir"/ipq60xx/target.mk \
        "$target_dir"/ipq807x/target.mk \
        "$target_dir"/ipq50xx/target.mk \
        "$target_dir"/image/*.mk; do
        if [[ -f $target_file ]]; then
            target_files+=("$target_file")
        fi
    done
    (( ${#target_files[@]} > 0 )) || return 0

    while IFS= read -r pkg; do
        old="${pkg%-ddwrt}"
        for target_file in "${target_files[@]}"; do
            # 右边界排除 '-'，因此不会重复改写已带 -ddwrt 的名字（幂等），
            # 也不会把 ath11k-firmware-ipq5018-qcn6122 之类变体误改。
            # 前置 '-'（排除语法）会保留，例如 -ath11k-firmware-ipq6018。
            sed -i 's/'"$old"'\([^-[:alnum:]_]\|$\)/'"$pkg"'\1/g' "$target_file"
        done
    done < <(sed -n 's/^define Package\/\(ath11k-firmware-[[:alnum:]_-]*-ddwrt\)$/\1/p' "$makefile")

    echo "已同步 qualcommax target/image 中的 ath11k 固件依赖为 ddwrt 包名（${#target_files[@]} 个文件）。"
}


update_ath11k_fw() {
    local makefile="$BUILD_DIR/package/firmware/ath11k-firmware/Makefile"
    local new_mk="$BASE_PATH/patches/ath11k_fw.mk"
    local url="https://raw.githubusercontent.com/VIKINGYFY/immortalwrt/refs/heads/main/package/firmware/ath11k-firmware/Makefile"

    if [ -d "$(dirname "$makefile")" ]; then
        echo "正在更新 ath11k-firmware Makefile..."
        if ! curl_retry -fsSL -o "$new_mk" "$url"; then
            echo "错误：从 $url 下载 ath11k-firmware Makefile 失败" >&2
            exit 1
        fi
        if [ ! -s "$new_mk" ]; then
            echo "错误：下载的 ath11k-firmware Makefile 为空文件" >&2
            exit 1
        fi
        mv -f "$new_mk" "$makefile"
        sync_ath11k_fw_package_names
    fi
}


change_cpuusage() {
    local luci_rpc_path="$BUILD_DIR/feeds/luci/modules/luci-base/root/usr/share/rpcd/ucode/luci"
    local qualcommax_sbin_dir="$BUILD_DIR/target/linux/qualcommax/base-files/sbin"
    local filogic_sbin_dir="$BUILD_DIR/target/linux/mediatek/filogic/base-files/sbin"

    if [ -f "$luci_rpc_path" ]; then
        sed -i "s#const fd = popen('top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\'')#const cpuUsageCommand = access('/sbin/cpuusage') ? '/sbin/cpuusage' : 'top -n1 | awk \\\'/^CPU/ {printf(\"%d%\", 100 - \$8)}\\\''#g" "$luci_rpc_path"
        sed -i '/cpuUsageCommand/a \\t\t\tconst fd = popen(cpuUsageCommand);' "$luci_rpc_path"
    fi

    local old_script_path="$BUILD_DIR/package/base-files/files/sbin/cpuusage"
    if [ -f "$old_script_path" ]; then
        rm -f "$old_script_path"
    fi

    if [ -d "$BUILD_DIR/target/linux/qualcommax" ]; then
        install -Dm755 "$BASE_PATH/patches/cpuusage" "$qualcommax_sbin_dir/cpuusage"
    fi
    if [ -d "$BUILD_DIR/target/linux/mediatek" ]; then
        install -Dm755 "$BASE_PATH/patches/hnatusage" "$filogic_sbin_dir/cpuusage"
    fi
}


update_nss_pbuf_performance() {
    local pbuf_path="$BUILD_DIR/package/kernel/mac80211/files/pbuf.uci"
    if [ -d "$(dirname "$pbuf_path")" ] && [ -f $pbuf_path ]; then
        sed -i "s/auto_scale '1'/auto_scale 'off'/g" $pbuf_path
        sed -i "s/scaling_governor 'performance'/scaling_governor 'schedutil'/g" $pbuf_path
    fi
}


update_nss_diag() {
    local file="$BUILD_DIR/package/kernel/mac80211/files/nss_diag.sh"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        \rm -f "$file"
        install -Dm755 "$BASE_PATH/patches/nss_diag.sh" "$file"
    fi
}


fix_compile_coremark() {
    local file="$BUILD_DIR/feeds/packages/utils/coremark/Makefile"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        sed -i 's/mkdir \$/mkdir -p \$/g' "$file"
    fi
}


update_dnsmasq_conf() {
    local file="$BUILD_DIR/package/network/services/dnsmasq/files/dhcp.conf"
    if [ -d "$(dirname "$file")" ] && [ -f "$file" ]; then
        sed -i '/dns_redirect/d' "$file"
    fi
}


add_backup_info_to_sysupgrade() {
    local conf_path="$BUILD_DIR/package/base-files/files/etc/sysupgrade.conf"

    if [ -f "$conf_path" ]; then
        cat >"$conf_path" <<'EOF'
/etc/AdGuardHome.yaml
/etc/easytier
/etc/lucky/
EOF
    fi
}
