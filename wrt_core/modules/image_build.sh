#!/usr/bin/env bash
# Actions 多设备镜像构建的临时 rootfs 空间回收，以及固件产物收集后的精简。

enable_ci_rootfs_reclamation() {
    [[ ${GITHUB_ACTIONS:-} == "true" ]] || return 0
    grep -qxF 'CONFIG_TARGET_mediatek_filogic=y' .config || return 0
    grep -qxF 'CONFIG_TARGET_MULTI_PROFILE=y' .config || return 0
    grep -qxF 'CONFIG_TARGET_PER_DEVICE_ROOTFS=y' .config || return 0

    python3 - include/image.mk <<'PY'
from pathlib import Path
import sys

path = Path(sys.argv[1])
text = path.read_text()
marker = "# WRT: reclaim compressed per-device rootfs in CI."
if marker in text:
    raise SystemExit(0)

recipe = """$(KDIR)/root.%: kernel_prepare
\t$(call Image/mkfs/$(word 1,$(target_params)),$(target_params))
"""
if text.count(recipe) != 1:
    raise SystemExit("无法定位唯一的 rootfs 镜像生成规则，停止构建以避免磁盘写满")

replacement = """# WRT: reclaim compressed per-device rootfs in CI.
# Only squashfs may consume this directory: keep it for initramfs, other
# filesystems or squashfs variants which can still need the same package set.
wrt_reclaim_rootfs = $(and $(filter 1,$(WRT_RECLAIM_ROOTFS)),\\
\t$(filter squashfs,$(word 1,$(target_params))),\\
\t$(call param_get,pkg,$(target_params)),\\
\t$(filter squashfs,$(TARGET_FILESYSTEMS)),\\
\t$(if $(filter-out squashfs,$(TARGET_FILESYSTEMS))$(CONFIG_TARGET_ROOTFS_INITRAMFS)$(FS_OPTIONS/squashfs),,1))

""" + recipe + """\t$(if $(wrt_reclaim_rootfs),rm -rf "$(call mkfs_target_dir,$(target_params))")
"""
path.write_text(text.replace(recipe, replacement))
PY

    export WRT_RECLAIM_ROOTFS=1
    echo "已启用 CI 多设备 rootfs 回收：squashfs 生成后释放临时目录。"
}


prune_uartboot_bl2_artifacts() {
    # ATF 在 mediatek/filogic 下会一次性编出 8 个 *-ram-*-bl2.bin
    # (BOOT_DEVICE=ram, RAM_BOOT_UART_DL=1)，即 4 种 SoC × 不同 DDR 类型的
    # mtk_uartboot 串口救砖引导程序。它们不是固件镜像，且 BL2 内含 DDR
    # 初始化代码，必须严格匹配 SoC / 内存颗粒；其余 7 个对本机型无用。
    # 若不处理，rename_firmware.py 会把它们全部识别为 "bl2" 并编号成
    # -bl2.bin / -bl2-2.bin ... -bl2-8.bin 一起发到 Release。
    local firmware_dir=$1
    local dev=$2
    local keep="" f name

    case "$dev" in
        S20P-WIFI-YES|S20P-WIFI-OPEN) keep="mt7986-ram-ddr4-bl2.bin" ;;
        *) return 0 ;;
    esac

    while IFS= read -r -d '' f; do
        name=$(basename "$f")
        if [[ $name == "$keep" ]]; then
            continue
        fi
        rm -f "$f"
        echo "已忽略不适用于本机的 UART 救砖 BL2：$name"
    done < <(find "$firmware_dir" -maxdepth 1 -type f -name "*-ram-*-bl2.bin" -print0)

    if [[ -f "$firmware_dir/$keep" ]]; then
        mv -f "$firmware_dir/$keep" "$firmware_dir/mt7986-uartboot-bl2.bin"
        echo "已保留 UART 救砖 BL2：mt7986-uartboot-bl2.bin（MT7986 / DDR4）"
    fi
}
