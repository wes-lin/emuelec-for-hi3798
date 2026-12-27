# 构建 EmuELEC

## MV200 / Linux 6.12

完整构建由同级工作区调度。在本仓库运行：

```sh
bash build.sh --plan
bash build.sh -j 4 --outputs partitions disk
bash build.sh --reuse-sdk --reuse-emuelec --outputs partitions disk
```

`--reuse-emuelec` 只跳过应用编译，rootfs 仍重新组装并审计。改动程序后应正常编译。
统一配置和依赖图见 [工作区构建](https://github.com/wes-lin/histb-workspace/blob/main/docs/build.md)。SDK 必须是工作区注册的
6.12 移植树；此入口不会使用旧 bootstrap 替换它。

6.12 构建会在 EmulationStation 源树上调用 `port/components/patch-es-system-switch.py`
加入动态系统切换菜单项（选择持久生效，直到下一次切换），并把公共 SDK 的
`/usr/sbin/histb-system-switch` 与
`/etc/histb-bootargs-auto.bin`、`/etc/histb-bootargs-force-emmc.bin` 注入 rootfs
（由 SDK 公共打包器完成）；`port/build-all.sh` 运行 `test-es-system-switch.py`
校验补丁与中英文文案。

## 宿主依赖

以下为 Ubuntu/WSL 构建依赖；ARM64 QEMU binfmt 必须可用：

```sh
sudo apt update
sudo apt install -y \
  build-essential git patch make ninja-build cmake pkg-config \
  python3 perl libparse-yapp-perl gawk bison flex gettext texinfo autoconf automake libtool \
  rsync file bc curl wget libncurses-dev \
  tar gzip bzip2 xz-utils unzip e2fsprogs zlib1g-dev libssl-dev openssl \
  libc6-i386 lib32z1 dosfstools qemu-user qemu-user-binfmt
```

构建数据放在 Linux ext4 文件系统。旧 SDK 工具依赖 32 位兼容库；
Samba 的额外说明见 [SAMBA.md](SAMBA.md)。

## 所有权与组件

- SDK 生产公共日期版本内核、模块、固件、DTB、fastboot 和 bootargs。
- 工作区 `packages/runtime` 生产公共 SDL2/ALSA 开发与运行库。
- SDLPAL、reVC、NFS3 在独立仓库维护引擎、依赖和补丁，独立构建并部署到设备，不进入 EmuELEC 镜像；EmuELEC 提供公共 Ports dispatcher 与系统运行能力。
- `port/build-all.sh` 编译 ES、RetroArch、核心、PPSSPP、网络服务，组装 BusyBox rootfs。
- `port/checks/` 和 `port/tests/` 检查 ABI、动态依赖、前端参数、配置与镜像内容。

组件导航见 [port/README.md](../port/README.md)。组件脚本依赖工作区设置的
目标、SDK 和工作目录；优先通过统一入口运行。

## 产物与容量

工作区 `artifacts/images/emuelec/` 包含：

- `partitions/`：eMMC 分区刷机包及 XML；
- `emuelec-mv200.img`：同一文件用于 USB 和 TF；
- `manifest.json`、`SHA256SUMS`：实际容量、内核版本和完整性记录。

MV200 / 6.12 初始 ext4 根文件系统为 768 MiB，保留原有主题资源及至少
64 MiB 空闲。eMMC p7 是 46 MiB 起 4 MiB 的 deviceinfo 分区，p8 根文件系统从
50 MiB 开始，启动参数让它延伸至设备末尾。
USB/TF 使用 p1 FAT32 `HISTBBOOT`、p2 ext4 `SYSTEM`，首次启动扩展根分区和文件系统。
仅有 `rootfs` 的输出是文件系统，不可作为整盘镜像使用。

`--emuelec-roms-tar /path/to/roms.tar.xz` 仅给 USB/TF 镜像注入 ROM；`none` 禁用。
eMMC 分区包不带该 ROM 归档。TF 应用目录包与可启动整盘镜像是不同输出，见
[TF-CARD.md](TF-CARD.md)。

## 4.4 兼容入口

MV100 / 4.4 及历史 MV200 / 4.4 仍使用 `easy-build.sh`、`build-flash-image.sh`
和旧源码锁。它们与 6.12 的公共内核、模块及分区产物不能混用。
目标与 SDK 边界见 [SDK-SCOPE.md](SDK-SCOPE.md)；命令参数以各入口 `--help` 为准。
