# SDK 边界、来源与发布范围

本工程使用两套内核工作流。当前主线是 Hi3798MV200 / Linux 6.12，旧 MV100 / 4.4
配置保留兼容。

## MV200 / Linux 6.12

统一构建（`build.sh`）委托同级工作区，使用并排的
`HiSTBLinuxV100R005C00SPC060-6.12` SDK。SDK 源码位于独立仓库，不通过本仓库的
Git 子模块获取，构建也不初始化它。MV100 仍为 4.4。

SDK 负责 `histb-common-v1` 内核、DTB、模块、固件、fastboot、bootargs 与 p7
`deviceinfo.img`，并将它们作为一个配套包产生和校验。设备树预留 MMZ，因此 6.12
bootargs 不需要 `mmz=`。EmuELEC 在组装 `/kmod` 前检查匹配的日期版本与模块
vermagic，不再单独构建内核，也不维护另一套 6.12 bootargs 模板。

EmuELEC 仍用 SDK extfs 工具组装 BusyBox rootfs，并保持 rootfs 容量与 eMMC 分区
描述一致。SDK 镜像打包器消费审计后的 rootfs 和公共平台产物，并向 rootfs 注入
`histb-resize-root`、`histb-system-switch` 和两份 64 KiB bootargs 镜像；ROM 归档
只加入单独的 USB/TF 整盘镜像。不要在仓库中提交构建输出、厂商二进制或设备备份。

## 旧 4.4 工作流（兼容）

旧流程将 SDK 作为 Git 子模块固定在 `WORKSPACE.lock` / `.gitmodules`（SPC050
上游仓库），由子模块检出。其文件不进入本仓库 Git 对象库，也不按 0BSD 重新授权。

该 SDK 检出是构建所需的完整上游树，包含厂商交叉工具链、内核/BSP、Mali 用户态
输入、宿主工具和示例。干净检出不包含生成的 `out/`、rootfs、镜像、缓存、日志或
设备备份；这些都在本地构建并保持忽略。

上游 SDK 包含安全敏感的示例区域和厂商工具（CA/OTP/HDCP/DRM 配置样例、示例
证书/密钥、Windows 刷机工具）。EmuELEC 构建不使用这些示例。不要把示例材料替换为
生产凭据，不要提交生成的密钥，也不要发布设备唯一数据。重新分发 SDK 或任何厂商
二进制前请核对 SDK 自身条款。

旧 4.4 流程会修改 SDK 集成文件：`cfg.mak` 由固定板级配置重新生成（含目标 rootfs
容量，MV100 为 p9 / 6846 MiB、MV200 为 p8 / 512 MiB，位于 4 MiB p7 deviceinfo
之后），`rootbox.mak` 接受目标自有补丁以组合 EmuELEC overlay（MV100：
`port/patches/SDK-rootbox-HiSTB.patch` 对应 SPC050 树；MV200：
`port/sdk-configs/hi3798mv200/SDK-rootbox-HiSTB.patch` 对应 SPC060-2 树，其
`rootbox.mak` 多一个 `CFG_HI_ROOTFS_STRIP` 区块）。bootstrap 先校验精确 SDK
提交与配置 SHA-256，集成步骤在修改 SDK 树前校验每个安装配置和补丁的 SHA-256。
构建脚本只创建普通文件，不访问或写入设备。
