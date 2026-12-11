#!/usr/bin/env bash
# LuCI 展示、菜单和前端相关修正。

set_build_signature() {
    local file="$BUILD_DIR/feeds/luci/modules/luci-mod-status/htdocs/luci-static/resources/view/status/include/10_system.js"
    if [ -d "$(dirname "$file")" ] && [ -f $file ]; then
        sed -i "s/(\(luciversion || ''\))/(\1) + (' \/ build by dqsq2e2')/g" "$file"
    fi
}

update_menu_location() {
    local samba4_path="$BUILD_DIR/feeds/luci/applications/luci-app-samba4/root/usr/share/luci/menu.d/luci-app-samba4.json"
    if [ -d "$(dirname "$samba4_path")" ] && [ -f "$samba4_path" ]; then
        sed -i 's/nas/services/g' "$samba4_path"
    fi

    local tailscale_path="$(get_custom_feed_worktree_dir)/luci-app-tailscale/root/usr/share/luci/menu.d/luci-app-tailscale.json"
    if [ -d "$(dirname "$tailscale_path")" ] && [ -f "$tailscale_path" ]; then
        sed -i 's/services/vpn/g' "$tailscale_path"
    fi

    # 菜单/界面文案汉化：Docker -> 容器，iStore -> 商城。
    # 同时覆盖 custom_feed 工作树和 feeds/luci 官方树，兼容两种来源。
    local rename_roots=(
        "$(get_custom_feed_worktree_dir)"
        "$BUILD_DIR/feeds/luci/applications"
        "$BUILD_DIR/feeds/istore"
    )
    local rename_root rename_file
    for rename_root in "${rename_roots[@]}"; do
        [ -d "$rename_root" ] || continue
        while IFS= read -r rename_file; do
            sed -i \
                -e 's/_("Docker")/_("容器")/g' \
                -e 's/_('\''Docker'\'')/_('\''容器'\'')/g' \
                -e 's/"title": "Docker"/"title": "容器"/g' \
                -e 's/_("iStore")/_("商城")/g' \
                -e 's/_('\''iStore'\'')/_('\''商城'\'')/g' \
                -e 's/"title": "iStore"/"title": "商城"/g' \
                "$rename_file"
        done < <(find "$rename_root" -type f \( -name '*.lua' -o -name '*.json' -o -name '*.js' -o -name '*.uc' \) \
            \( -path '*dockerman*' -o -path '*store*' -o -path '*docker*' \) 2>/dev/null)
    done
    echo "菜单文案已汉化：Docker->容器，iStore->商城"
}


update_nginx_ubus_module() {
    local makefile_path="$BUILD_DIR/feeds/packages/net/nginx/Makefile"
    local source_date="2024-03-02"
    local source_version="564fa3e9c2b04ea298ea659b793480415da26415"
    local mirror_hash="92c9ab94d88a2fe8d7d1e8a15d15cfc4d529fdc357ed96d22b65d5da3dd24d7f"

    if [ -f "$makefile_path" ]; then
        sed -i "s/SOURCE_DATE:=2020-09-06/SOURCE_DATE:=$source_date/g" "$makefile_path"
        sed -i "s/SOURCE_VERSION:=b2d7260dcb428b2fb65540edb28d7538602b4a26/SOURCE_VERSION:=$source_version/g" "$makefile_path"
        sed -i "s/MIRROR_HASH:=515bb9d355ad80916f594046a45c190a68fb6554d6795a54ca15cab8bdd12fda/MIRROR_HASH:=$mirror_hash/g" "$makefile_path"
        echo "已更新 nginx-mod-ubus 模块的 SOURCE_DATE, SOURCE_VERSION 和 MIRROR_HASH。"
    else
        echo "错误：未找到 $makefile_path 文件，无法更新 nginx-mod-ubus 模块。" >&2
    fi
}
