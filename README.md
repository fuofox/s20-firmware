## 高质量免费交流群

- [加入 IPQ技术讨论群](https://qm.qq.com/q/v7nMhzB4oU)
- 该群为普通交流群。

## 高质量付费中转站

- [注册高质量付费中转站](https://api.zipimg.cn/register?aff=LMPJPW5QCLPL)
- [加入 LiBwrt-Ai学习群](https://qm.qq.com/q/HTa7OiWNCU)
- 该群为 AI 中转站群。

---

# 本仓库说明（龙物 S20P 定制版）

本仓库是 `dqsq2e2/wrt_release` 的定制分支，**只保留两种机型的 4 套配置**：**龙物 S20P**（MT7986A / Filogic 830，2G+128G eMMC，开源/闭源各一套）和 **京东云雅典娜 AX6600**（IPQ6018，设备 `jdcloud_re-cs-02`，LiBwrt NSS / ImmortalWrt+Honk 各一套）。每套配置都只构建**单个设备**，其余机型已移除；仍保留定时监听上游源码变更并自动编译发布的能力。

精简后仅支持以下 4 套配置：

| 配置名 | 机型 | 驱动 / 加速 | 源码 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | 龙物 S20P（AX6000） | 闭源 mtwifi + HNAT | `chasey-dev/immortalwrt-mt798x-rebase` 25.12 |
| `S20P-WIFI-OPEN` | 龙物 S20P（AX6000） | 开源 mt76 | `VIKINGYFY/immortalwrt` owrt (6.18) |
| `jdcloud_ipq60xx_libwrt` | 雅典娜(02) 单设备 | ath11k + NSS + Honk/eBPF | `LiBwrt/openwrt-6.x` 25.12-nss |
| `jdcloud_ipq60xx_immwrt_honk` | 雅典娜(02) 单设备 | ath11k + NSS + Honk/eBPF | `laipeng668/immortalwrt` openwrt-25.12 (测试内核 6.18) |

> **4 套配置均默认编译 Honk**（`honk` 片段），由 `kenzok8/openwrt-honk` 提供**预编译 core**（按 aarch64 架构解压发布包，无需本地 Rust/BPF 工具链），Doona 管理界面默认监听 `127.0.0.1:9527`。内核侧开启 `BPF_EVENTS` / `CGROUP_BPF` / `XDP_SOCKETS` 等 eBPF 前置；BTF 由 S20P 的内核内建 `DEBUG_INFO_BTF` 或雅典娜的 detached `vmlinux-btf` 包提供（见 [第 9 节](#9-构建体系与片段)的 `athena_btf_external` 片段，原因是雅典娜 `KERNEL_SIZE := 6144k`）。`jdcloud_ipq60xx_libwrt` 保留 NSS 11.4 + ath11k NSS offload（参考 Wall-WRT 的 LibWrt 路线），与内核层 eBPF 前置不冲突。

本分支相对上游的定制（LAN IP、主机名、菜单汉化、新增插件）集中记录在 [第 10 节](#10-龙物-s20p-定制说明)，插件源码与依赖见 [第 7 节](#7-三方插件)。

> **驱动类型说明**：`S20P-WIFI-YES` 使用 `chasey-dev/immortalwrt-mt798x-rebase` 的 `25.12` 分支，是**联发科闭源 WiFi 驱动**（`kmod-mt_wifi` / `CONFIG_MTK_MT_WIFI=m` / `CONFIG_MTK_CHIP_MT7986=y`），并带 `kmod-mediatek_hnat` 硬件加速；`S20P-WIFI-OPEN` 走 `VIKINGYFY/immortalwrt` 的 `owrt` 分支，是**开源 mt76 驱动**，WiFi 由设备 `DEVICE_PACKAGES` 默认带入。两套雅典娜均带 Honk：LiBwrt NSS（25.12-nss，NSS 固件 11.4 + WiFi offload）与 laipeng668 ImmortalWrt NSS（测试内核 6.18，参考 Wall-WRT 方案：NSS 固件 12.5、关闭 NSS WiFi offload、走普通 ath11k、eBPF/BTF 数据面）。差异仅在 NSS 固件版本与 WiFi offload 路线，eBPF/BTF 数据面一致。

---

# 编译指南

本仓库用于按设备配置自动拉取 OpenWrt / ImmortalWrt / LiBwrt 源码、应用自定义补丁与软件包配置，并输出固件到 `firmware/` 目录。

## 1. 环境准备

推荐使用 Ubuntu LTS 或其他主流 Linux 发行版。OpenWrt 编译对磁盘空间、内存和文件系统大小写敏感性有要求，建议预留充足磁盘空间并在原生 Linux 文件系统中编译。

## 2. 安装编译依赖

```bash
sudo apt -y update
sudo apt -y full-upgrade
sudo apt install -y dos2unix libfuse-dev
sudo bash -c 'bash <(curl -sL https://build-scripts.immortalwrt.org/init_build_environment.sh)'
```

容器构建还需要已安装并可正常运行的 Docker。

## 3. 获取源码

```bash
git clone https://github.com/fuofox/s20-firmware.git
cd s20-firmware
```

## 4. 编译用法

### 交互式选择

直接运行脚本会列出当前 `wrt_core/compilecfg/*.ini` 与 `wrt_core/deconfig/*.config` 同时存在的设备配置，并提示选择构建模式：

```bash
./build.sh
```

### 直接指定设备

```bash
./build.sh <设备配置名> [debug|container|container_debug|config_preview]
```

构建模式说明：

| 模式 | 命令示例 | 说明 |
| --- | --- | --- |
| 默认 | `./build.sh S20P-WIFI-YES` | 拉取源码、应用配置、下载依赖并完整编译固件。 |
| `debug` | `./build.sh S20P-WIFI-YES debug` | 执行到 `make defconfig` 后停止，用于检查配置，不产出固件。 |
| `container` | `./build.sh S20P-WIFI-YES container` | 使用 Docker 容器执行完整构建，减少本机环境差异。 |
| `container_debug` | `./build.sh S20P-WIFI-YES container_debug` | 在 Docker 容器中执行 debug 流程并进入交互 shell。 |
| `config_preview` | `./build.sh S20P-WIFI-YES config_preview` | 只预览配置片段组合，不拉取源码、不写构建目录。 |

可通过环境变量临时追加或移除配置片段：

```bash
ADD_CONFIG_FRAGMENTS=vantage REMOVE_CONFIG_FRAGMENTS=istore ./build.sh S20P-WIFI-YES config_preview
REMOVE_CONFIG_FRAGMENTS=wall_plugins ./build.sh S20P-WIFI-YES config_preview
```

GitHub Actions 的手动构建也提供 `add_fragments` 与 `remove_fragments` 输入项，语义与上述环境变量一致。

编译完成后，脚本会从 `<BUILD_DIR>/bin/targets/` 收集固件文件到仓库根目录的 `firmware/`。每次完整构建前会清理旧的目标固件文件，`firmware/Packages.manifest` 会被移除。

### 自动云编译与空间控制

`.github/workflows/upstream_watch.yml` 每 6 小时错峰检查一次以下配置对应的上游源码分支，也可以手动指定单个配置或强制构建：

- `S20P-WIFI-YES`
- `S20P-WIFI-OPEN`
- `jdcloud_ipq60xx_libwrt`
- `jdcloud_ipq60xx_immwrt_honk`

检测指纹由上游分支提交、设备配置、公共配置、有效 fragments 和共享构建脚本共同生成。只有不存在成功构建标记时才调用 Release 工作流；构建或发布失败不会写入标记。首次启用监听时会为尚无成功标记的配置执行一次构建。

云编译空间策略：

- 监听配置沿用工作流的并发限制，避免过多大型多设备任务同时发布和写缓存。
- Actions 缓存只保存 `.ccache`、host staging 和 toolchain staging，不保存目标 `build_dir`、目标 staging 或固件输出。
- ccache 上限为 2 GiB；普通 Build 产物只保留 3 天。
- `S20P-WIFI-YES` 和 `S20P-WIFI-OPEN` 不再额外打包所有 kmod，避免在固件之外再次生成大型重复归档；两套雅典娜配置仍保留 kmod 归档。
- Release 上传后执行 `make clean` 并删除目标构建目录、目标 staging、`bin` 和临时发布目录，但保留可复用的 host/toolchain 缓存。
- 每个品牌型号保留最近 2 个日聚合 Release；维护任务清理过期普通缓存和已完成的工作流记录，并为每个配置保留最近 5 个成功指纹标记。

### 固件产物命名

所有云编译产物统一按 **品牌型号-固件类型-日期-构建编号** 命名，日期为 `YYYYMMDD`（东八区），构建编号取 GitHub Actions 的 `GITHUB_RUN_NUMBER`（递增，便于排序与追溯）。例如 `LongWu-S20P-ImmortalWrt-Closed-20261211-42`。

| 配置 | 品牌型号 | 固件类型 | 前缀示例 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | `LongWu-S20P` | `ImmortalWrt-Closed`（闭源 mtwifi） | `LongWu-S20P-ImmortalWrt-Closed-20261211-42` |
| `S20P-WIFI-OPEN` | `LongWu-S20P` | `ImmortalWrt-Open`（开源 mt76） | `LongWu-S20P-ImmortalWrt-Open-20261211-42` |
| `jdcloud_ipq60xx_libwrt` | `JDCloud-Athena` | `LiBwrt` | `JDCloud-Athena-LiBwrt-20261211-42` |
| `jdcloud_ipq60xx_immwrt_honk` | `JDCloud-Athena` | `ImmortalWrt` | `JDCloud-Athena-ImmortalWrt-20261211-42` |

应用范围与规则：

- **固件文件**：`firmware/` 下的镜像与 manifest 重命名为 `<前缀>-<镜像类型后缀>`，保留上游的 `squashfs-sysupgrade` / `squashfs-factory` / `initramfs-kernel` / `fip` 等标识，例如 `...-42-squashfs-sysupgrade.bin`；设备 manifest 为 `<前缀>.manifest`。
- **UART 救砖 BL2 精简**：上游 ATF 在 `mediatek/filogic` 下会一次性生成 8 个 `*-ram-*-bl2.bin`（4 种 SoC × 不同 DDR 类型，供 `mtk_uartboot` 经串口载入片内 SRAM 救砖用），它们不是固件镜像且 BL2 内含 DDR 初始化代码，必须匹配 SoC/DDR。`wrt_core/modules/image_build.sh` 的 `prune_uartboot_bl2_artifacts()` 在 CI 收集后只保留与龙物 S20P（MT7986A / DDR4）匹配的 `mt7986-ram-ddr4-bl2.bin`，改名为 `mt7986-uartboot-bl2.bin`，最终产物为 `<前缀>-uartboot-bl2.bin`；其余 7 个不进 Release，两套雅典娜配置不产生此类文件、直接跳过。本地构建不注入 `FIRMWARE_NAME_PREFIX`，保持上游原始文件名不变。正常 sysupgrade 不需要这个文件。
- **Release tag 与标题**：按 **品牌-型号-时间** 命名为 `<品牌型号>-<YYYYMMDD>`（如 `LongWu-S20P-20261212`），**不含固件类型与构建编号**。同一天、同一品牌型号的多套配置（如 `ImmortalWrt-Closed` / `ImmortalWrt-Open`，或 `LiBwrt` / `ImmortalWrt`）全部上传到同一个 Release 的 Assets，靠固件文件名里的类型与构建编号区分。`wrt_core/ci/publish_release.sh` 负责幂等创建与并发上传，Release 说明统一取自静态文件 `wrt_core/ci/release_body.txt`（只写通用信息，**不列插件说明**）。按 `<品牌型号>-` 前缀只保留最近 2 个日期的聚合 Release。
- **旧格式迁移**：`wrt_core/ci/consolidate_releases.py` 把历史「一次构建一个 Release」的资产迁移到对应的日聚合 Release，确认迁移成功后才删除旧 Release 与 tag；维护任务每次自动执行，也可本地用 `--repo <owner/repo> --apply --delete-old` 手动运行（默认 dry-run）。
- **Actions artifact 名**：直接使用该前缀。
- **kmod 归档**：`<前缀>-kmods.tar.gz`（仅两套雅典娜配置生成）。

映射的唯一数据源是 `wrt_core/ci/firmware_naming.sh`，重命名由 `wrt_core/ci/rename_firmware.py` 在固件收集完成后执行。只有 CI 注入 `FIRMWARE_NAME_PREFIX` 时才重命名；**本地构建不设置该变量，保持上游原始文件名**。

## 5. 支持设备

设备配置名来自 `wrt_core/compilecfg/` 和 `wrt_core/deconfig/` 中同名文件。当前支持：

| 厂商 / 平台 | 设备（单设备构建） | 配置名 |
| --- | --- | --- |
| CLX | 龙物 S20P（AX6000，MT7986A，2G+128G eMMC）— 闭源 | `S20P-WIFI-YES` |
| CLX | 龙物 S20P（AX6000）— 开源 mt76 | `S20P-WIFI-OPEN` |
| 京东云 | 雅典娜(02)（`jdcloud_re-cs-02`）— LiBwrt NSS + Honk | `jdcloud_ipq60xx_libwrt` |
| 京东云 | 雅典娜(02)（`jdcloud_re-cs-02`）— ImmortalWrt NSS + Honk | `jdcloud_ipq60xx_immwrt_honk` |

> 所有配置均只构建**单个设备**，且 4 套均默认编译 Honk。S20P 两套分别对应闭源 mtwifi 与开源 mt76；两套雅典娜都只构建 `jdcloud_re-cs-02`，上游分别为 `LiBwrt/openwrt-6.x`（25.12-nss + NSS 11.4 offload + Honk）和 `laipeng668/immortalwrt`（openwrt-25.12 + 测试内核 6.18 + Honk，参考 Wall-WRT）。

示例：

```bash
./build.sh S20P-WIFI-YES
./build.sh S20P-WIFI-OPEN config_preview
./build.sh jdcloud_ipq60xx_libwrt container
./build.sh jdcloud_ipq60xx_immwrt_honk
```

## 6. 配置来源

每个设备由两类文件共同定义：

- `wrt_core/compilecfg/<设备配置名>.ini`：定义源码仓库、分支、构建目录、默认配置片段、可选提交哈希和容器 SDK 镜像。
- `wrt_core/deconfig/<设备配置名>.config`：定义 OpenWrt 目标平台、设备和软件包配置。

精简后仅保留 4 套配置，各自使用不同上游源码：

| 配置名 | 上游源码 | 分支 | 默认片段 |
| --- | --- | --- | --- |
| `S20P-WIFI-YES` | `chasey-dev/immortalwrt-mt798x-rebase` | `25.12` | `docker_deps,honk,istore,wall_plugins` |
| `S20P-WIFI-OPEN` | `VIKINGYFY/immortalwrt` | `owrt` | `docker_deps,honk,istore,wall_plugins` |
| `jdcloud_ipq60xx_libwrt` | `LiBwrt/openwrt-6.x` | `25.12-nss` | `nss,honk,docker_deps,proxy,istore,athena_btf_external` |
| `jdcloud_ipq60xx_immwrt_honk` | `laipeng668/immortalwrt` | `openwrt-25.12` | `honk,docker_deps,istore,athena_btf_external` |

`BUILD_TARGET_SDK` 未配置时，容器构建默认使用 `immortalwrt/sdk:openwrt-25.12`。

`S20P-WIFI-YES` 的上游 `25.12` 分支为闭源厂商驱动路线：设备配置显式启用 `CONFIG_PACKAGE_kmod-mt_wifi=y`、`CONFIG_MTK_MT_WIFI=m`、`CONFIG_MTK_CHIP_MT7986=y`、`CONFIG_MTK_MT_WIFI_DRIVER_VERSION_7673=y`，并加载 `CONFIG_PACKAGE_kmod-mediatek_hnat=y`；开源 `mt76` 驱动在该配置中未启用。WiFi 固件版本固定为 `mt7986-fw-20260601`。本仓库对它的定制（新增插件、LAN、主机名、菜单汉化）见第 10 节。

`S20P-WIFI-OPEN` 走 `VIKINGYFY/immortalwrt` 的 `owrt` 分支（内核 6.18），**开源 mt76 驱动**，WiFi 由设备 `supergateway_s20p` 的 `DEVICE_PACKAGES` 默认带入，配置里不写显式驱动符号。插件片段与闭源版一致，仅驱动路线不同。

两套雅典娜配置均针对 IPQ60xx 平台且**只构建雅典娜(02) 单设备** `jdcloud_re-cs-02`：
- `jdcloud_ipq60xx_libwrt`：LiBwrt 25.12-nss 上游，启用 NSS 硬件加速（`nss` 片段）+ `honk`、`docker_deps`、`proxy`、`istore`。保留 NSS 固件 11.4 + ath11k NSS WiFi offload（参考 Wall-WRT 的 LibWrt 路线），同时由 `honk` 片段开启内核 eBPF 前置、`athena_btf_external` 片段提供 detached BTF；两者分处内核层与数据面，不冲突。
- `jdcloud_ipq60xx_immwrt_honk`：`laipeng668/immortalwrt` openwrt-25.12 上游（参考 Wall-WRT 已验证方案），保留 NSS 固件 12.5 但关闭 NSS WiFi offload、走普通 ath11k WiFi；测试内核 6.18 提供 eBPF 前置、detached BTF 包提供 CO-RE 数据面，配合 `honk` 片段编译 Honk + Doona 管理界面。构建时通过 `EXPECTED_KERNEL=6.18` 校验内核版本；目标平台 Makefile 由 `.config` 中 `CONFIG_TARGET_<board>=y` 推导（此配置为 `qualcommax`），`CONFIG_TESTING_KERNEL=y` 下校验读取该 Makefile 的 `KERNEL_TESTING_PATCHVER`（6.18），而非稳定版 `KERNEL_PATCHVER`（6.12）。测试内核持续更新会引入上游 `config-6.18` 尚未收录的 Kconfig 符号，故构建期在 `include/kernel-defaults.mk` 的 `Kernel/Configure/Default` 注入一次非交互 `make olddefconfig`（`fix_kernel_noninteractive_config()`），避免 `target/linux/compile` 的 `syncconfig` 弹出交互式问答并在 CI 非交互环境下失败。

构建时会按顺序组合配置：

1. 设备专用 `.config`
2. `compile_base.config`
3. `wrt_core/deconfig/fragments/<name>.config` 中的有效配置片段

默认片段由 `compilecfg/*.ini` 的 `CONFIG_FRAGMENTS` 指定：

- iStore 商店及其依赖在公共配置中，不随主题切换；不选主题片段时也会安装。
- `istore` 选择 Argon 主主题和完整的 QuickStart 首页。现有构建配置默认保留此片段。
- `vantage` 选择 Vantage 主主题与仪表盘，配套仅包含网络向导和网口配置的 QuickStart。不安装 NetWiz 或完整 QuickStart。主题适配包含 Docker、管控、网络向导和 iStore 的图标，以及 iStore 的四个侧边栏子菜单和顶部标签。此片段需要支持 ucode 主题的 LuCI；本地编译还需 Node.js 22.12 或以上的 22.x 版本及 npm。
- 两套组合都带 Aurora 备用；两组都不选时使用 Bootstrap。
- `proxy` 选择代理相关软件包，是否默认包含以各设备的 `CONFIG_FRAGMENTS` 为准。
- `honk` 选择 honk、luci-app-honk、GeoIP/GeoSite 数据和 eBPF/BTF 依赖，并控制对应 custom_feed 源码同步与配置校验；**4 套配置均默认包含该片段**。内核前置包含 `BPF_EVENTS`、`CGROUP_BPF`、`XDP_SOCKETS` 等，由 `verify_honk_config()` 在 `make defconfig` 后逐项校验；BTF 允许「内核内建 `DEBUG_INFO_BTF`」或「detached `vmlinux-btf` 且内建 BTF 已关闭」两种模式。注意 OpenWrt 上游**不存在** `config KERNEL_BPF`（只有 `KERNEL_BPF_EVENTS` 等），Wall-WRT 的 `CONFIG_KERNEL_BPF` / `BPF_SYSCALL` / `BPF_JIT` / `NET_SCHED` / `NET_CLS_ACT` 都会被 defconfig 丢弃，因此本仓库不写入也不校验这些符号，否则会触发 "make defconfig dropped required Honk/eBPF settings" 而中断编译。可通过 `REMOVE_CONFIG_FRAGMENTS=honk` 移除。
- `athena_btf_external` 仅用于两套雅典娜且**必须排在 `honk` 之后**：上游 `KERNEL_SIZE := 6144k`，`honk` 的 `CONFIG_KERNEL_DEBUG_INFO_BTF=y` 会把 `.BTF` 编进 arm64 `Image`，gzip FIT 超过 6 MiB 导致 `uImage.itb is too big` 而中断 `target/linux/install`。该片段后置关闭 `CONFIG_KERNEL_DEBUG_INFO` / `CONFIG_KERNEL_DEBUG_INFO_BTF`，改用 custom_feed 的 `vmlinux-btf` 包提供 detached `/usr/lib/debug/boot/vmlinux`（Wall-WRT 方案），Honk 的 CO-RE eBPF 仍可加载。S20P 两套分区较大，继续用内核内建 BTF。
- `daed` 片段保留为可选项，选择 daed、luci-app-daede 和 eBPF/BTF 依赖，按需通过 `ADD_CONFIG_FRAGMENTS=daed` 使用。
- IPQ60xx / IPQ807x 设备默认额外包含 `nss`。
- 只有已显式选择 Dockerman 或明确适合运行 Docker 的设备默认包含 `docker_deps`，统一选择 `luci-app-dockerman`、`docker-compose` 及运行依赖，避免 NAND 空间紧张或无 USB 设备被默认加入 Docker 软件包。

`ADD_CONFIG_FRAGMENTS` 会在默认片段后追加，`REMOVE_CONFIG_FRAGMENTS` 会从最终片段中移除对应配置片段。移除只表示“不追加这个 fragment”，不会反向修改设备 `.config` 或 `compile_base.config` 中已经写明的配置。

Dockerman 源码更新和 Docker nftables 兼容补丁同样以最终生效的 `docker_deps` 片段为开关：包含该片段时执行，不包含时跳过。因此通过 `ADD_CONFIG_FRAGMENTS=docker_deps` 可以临时加入 Docker 软件包并启用补丁，通过 `REMOVE_CONFIG_FRAGMENTS=docker_deps` 可以不再追加 Docker 软件包并禁用补丁。单独调用 `wrt_core/update.sh` 时，Docker 更新和补丁默认关闭，由构建入口传入片段解析结果。

切换到 Vantage 时，同时追加 `vantage` 并移除 `istore`。要构建不含两套主题组合的固件，只移除当前默认的片段即可。iStore 商店和 Mini Disk Manager 仍随公共配置安装。

```bash
ADD_CONFIG_FRAGMENTS=vantage REMOVE_CONFIG_FRAGMENTS=istore ./build.sh S20P-WIFI-YES config_preview
```

云编译时把 `vantage` 填到 `add_fragments`、`istore` 填到 `remove_fragments`。要永久切换某个设备，在其 `.ini` 的 `CONFIG_FRAGMENTS` 将 `istore` 替换成 `vantage`，保留其他片段。

## 7. 三方插件

三方插件主要通过 feeds 机制加入，其中 small-package 源自：

```text
https://github.com/kenzok8/small-package.git
```

本仓库新增的 Wall-WRT 风格插件由 `wall_plugins` 片段控制（构建开关 `WALL_PLUGINS_ENABLED`），源码通过 `wrt_core/modules/custom_feed.sh` 的 `custom_feed_sources` 同步到 custom feed：

| 插件 | 配置项 | 源码仓库（分支 / 包路径） |
| --- | --- | --- |
| RE:HomeProxy | `luci-app-re-homeproxy` | `1andrevich/homeproxy-hiddify`（master，仓库根目录单包） |
| momo | 默认不编入；`momo` / `luci-app-momo` 两行已注释 | `nikkinikki-org/OpenWrt-momo`（main） |
| FullCombo Shark | `mihomo` + `luci-app-fchomo` | `fcshark-org/openwrt-fchomo`（master） |
| Nikki RS | `nikki-rs` + `luci-app-nikki-rs` | `CHKayanami/OpenWrt-nikki-rs`（main） |
| Honk | 由独立的 `honk` 片段负责 | `kenzok8/openwrt-honk` |
| Tailscale | `tailscale` + `luci-app-tailscale-community` | `Tokisaki-Galaxy/luci-app-tailscale-community`（master） |
| Cloudflared | `cloudflared` + `luci-app-cloudflared` | 上游源码内置 |
| AdGuardHome | `luci-app-adguardhome`（核心在 UI 内下载） | small-package |
| WireGuard | `kmod-wireguard` + `luci-proto-wireguard` + `wireguard-tools` | 源码内置 |

同时开启透明代理依赖：`dnsmasq-full`、`kmod-inet-diag`、`kmod-nft-tproxy`、`kmod-nfnetlink-queue`、`kmod-tun`、`v2ray-geoip`、`v2ray-geosite` 等（均写在 `wrt_core/deconfig/fragments/wall_plugins.config`）。

> momo 与 RE:HomeProxy 属同类透明代理，默认只编入 RE:HomeProxy。需要切换时打开 `wall_plugins.config` 中 momo 的两行 `CONFIG_PACKAGE_*=y`，并注释掉 RE:HomeProxy 对应行。Wall-WRT 对代理插件的 DNS / 启动健壮性补丁未移植（非编译必需，移植风险大于收益）。

> 构建期工具链适配：上游 `golang-values.mk` 的 `GO_DEFAULT_VERSION` 仍是 1.26，而 custom_feed 的新版本 Go 包已陆续要求 1.27（`axonhub` 的 `go.mod` 要求 `1.27.4`、`Xray-core 26.11.9` 要求 `1.27`），只写 `PKG_BUILD_DEPENDS:=golang/host` 会解析到 `go-1.26` 并报 "requires go >= 1.27 (running go 1.26.11)"。`wrt_core/modules/package_source_updates.sh` 的 `pin_custom_feed_golang_127()` 在 install feeds 前扫描整个 custom_feed，把所有仍依赖默认 `golang/host` 的 Go 包统一钉到上游自带的 `golang1.27/host`（幂等、上游默认升到 1.27 后自动停用）；`feeds/packages` 的上游包保持原样。

> 构建期固件包名适配：`wrt_core/modules/target_fixes.sh` 的 `update_ath11k_fw()` 会用 `VIKINGYFY/immortalwrt` main 的 Makefile 覆盖 `package/firmware/ath11k-firmware/Makefile`，该版本只提供 `ath11k-firmware-*-ddwrt` 包。上游 qualcommax 的 `ipq60xx/target.mk`、`ipq807x/target.mk` 与 `image/*.mk` 仍引用旧包名（如 `Device/jdcloud_re-cs-02` 的 `DEVICE_PACKAGES := ... ath11k-firmware-qcn9074`），旧名会进入 per-device rootfs 的 `apk add` 并报 "no such package: required by: world[...]"。`sync_ath11k_fw_package_names()` 从新 Makefile 自动推导 `*-ddwrt` 包名并同步全部 qualcommax 引用（幂等、保留排除语法前缀 `-`、不误改 `ipq5018-qcn6122` 等变体）；两套雅典娜 deconfig 的 `CONFIG_TARGET_DEVICE_PACKAGES_*` 与 `CONFIG_PACKAGE_*` 也统一使用 `-ddwrt` 包名。

相关增删和同步逻辑位于 `wrt_core/update.sh` 编排的 `wrt_core/modules/` 静态阶段。配置片段只选择 Kconfig，不负责 clone 仓库、修改 feeds 或安装 feeds。

## 8. 项目结构说明

- `build.sh`：主编译入口，负责设备选择、模式选择、配置组合、容器构建和固件收集。
- `firmware/`：完整构建后的固件输出目录，由脚本自动创建和刷新。
- `wrt_core/build_container.sh`：容器内构建入口。
- `wrt_core/update.sh`：源码更新、feeds 调整、软件包同步和补丁应用主流程。
- `wrt_core/pre_clone_action.sh`：GitHub Actions 预克隆辅助脚本。
- `wrt_core/ci/detect_upstream_changes.sh`：读取设备源码元数据、计算上游与配置指纹并生成自动构建矩阵。
- `wrt_core/compilecfg/`：设备构建元信息 `.ini`。
- `wrt_core/deconfig/`：设备和共享默认配置 `.config`。
- `wrt_core/deconfig/fragments/`：可组合配置片段。
- `wrt_core/modules/`：模块化脚本，包括仓库准备、网络重试、feeds/custom_feed、源码修正、LuCI 修正、服务修正、验证、Docker、CUPS 等静态职责模块。
- `wrt_core/patches/`：补丁、默认设置、Wi-Fi 初始化、NSS 诊断、PBR 规则和其他构建时注入文件。
- `.github/workflows/upstream_watch.yml`：定时检测 4 套保留配置（S20P 开源/闭源 + 两套雅典娜）的上游源码变更并自动发布。
- `.github/workflows/ci_maintenance.yml`：定期清理旧缓存、旧工作流记录和旧 Release。

## 9. OAF（应用过滤）功能使用说明

OAF（应用过滤）默认关闭。新版 OAF 使用 `fwx` 配置，首次开启流量统计时在路由器上执行：

```sh
/etc/init.d/appfilter start
uci set fwx.record.enable=1
uci commit fwx
/etc/init.d/appfilter enable
/etc/init.d/appfilter restart
```

第一条命令初始化缺失的配置。旧版如果没有 `/etc/config/fwx`，在 LuCI 的「启动项」启用 `appfilter`，再到应用过滤页面设置所需功能。

## 10. 龙物 S20P 定制说明

本节记录本仓库相对上游 `dqsq2e2/wrt_release` 的全部定制。`S20P-WIFI-YES` 的 `.ini` 默认片段为 `docker_deps,honk,istore,wall_plugins`。

### 10.1 默认网络、主机名与 WiFi 名称

| 项目 | 默认值 | 覆盖方式 | 实现位置 |
| --- | --- | --- | --- |
| LAN IP | `192.168.8.1` | 环境变量 `LAN_ADDR` | `build.sh` → `wrt_core/update.sh` → `wrt_core/modules/target_fixes.sh` 的 `update_default_lan_addr()` |
| 主机名 | `Wall-WRT` | 环境变量 `HOSTNAME_DEFAULT` | 同上，`update_default_hostname()` |
| 默认 WiFi SSID | 见下表 | 修改 `992_set-wifi-uci.sh` 顶部常量 | `wrt_core/patches/992_set-wifi-uci.sh`（uci-defaults）+ `update_default_wifi_ssid()`（闭源 mtwifi 构建期补丁） |

LAN 与主机名均在构建时修改源码树的 `package/base-files/files/bin/config_generate`（首次启动配置生成器），而不是运行时的 `/etc/config/system`——后者会被生成器在首次启动时覆盖回去。主机名替换兼容 `system.@system[-1]` 与 `system.@system[0]` 两种写法；定位不到时仅输出警告，不中断编译。

```bash
HOSTNAME_DEFAULT=MyRouter LAN_ADDR=192.168.8.1 ./build.sh S20P-WIFI-YES config_preview
```

**默认 SSID 命名**（4 套配置一致，雅典娜三频额外区分两个 5G 频段）：

| 频段 | S20P（闭源 / 开源） | 雅典娜（LiBwrt / ImmortalWrt） |
| --- | --- | --- |
| 2.4G | `XWall` | `XWall` |
| 5.2G（ch 36–64 / 100–144） | `XWall-5G` | `XWall-5G` |
| 5.8G（ch 149–165） | `XWall-5G` | `XWall-6E` |
| 6G（仅驱动兜底值） | `XWall-6E` | `XWall-6E` |

> 雅典娜 AX6600 的第三频是 5.8G 而非 6GHz 射频，`XWall-6E` 只是该频段的命名，不代表支持 WiFi 6E。

实现分两条链路，命名值保持一致：

- **其余 3 套（mac80211 / ath11k）**：`wrt_core/patches/992_set-wifi-uci.sh` 由 `fix_default_set()` 安装为 `992_set-wifi-uci.sh`。它按机型设置默认 SSID，并在 `uci commit wireless` 前用 `apply_xwall_ssid()` 遍历所有 `wifi-iface`，按 device 的 `band`/`channel` 统一刷新；`xwall_ssid()` 仅在 `jdcloud,re-cs-02` 下把 5.8G（ch 149+）映射为 `XWall-6E`。`clx,s20p` 与 `supergateway,s20p` 已加入 case。uci-defaults 只在首次启动执行一次，不会覆盖用户后续修改。
- **闭源 mtwifi（`S20P-WIFI-YES`）**：`/etc/config/wireless` 由 `mtwifi.uc` 在 hotplug 阶段生成，晚于 uci-defaults，运行时修改会被覆盖。因此 `update_default_wifi_ssid()` 在构建期 patch `package/mtk/applications/mtwifi-cfg-ucode/files/lib/wifi/mtwifi.uc` 的 `get_band_defaults()`，并兜底 patch `wifi-profile/files/mt7986/*.dat` 的 `SSID1=`（converter 会用 uci 值覆盖 dat）。该函数由 `wrt_core/update.sh` 的 `stage_pre_install_source_fixes()` 调用；无 mtwifi 源码树的 3 套会静默跳过。

### 10.2 菜单汉化

`wrt_core/modules/luci_fixes.sh` 的 `update_menu_location()` 对 custom feed、`feeds/luci`、iStore 三处源码树做文案替换：**Docker → 容器**、**iStore → 商城**。

### 10.3 新增插件

见 [第 7 节](#7-三方插件)。插件源码同步、Kconfig 选择和目录校验由构建开关 `WALL_PLUGINS_ENABLED` 统一控制，该开关由 `wall_plugins` 片段触发；开启时 `custom_feed.sh` 追加 5 个新源码仓库，`verify.sh` 追加对应包目录校验。

### 10.4 云编译与发布

```bash
gh workflow run release_wrt.yml --repo fuofox/s20-firmware --field model=S20P-WIFI-YES
```

> 当前环境的 HTTP 代理会中断 `github.com` 的 git 连接，执行前需让 `no_proxy` / `NO_PROXY` 包含 `github.com,api.github.com,objects.githubusercontent.com,uploads.github.com`。
