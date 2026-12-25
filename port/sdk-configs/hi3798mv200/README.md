# Hi3798MV200 目标自有 SDK 配置（旧 4.4 流程）

> 当前 6.12 主线不使用本目录：平台配置、bootargs 和分区表来自同级
> `HiSTBLinuxV100R005C00SPC060-6.12` SDK 的公共包。以下说明仅适用于保留的
> MV200 / 4.4 流程。

上游 HiSTBLinuxV100R005C00SPC060 树为 `hi3798mv2dmo_hi3798mv200_cfg.mak`
提供的是 32 位 / 384 MiB 默认配置。本移植目标使用已验证的 64 位八分区布局，
因此 `port/prepare-sdk-integration.sh` 在 `make` 前把本目录文件安装到固定 SDK 树：

| 文件 | 安装为 | 用途 |
| --- | --- | --- |
| `hi3798mv2dmo_hi3798mv200_64bit_cfg.mak` | `sdk/cfg.mak` | 64 位 AArch64 用户态、仅 eMMC、512 MiB rootfs |
| `emmc_partitions.xml` | `sdk/configs/hi3798mv200/prebuilts/emmc_partitions.xml` | 八分区，p7 deviceinfo（46 MiB + 4 MiB），rootfs 在 `p8`（50 MiB + 512 MiB） |
| `emmc_bootargs.txt` | `sdk/configs/hi3798mv200/prebuilts/emmc_bootargs.txt` | `root=/dev/mmcblk0p8`，`blkdevparts` 含 `4M(deviceinfo)` |
| `SDK-rootbox-HiSTB.patch` | 应用到 `sdk/rootbox.mak` | EmuELEC overlay 钩子；SPC060-2 多一个 `CFG_HI_ROOTFS_STRIP` 区块，SPC050 补丁不匹配 |

`emmc_bootargs.txt` 不设置 `ethaddr` 或 `ipaddr`；MAC 地址来自 p7 deviceinfo
分区（`histb-deviceinfo`）。不要提交设备 MAC 或站点 IP。

一项内核配置不是以文件形式提供，而是由 `prepare-sdk-integration.sh` 原地改写：
在 `source/kernel/linux-4.4.y.patch/arch/arm64/configs/hi3798mv200_defconfig`
与 `source/kernel/linux-4.4.y/arch/arm64/configs/hi3798mv200_defconfig` 中把
`CONFIG_USB_XHCI_PLATFORM`、`CONFIG_USB_EHCI_HCD_PLATFORM` 和
`CONFIG_USB_OHCI_HCD_PLATFORM` 从 `=m` 改为 `=y`，并断言结果。USB 启动路径从
U 盘挂载 rootfs，这些 host 驱动不能是模块——`.ko` 会位于内核正试图挂载的文件
系统上，启动停在 `VFS: Unable to mount root fs`。

SHA-256 值位于 `port/env.sh`（`HISTB_SDK_TARGET_CONFIG_*`、`HISTB_SDK_EMMC_*`
和 `HISTB_SDK_ROOTBOX_PATCH_*`），每次构建重新校验。有意修改后请用 `sha256sum`
重新计算。
