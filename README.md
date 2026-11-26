# 在 Hi3798MV100 / Hi3798MV200 盒子上运行 EmuELEC

6.12 完整系统统一入口：在项目根目录执行 `bash build.sh`，先用 `bash build.sh --plan` 查看顺序。
公共 SDK 自动作为依赖构建；`--reuse-sdk --reuse-emuelec` 可复用已有编译产物并重新组装镜像。
详见 [SDK 统一构建](../HiSTBLinuxV100R005C00SPC060-6.12/docs/build.md)。下面的旧入口及默认 4.4/MV100 说明不用于此统一构建。

这个项目把 EmuELEC 游戏前端移植到使用海思 Hi3798MV100 / Hi3798MV200 芯片的
机顶盒。默认目标是通过实机验证的华为 EC6108V9C / Hi3798MV100；Hi3798MV200
使用独立的 64 位目标配置。它适合愿意折腾旧盒子的玩家，也保留了开发者继续修改
模拟器、系统和固件所需的完整构建入口。

当前 MV200 / 6.12 的镜像输出统一为 `artifacts/images/emuelec/partitions/`
分区刷机包和一份 `artifacts/images/emuelec/emuelec-mv200.img`。同一 `.img` 用于
USB 或 TF 整盘，文件名不再区分介质；内核版本为 SDK 统一的
`6.12.0-YYYYMMDD`。详见 [公共镜像入口](port/README.md)。下文旧 `usb-boot/`
文件名仅适用于历史 4.4 流程。

**ROM 只进 USB/TF 整盘镜像，eMMC 包不含 ROM。** 生成 `emuelec-mv200.img` 时，
`EMUELEC_ROMS_TAR`（默认取工作区根目录的 `roms.tar.gz`）会把 `roms/<平台>/...`
写进该镜像 p2 的 `/storage/roms`，并把 p2 扩到装得下的尺寸；`OUTPUTS` 不含 `disk`
（例如只做 eMMC 的 `OUTPUTS=partitions`）时完全不读取 ROM 归档。`EMUELEC_ROMS_TAR=none`
可强制生成无 ROM 的整盘镜像。详见
[SDK 文档的「USB/TF 镜像内置 ROM」](../HiSTBLinuxV100R005C00SPC060-6.12/docs/build.md#usbtf-镜像内置-rom)。

先说最重要的几件事：

- **支持的盒子**：默认目标仍是已经实机验证的 EC6108V9C / Hi3798MV100、
  1 GiB 内存、九分区布局。另提供 `HISTB_TARGET=mv200` 目标配置，按
  HiSTBLinuxV100R005C00SPC060-4.4 适配 Hi3798MV200（64 位 AArch64、七分区、
  p7 rootfs、512 MiB）；该目标尚未完成真机验收，其他芯片或分区布局不能
  直接套用。
- **最后能生成什么**：一个可构建进 rootfs 分区（MV100 为 p9，MV200 为 p7）
  的 EmuELEC `rootfs` 分区镜像、应用发布包、构建日志和校验文件。仓库本身
  不提供可盲刷任意盒子的完整固件。
- **普通玩家能做什么**：在电视上用 EmulationStation 浏览游戏，通过
  RetroArch 和 12 个已移植核心运行自己合法持有的游戏；游戏、BIOS 和经过
  校验的核心可以放在 TF 卡上。
- **大约需要多少资源**：最低预留 40 GiB，建议 50 GiB 以上；普通电脑完整
  构建大约 1–3 小时，首次下载速度和 CPU/磁盘性能会明显影响时间。
- **仓库不提供什么**：商业 ROM、版权不明的主机 BIOS、本机专用的 p1–p8
  分区数据、设备备份、HiBurn 工具、测试机密码或完整刷机包。

如果你第一次接触这些名词，不必先学会它们。按下一节构建即可，遇到术语再看
[名词解释](#名词解释)。

**第一次编译、不知道从哪里开始，或者编译报错？** 请看
[从零开始编译（详细操作手册）](docs/BUILD.md)：从安装 WSL2/Ubuntu、配置代理
到常见错误对照表都有逐步说明。

需要从源码一键得到官方 HiBurn 可写入的 rootfs 分区镜像时，在 Linux ext4
工作区运行：

```bash
./build-flash-image.sh
```

脚本会完成固定源码准备、完整构建、ABI/依赖/文件系统/发布内容审计，并把
最终 `.img`、SHA-256 和写入边界放到 `artifacts/flash/`，同时生成可复制的
`artifacts/tf-card/`。该文件只用于合格设备的 **rootfs 分区单独写入**
（MV100 为 p9，MV200 为 p7），不是整盘镜像，也不能写入其他分区、分区表、
boot0、boot1 或 RPMB。

默认目标不变。为 Hi3798MV200 构建时显式选择目标：

```bash
HISTB_TARGET=mv200 ./build-flash-image.sh
```

如果本机已有解压好的 SPC060-2 参考 SDK，也可以直接复用。注意 SDK 树必须位于
`HISTB_WORK_ROOT` 之内（`port/env.sh` 会拒绝工作根之外的路径），例如：

```bash
HISTB_TARGET=mv200 \
HISTB_WORK_ROOT="$HOME/histb" \
HISTB_SDK_ROOT="$HOME/histb/HiSTBLinuxV100R005C00SPC060-4.4" \
./build-flash-image.sh
```

脚本只校验板级配置的 SHA-256，然后原样使用该树，不会修改或搬动 SDK。
`artifacts/`、`build/`、`cache/`、`host-tools/` 也在 `HISTB_WORK_ROOT` 下；
不设置时默认都在仓库内。细节见
[docs/BUILD.md 7.3.1](docs/BUILD.md#731-选择目标mv100-还是-mv200)。

## 第一层：普通玩家

### 已经有别人为你的同型号盒子制作好的合格镜像

1. 确认镜像明确写着适用于你的型号和分区布局：MV100 为
   **EC6108V9C / Hi3798MV100、九分区**；MV200 为 **Hi3798MV200、七分区**
   （rootfs 在 p7）。
2. 保存盒子原有分区的可恢复备份。
3. 不要把本仓库生成的分区镜像当作整盘镜像，也不要猜测写入地址。
4. 把 TF 卡目录复制到卡根目录，再按
   [TF 卡使用说明](docs/TF-CARD.md) 添加自己合法持有的游戏和 BIOS。
   注意核心与目标 ABI 绑定：仓库内提交的 `tf-card/EmuELEC` 是 **MV100（32 位
   ARM）** 快照；**MV200 请使用自己构建生成的 `artifacts/tf-card/EmuELEC`**
   （AArch64），不能混用 32 位核心。

本仓库故意不包含通用“一键刷机”。p1–p8 中有启动、内核、恢复和板级数据，
它们必须来自用户自己合法持有、同型号同布局并校验过的备份。

### TF 卡目录

推荐把卡标记为 `EMUELEC`，并使用下面的结构：

```text
EmuELEC/
├── roms/
│   ├── nes/
│   ├── snes/
│   ├── gb/
│   ├── gba/
│   ├── megadrive/
│   ├── pce/
│   ├── psx/
│   ├── dreamcast/
│   ├── arcade/
│   ├── fbneo/
│   ├── mame/
│   ├── pgm/
│   ├── pgm2/
│   ├── flash/
│   ├── nesh/
│   └── famicom/
├── bios/
├── cores/
│   └── cores.sha256
├── config/
│   ├── gamecontrollerdb.txt
│   └── gamecontrollerdb.sha256
└── licenses/
```

系统不会格式化卡，也不会修改分区表。它优先按配置的 UUID 或标签找到卡；未
配置时，只接受内核明确识别为外置 SD 的唯一分区，绝不会把内置 eMMC 当作
TF 卡。卡不存在或损坏时，盒子仍能使用 rootfs 内置的前端、核心和手柄数据库
正常启动；仓库本身不承诺附带任何游戏。

ext4 卡上的兼容核心可以在 SHA-256、目标 ABI 和目标机动态加载检查通过后
直接加载。FAT32/exFAT 卡使用 `noexec` 挂载，核心会复制到内置的内容寻址缓存
后再加载；日志会明确写 `direct-tf`、`tf-cache` 或 `builtin`，不会把缓存加载
说成直接从 TF 执行。完整规则、拔卡保护和故障提示见
[docs/TF-CARD.md](docs/TF-CARD.md)。

## 第二层：想自己编译

### Linux：整段复制

下面以 Ubuntu/Debian 为例。仓库必须放在 Linux 的 ext4 文件系统中。每一步的
详细解释、代理设置和排错见 [docs/BUILD.md](docs/BUILD.md)。

```bash
sudo apt update
sudo apt install -y \
  build-essential git patch make ninja-build cmake pkg-config \
  python3 perl gawk bison flex gettext texinfo autoconf automake libtool \
  rsync file bc curl wget libncurses-dev \
  tar gzip bzip2 xz-utils unzip e2fsprogs zlib1g-dev libssl-dev openssl \
  libc6-i386 lib32z1

cd ~
git clone --recurse-submodules --shallow-submodules \
  https://github.com/ghkjgod/emuelec-for-hi3798mv100.git
cd emuelec-for-hi3798mv100
./easy-build.sh
```

`easy-build.sh` 会先检查依赖、文件系统、剩余空间、锁定文件和仓库完整性，再
准备固定版本的 SDK/EmuELEC、校验下载缓存并执行完整构建。检查失败时会同时
告诉你失败原因和下一条该运行的命令。

目标由 `HISTB_TARGET` 选择：`mv100`（默认，32 位 ARMv7 softfp）或
`mv200`（64 位 AArch64）。例如 `HISTB_TARGET=mv200 ./easy-build.sh`。

只检查电脑而不下载或构建：

```bash
./easy-build.sh --check
```

只准备源码，暂不开始长时间构建：

```bash
./easy-build.sh --setup-only
```

### Windows：打开 WSL 的 Ubuntu 终端，然后粘贴

先从 Microsoft Store 安装 Ubuntu/WSL2。打开开始菜单里的 **Ubuntu**，不要
在 PowerShell 或 CMD 中运行下面命令，也不要把仓库放进 `/mnt/c`、`/mnt/d`
或 `/mnt/e`。

```bash
sudo apt update
sudo apt install -y \
  build-essential git patch make ninja-build cmake pkg-config \
  python3 perl gawk bison flex gettext texinfo autoconf automake libtool \
  rsync file bc curl wget libncurses-dev \
  tar gzip bzip2 xz-utils unzip e2fsprogs zlib1g-dev libssl-dev openssl \
  libc6-i386 lib32z1

cd ~
git clone --recurse-submodules --shallow-submodules \
  https://github.com/ghkjgod/emuelec-for-hi3798mv100.git
cd emuelec-for-hi3798mv100
./easy-build.sh
```

`cd ~` 会进入 WSL 自己的 Linux 磁盘，脚本会确认它确实是 ext4。SDK 包含只差
大小写的文件、Unix 权限和软链接，Windows 的普通 NTFS 目录无法可靠保存它们。

### 不能使用 Git 时：Download ZIP

GitHub 页面上的 **Code → Download ZIP** 不包含两个子模块。把 ZIP 完整解压到
ext4 后运行 `./easy-build.sh`；引导脚本会根据 `WORKSPACE.lock` 自动克隆固定
版本。ZIP 是备用方式，首选仍是 `git clone --recurse-submodules`，因为更容易
检查源码身份和更新。

MV200 另集成独立 PPSSPP v1.13.2，支持内部与 TF 卡 PSP 游戏。配置、存档及构建说明见 [docs/PSP.md](docs/PSP.md)。

MV200 还集成 Lightspark 播放器运行 Flash（`.swf`）游戏，游戏放在
`roms/flash`。MV200 的 Mali-450 只有 OpenGL ES 2.0，Ruffle 所需的 GLES 3.0
不可用，所以这里用的是 Lightspark 的 GLES2 后端。注意 Flash 内容依赖鼠标与
键盘，当前**不支持手柄**。详见 [docs/FLASH.md](docs/FLASH.md)。

### 核心构建与 TF 成品目录

首次构建直接运行 `./easy-build.sh` 或 `./build-flash-image.sh`。完整流程会从
`SOURCES.lock` 下载并校验固定源码，并使用所选目标的 BSP 工具链重新构建
MV100 的 11 个基础核心与 MV200 的 12 个核心：MV100 为 32 位 ARMv7 EABI5 softfp，MV200 为 AArch64 LP64；
不会把 S905 镜像中的不兼容核心混入。SNES 只构建 Snes9x 2010，不构建
Snes9x 2005；NDS 使用 melonDS（`melonds_libretro.so`），Dreamcast 使用
Flycast（`flycast_naomi_libretro.so`，走 GLES2 渲染，不依赖 Vulkan）。
MV200 下 gpsp 与 pcsx_rearmed 的 64 位后端需要把 `lr` 汇编别名改写为 `x30`
（binutils 2.25 的限制），对应补丁位于 `port/patches/`，构建时自动应用；
MV200 的 12 个核心均已实测可在 MV200 下编译并通过 ABI 检查。

mGBA 在 MV200 上另有一个音频修复：GBA 音频硬件会在运行时改变采样率，
上游 libretro 层每次都通知前端，RetroArch 会因此重开 ALSA 并在本板卡上失败，
导致核心永久静音。`port/patches/mGBA-Fixed-Sample-Rate-HiSTB.patch` 把上报
采样率固定为 32768 Hz 并在核心内部重采样，构建时以 `--fuzz=0` 应用，源码或
补丁一旦漂移即构建失败。详见 `docs/BUILD.md` 第 7.3.4 节。

已经成功完成过一次完整 SDK 构建后，可以只重建核心和 TF 包：

```bash
HISTB_JOBS=4 ./emuelec/tools/histb/components/build-libretro-cores.sh
./emuelec/tools/histb/stage-runtime.sh
./emuelec/tools/histb/packaging/package-tf-card.sh
```

每个核心在进入包前都必须通过目标 ABI（MV100：32 位 ARM、EABI5、softfp；MV200：
AArch64 LP64）、GLIBC 版本、动态依赖和 libretro 入口符号检查。构建生成的可复制
目录是 `artifacts/tf-card/`；仓库
还提交了一份同结构的已验证快照 `tf-card/`。二者都只含核心、校验清单、手柄
数据库和许可证，不含 BIOS 或 ROM。复制 `EmuELEC` 文件夹到卡根目录，再补充
自己合法持有的 `EmuELEC/bios/` 与 `EmuELEC/roms/` 即可。

### 构建成功后去哪里找

| 内容                            | 路径                                                                                                                                                                                                                        |
| ------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| sparse rootfs（按目标）         | `sdk/out/<soc>/<board>/image/emmc_image/rootfs_<大小>M.ext4`：MV100 为 `sdk/out/hi3798mv100/hi3798mdmo1g/image/emmc_image/rootfs_6846M.ext4`，MV200 为 `sdk/out/hi3798mv200/hi3798mv2dmo/image/emmc_image/rootfs_512M.ext4` |
| HiBurn 用带版本 rootfs 镜像     | `artifacts/flash/*-<分区>-rootfs.img`（MV100 为 `*-p9-rootfs.img`，MV200 为 `*-p7-rootfs.img`）                                                                                                                             |
| 可直接复制到 TF 的核心/手柄资源 | `artifacts/tf-card/`                                                                                                                                                                                                        |
| MV200 USB 启动盘                | `artifacts/usb-boot/*-usb.img`、`.sha256`、`fastboot.bin`、`bootargs.bin` 和 `README.txt`（仅 MV200；镜像名形如 `*-p7-usb-usb.img`）                                                                                        |
| 应用发布包、哈希和审计          | `artifacts/`                                                                                                                                                                                                                |
| 完整构建日志                    | `logs/histb-emuelec-build-all.log`                                                                                                                                                                                          |
| 下载缓存                        | `cache/sources/`                                                                                                                                                                                                            |

该 `rootfs_<大小>M.ext4` 是 Android sparse 格式的 **单个 rootfs 分区镜像**
（MV100：p9；MV200：p7），不是整盘 ROM。构建成功只证明源码和镜像门禁
通过，不等于你的盒子已经完成真机验收。

### USB 启动（仅 MV200）

MV200 的 `fastboot.bin` 已启用 hush 解析器，启动时会自动探测 U 盘：

```text
usb start
if fatload usb 0:1 0x1FFFFC0 HIKERNEL.BIN; then
    使用 U 盘内核，root=/dev/sda2
fi
回退：mmc read 0 0x1FFFFC0 0x7000 0x10000; bootm 0x1FFFFC0  （eMMC，root=/dev/mmcblk0p7）
```

完整构建会生成 `artifacts/usb-boot/`：可写入 U 盘的 MBR 镜像（p1 FAT32 存放
`HIKERNEL.BIN`，p2 ext4 为 rootfs）、`.sha256`、同版本的 `fastboot.bin` /
`bootargs.bin` 和 `README.txt`。**插 U 盘开机就用 U 盘 rootfs，拔掉开机就回
eMMC，不需要任何切换工具。**

内核侧还有一个前提：`hi3798mv200_defconfig` 里的 `CONFIG_USB_XHCI_PLATFORM`、
`CONFIG_USB_EHCI_HCD_PLATFORM`、`CONFIG_USB_OHCI_HCD_PLATFORM` 必须是 `=y`（内建）。
如果留成 `=m`，`.ko` 就躺在 U 盘的 rootfs 里，而内核正是要挂这个 rootfs 才能加载
模块——于是卡在 `VFS: Unable to mount root fs`。`prepare-sdk-integration.sh` 会
自动把两份 defconfig 副本改成内建并校验，正常构建不需要手工处理。

首次使用需让盒子运行新的 bootloader（厂版没有 hush，无法在启动时探测 U 盘）。
在盒子上执行：

```bash
dd if=fastboot.bin of=/dev/mmcblk0 bs=512 conv=fsync
dd if=bootargs.bin of=/dev/mmcblk0p2 bs=512 conv=fsync
sync
```

也可以用 HiTool 把 `fastboot.bin` 写到 0 偏移、`bootargs.bin` 写到 bootargs
分区。然后写 U 盘（确认 `/dev/sdX` 是 U 盘，不是系统盘）：

```bash
sudo dd if=artifacts/usb-boot/*-usb.img of=/dev/sdX bs=4M conv=fsync
```

U 盘启动后如果只有日志、没有 UI，先跑
`HISTB_STORAGE_ROOT=/storage /usr/bin/histb-storage-guard --require-marker`。
MV200 的 rootfs 身份文件必须同时记录 `root_device=mmcblk0p7` 和
`usb_root_device=sda2`（`prepare-sdk-integration.sh` 自动生成）；缺后者时
`S95emuelec` 会以 “/storage failed the authenticated p9 guard” 跳过前台。

完整步骤、HiTool 方式和串口验证见
[docs/BUILD.md 8.3](docs/BUILD.md#83-usb-启动盘仅-mv200)。

## 第三层：开发者

### 固定源码

| 组成               | 固定提交                                   | 说明                                  |
| ------------------ | ------------------------------------------ | ------------------------------------- |
| HiSTBLinux SDK/BSP | `fd20f78ab02934e71474dbb1d933c6ec911b01c9` | `sdk/` 子模块                         |
| EmuELEC            | `65b3db37ebdca93d543b7e7b3d5df4a2c9ceee79` | `emuelec/` 子模块                     |
| 本移植             | 当前仓库 `port/`                           | 原创胶水为 0BSD；衍生补丁保留上游许可 |

精确 URL、commit 和板级配置哈希在 `WORKSPACE.lock`，29 个第三方源码归档的
URL/SHA-256 在 `SOURCES.lock`。`bootstrap-workspace.sh` 把 `port/` 同步为
`emuelec/tools/histb/` 的受管副本，普通用户无需手工复制或猜 SDK 版本。

### 目录

```text
emuelec-for-hi3798mv100/
├── easy-build.sh        # 玩家入口
├── build-flash-image.sh # 一键生成经审计的 rootfs 分区烧录镜像（p9/p7）
├── tf-card/             # 已验证 TF 成品树；明确不含 BIOS/ROM
├── sdk/                 # 固定 HiSTBLinux SDK 子模块
├── emuelec/             # 固定 EmuELEC 子模块
├── port/                # 移植源码、补丁、目标脚本和测试
├── scripts/             # bootstrap、下载和完整构建
├── docs/                # 编译手册、TF 卡、SDK 和边界说明
├── WORKSPACE.lock
├── SOURCES.lock
├── artifacts/           # 构建生成，Git 忽略
├── build/               # 构建中间目录，Git 忽略
├── cache/sources/       # 固定下载缓存，Git 忽略
└── logs/                # 构建日志，Git 忽略
```

### 构建过程和目标平台

移植层脚本已按组件构建、SDK 集成、镜像工具、封装和校验分目录，具体入口见
[port/README.md](port/README.md)。`port/` 顶层只保留环境与流程调度脚本。

完整入口先构建厂商 SDK，再执行移植层 19 个阶段：SDK 集成、内核镜像、
bootargs、内核模块暂存、Dropbear、wpa_supplicant/wpa_cli、alsa-lib（仅当厂商树
缺少 64 位 libasound）、GLES2、GLES1、SDL2、RetroArch、12 个核心、
EmulationStation、运行时暂存与 TF 成品打包、rootbox 合成、rootfs ext4、
镜像规范化，以及 ABI/依赖/发布内容审计；MV200 还会额外编译 Lightspark（Flash）、
PPSSPP 并生成 USB 启动盘镜像。任一阶段失败都会停止，不会把半成品报告为成功。

MV100 目标是 ARMv7 EABI5 softfp、Cortex-A7、VFPv3-D16，动态加载器为
`/lib/ld-linux.so.3`；MV200 目标是 AArch64 LP64、ARMv8-A，动态加载器为
`/lib/ld-linux-aarch64.so.1`，厂商库位于 `/usr/lib64`。两者都使用厂商
Mali-450 fbdev EGL/GLES，不是 X11、Wayland、DRM 或 Mesa；声音走
ALSA → HDMI。

MV200 还可以在内核系列之间切换（MV100 只有 4.4）：

```bash
export HISTB_TARGET=mv200
export HISTB_KERNEL_SERIES=6.12          # 默认 4.4，保持历史行为
export HISTB_WORK_ROOT="$HOME/histb"
export HISTB_SDK_ROOT="$HISTB_WORK_ROOT/HiSTBLinuxV100R005C00SPC060-6.12"
./easy-build.sh
```

选择 `6.12` 后，流水线委托 SDK 唯一平台构建入口，复制公共内核和同批模块，
校验整包及 vermagic，并重新生成不含 `mmz=`、按 USB → TF → eMMC 探测的
`bootargs.bin`，并让 rootfs 内的 `/kmod` 与 6.12 内核严格配对。细节见
`docs/BUILD.md` 7.3.2；切换内核系列后建议清掉旧的 `build/` 与 `artifacts/`。

已有完整 SDK 输出时可跳过最耗时的 SDK 重建，但仍会验证固定版本：

```bash
HISTB_SKIP_SDK_BUILD=1 ./scripts/build-workspace.sh
```

### 已移植核心

| 系统                        | 核心                           | 固定提交                                                                                | rc177 真机状态                                                                                            |
| --------------------------- | ------------------------------ | --------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------- |
| NES                         | FCEUmm                         | `236ccdfc911e84c60fea6b9d0699c2d440a8de14`                                              | 装载/ABI 与 S905 来源真实 ROM 运行 PASS                                                                   |
| SNES                        | Snes9x 2010                    | `7db129b1ecdccb38cb4d7184bcbed39beed79656`                                              | 唯一 SNES 核心；不构建 Snes9x 2005；装载/ABI 与 S905 来源真实 ROM 运行 PASS                               |
| GB/GBC                      | Gambatte                       | `d9d6cd06382d1ced30de34d56d3609452323dab1`                                              | 装载/ABI 与无 TF 内置回退 PASS；S905 参考镜像没有对应 ROM，游戏运行 NOT RUN                               |
| GBA                         | gpSP / mGBA                    | `8d268a6bb2cd799f8f2791ebb544a7ef550cfc6f` / `c65e8a3d4666b0ea68a01578232452f31b185332` | 两者装载/ABI 与无 TF 内置回退 PASS；S905 参考镜像没有对应 ROM，游戏运行 NOT RUN                           |
| Mega Drive / SMS / CD / 32X | PicoDrive                      | `733c711a477a642fd2006d5a7a581b2790ec36b4`                                              | 装载/ABI 与 S905 来源真实 ROM 运行 PASS                                                                   |
| PC Engine                   | Beetle PCE Fast                | `2f623abd033257b969370b73d9da982dcb0c3fdd`                                              | 装载/ABI 与无 TF 内置回退 PASS；S905 参考镜像没有对应 ROM，游戏运行 NOT RUN                               |
| PlayStation                 | PCSX-ReARMed                   | `ba61a4fdee1f789e8012f205f1b63826667644fa`                                              | 装载/ABI 与无 TF 内置回退 PASS；S905 参考镜像没有对应 ROM，游戏运行 NOT RUN                               |
| Dreamcast                   | Flycast                    | `4c293f306bc16a265c2d768af5d0cea138426054`                                              | 装载/ABI PASS（ELF64 AArch64、GLIBC_2.17，链接 Mali GLESv2，不依赖 Vulkan）；已测试上海牌局与斑鸠第一关；Evolution 2 开场通过，即时存档仍有稳定性限制 |
| Arcade                      | FinalBurn Neo / MAME 2003-Plus | `26f11fa9e43227a04953e20e8c7e4bf322cd53cb` / `21256d24120b04916c5197d95b757635ca880fd9` | 两者装载/ABI 与 S905 来源真实 ROM 运行 PASS；FBNeo 实际读取 S905 BIOS 树中的 NeoGeo BIOS                  |

2026-08-31 已通过各项目的官方 Git 仓库实时核对上述 11 个提交；它们当时均与
各自默认分支 `HEAD` 完全一致。构建仍按 `SOURCES.lock` 固定提交和归档哈希，
不会因为上游以后移动而悄悄改变输出。

上述结论只绑定 recipe
`c177549bce127f3200d3bc9e0ec8b1701d04023c32c240b3177bfaa9a1938eac`。
核心更新后必须重新做源码哈希、目标 ABI、依赖、rootfs、可复现构建和
真机画面/声音/输入/退出验证；没有对应测试 ROM 的平台不能从装载测试推断游戏兼容性。

### 内置主题与独立封面

镜像只内置 **Alekfull-NX** 主题（固定提交、归档名和 SHA-256 见
`port/env.sh` 的 `HISTB_THEME_*` 变量）。`es_systems.cfg` 把 arcade、fbneo、
mame 映射到三个不同的 `<theme>` 名，因此这三个系统各有独立封面，不再共用
MAME 图标。主题解包、540p/720p 资源裁剪和发布门禁由
`port/stage-runtime.sh`、`port/packaging/package-release.sh` 与
`port/checks/check-rootfs-image.sh` 共同完成；启动脚本会在只有一个内置主题时自动把
`ThemeSet` 写入 `es_settings.cfg`。细节见
[docs/BUILD.md 9.6](docs/BUILD.md#96-内置主题alekfull-nx-与独立系统封面)。

### 网络与开发登录

公开构建默认启用 `eth0` DHCP 和 Dropbear SSH，开发账号为
`root` / `emuelec`。这是公开密码，只能用于可信隔离网络；首次登录后运行
`passwd`，或在构建前提供自己的密码哈希/SSH 公钥：

```bash
export HISTB_ROOT_AUTHORIZED_KEYS_FILE="$HOME/.ssh/id_ed25519.pub"
export HISTB_ROOT_PASSWORD_HASH="$(openssl passwd -6)"
# 或锁定密码，只允许密钥：
export HISTB_ROOT_PASSWORD_HASH='!'
```

要关闭网络或 SSH，在盒子上的 `/etc/default/histb-network` 中设置
`HISTB_ENABLE_NETWORK=0`，或在 `/etc/default/histb-ssh` 中设置
`HISTB_ENABLE_SSH=0`。这两个是运行时配置，编译前 `export` 不起作用。

前端的 **EMUELEC SETTINGS → ENABLE SSH** 开关也会真正启停 Dropbear：它调用
`/usr/bin/histb-ssh enable|disable`，并把选择写入 `emuelec.conf` 的
`ee_ssh.enabled`，开机时由 `/etc/init.d/S82dropbear` 通过同一后端读取。板级
`HISTB_ENABLE_SSH=0` 优先级更高，此时开关被强制显示为关，且无法从前端打开。
开关状态反映真实端口状态；`histb-ssh status` 可手工查看。

`EMUELEC SETTINGS` 里只有确实实现的条目才会出现：`VIDEO MODE`（走 HiSTB 的
`/proc/msp/disp0`，改完会回读校验）、`AUDIO DEVICE`、`SHOW RETROARCH FPS` 和
`ENABLE SSH`。上游那些只写配置、没有后台实现的开关（启动视频、YouTube、
AdvanceMAME、RA SPLASH、蓝牙等）已移除，不会出现「改了没反应」的项。
细节见 [docs/BUILD.md 9.2.2](docs/BUILD.md#922-emuelec-settings-其余条目)。

#### WiFi（仅 MV200 / 6.12）

MV200 的 6.12 镜像内置 USB WiFi 支持，使用的是一颗 RTL8188FU
（USB ID `0bda:f179`）网卡：

| 组成     | 位置 / 说明                                                                                                     |
| -------- | --------------------------------------------------------------------------------------------------------------- |
| 内核     | `CONFIG_CFG80211=y`、`CONFIG_MAC80211=y`、`CONFIG_RTL8XXXU=m`；`rtl8xxxu.ko` 由 S90modules 从 `/kmod/load` 插入 |
| 固件     | `/lib/firmware/rtlwifi/rtl8188fufw.bin`                                                                         |
| 用户态   | `/usr/sbin/wpa_supplicant`、`/usr/sbin/wpa_cli`（静态链接 libnl3，只带 nl80211 后端）                           |
| 后端脚本 | `/emuelec/scripts/batocera/batocera-wifi` + `/usr/bin/batocera-wifi` 入口                                       |
| 开机脚本 | `/etc/init.d/S93histb-wifi`，读取 `wifi.enabled` 决定是否自动连接                                               |
| 板级默认 | `/etc/default/histb-wifi`（`HISTB_WIFI_AUTOSTART`、`HISTB_WIFI_INTERFACE`）                                     |

在电视上进入 **MAIN MENU → NETWORK SETTINGS**；由于
`batocera-wifi` 存在，该菜单项才会出现。打开 **ENABLE WIFI** 后填写
**WIFI SSID** / **WIFI KEY**，按保存；连接成功显示 `WIFI ENABLED`，
SSID、密码或关联失败则显示 `WIFI CONFIGURATION ERROR`。凭据由
EmulationStation 写入 `/storage/.config/emuelec/configs/emuelec.conf`
（`wifi.enabled`、`wifi.ssid`、`wifi.key`），密码不会写进日志。

在盒子上手工排查（SSH 或串口）：

```bash
batocera-wifi status                    # interface / supplicant / wpa_state / ip
batocera-wifi scanlist                  # 扫描到的 SSID，每行一个
batocera-wifi enable "MySSID" "MyKey"   # 立即关联并启动 udhcpc
batocera-wifi disable                   # 停止 wpa_supplicant 并关闭接口
tail -n 40 /tmp/histb-wifi.log          # 后端日志（不含密码）
lsmod | grep rtl8xxxu                   # 驱动是否已加载
ip -4 addr show dev wlan0               # 是否拿到 DHCP 地址
```

`CONFIG_CFG80211_WEXT` 必须保持未设置：`wpa_supplicant` 只带 nl80211
后端，WEXT ioctl 路径是死代码。MV100（4.4）没有这套内核与用户态组件，
**NETWORK SETTINGS 不会出现**，WiFi 只在 MV200 / 6.12 目标上可用。

### 完整 p1–p9 / p1–p7 文件的边界

离线组装器只把已经准备好的普通文件按固定大小拼成一个普通文件，不读取
块设备，也不刷机。MV100 使用九分区布局：

```bash
python3 port/images/assemble_user_area.py --target mv100 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 p7.raw --p8 p8.raw --p9 p9.raw \
  --output EC6108V9C-user-area.raw
```

MV200 使用参考 SDK 的七分区布局（末尾的 `-(others)` 区域不是分区镜像）：

```bash
python3 port/images/assemble_user_area.py --target mv200 \
  --p1 p1.raw --p2 p2.raw --p3 p3.raw --p4 p4.raw --p5 p5.raw \
  --p6 p6.raw --p7 p7.raw \
  --output Hi3798MV200-user-area.raw
```

除最终 rootfs 分区外，p1–p8（MV100）或 p1–p6（MV200）必须来自用户自己同型号、
同布局、合法持有并验证过的备份；不同盒子不能混用。本仓库不授权写入分区表、
boot0、boot1、RPMB 或设备唯一数据。SDK 范围与不可发布内容见
[docs/SDK-SCOPE.md](docs/SDK-SCOPE.md)。

## Hi3798MV200 实机启动排查

只写 p7、保留原机 p1–p6 启动链时，如果屏幕停在厂商 logo 不动，按下面顺序确认。
MV200 的显示链路和 MV100 不同：`hi_fb`、`mali`、`hi_hdmi` 在这颗芯片的 SDK 内核里
是**可加载模块**（`/kmod/*.ko`），不像 MV100 的 Ecoo 内核那样内建。

### 1. 确认系统是否已经启动

在路由器上找盒子 IP，或接 USB-TTL（`ttyAMA0` / `ttyS000`，115200 8N1）：

```bash
ping <盒子IP>
ssh root@<盒子IP>          # 默认密码 emuelec
```

能登录说明 rootfs 已经起来，问题只在显示模块；完全不通再看第 3 步。

### 2. 手工加载显示与 GPU 模块（旧镜像的临时验证）

```bash
uname -r                   # 应为 4.4.35_hi3798mv2x
ls /kmod/hi_fb.ko /kmod/mali.ko
cd /kmod && sh ./load
ls -l /dev/fb0 /dev/mali
/etc/init.d/S95emuelec restart
```

`/dev/fb0` 与 `/dev/mali` 都出现后 EmuELEC 才会启动。如果 `insmod` 报
`invalid module format` 或 `Unknown symbol`，说明 p6 里的内核不是这套 SDK 构建的，
需要先把同批构建的 `hi_kernel.bin` 写回 p6，并确认 p2 的 bootargs 对齐。

2026-10-25 之前的镜像存在缺陷：`S90modules` 写死了 MV100 的内核名
`4.4.35_ecoo_81082668`，遇到 MV200 会拒绝加载 `/kmod/load`。结果是内核与 rootfs
都正常，却永远没有 `/dev/fb0`、`/dev/mali`，屏幕停在 logo。现在的镜像由
`port/env.sh` 的 `HISTB_KMOD_LOAD` / `HISTB_KMOD_EXPECTED_KERNEL` 生成
`/etc/default/histb-kmod`，`S90modules` 只有在 `uname -r` 与模块 `vermagic`
一致时才加载。

### 3. 串口上也没有任何输出

说明内核没有跑到用户态，依次检查：

- `cat /proc/cmdline`（或从 p2 读取）里的 `root=` 是否为 `/dev/mmcblk0p7`，
  `blkdevparts` 是否为七分区；
- p6/kernel 是否为本 SDK 构建的 `hi_kernel.bin`
  （`strings hi_kernel.bin | grep 'Linux version'`）；
- p7 是否真的写入了新 rootfs（重新校验 p7 镜像的 SHA-256）。

## 当前验收边界

> 下列实机结论仅适用于 EC6108V9C / Hi3798MV100。MV200 目标配置已完成整条构建链
> （含 RetroArch、EmulationStation、12 个 libretro 核心以及 rootbox 合成、ext4 镜像、
> 发布包与 HiBurn 镜像打包），产物均为 ELF64 AArch64 并通过静态门禁；但尚未在本仓库
> 记录的 Hi3798MV200 实机上完成启动、显示、声音、输入和刷写验收。

2026-09-01，recipe
`c177549bce127f3200d3bc9e0ec8b1701d04023c32c240b3177bfaa9a1938eac`
完成两次干净构建且发布包、p9、rootfs、构建信息和 TF 包逐字节一致；对应 p9
烧录镜像 SHA-256 为
`ce7566f34efd1e3a740913e356618c0f38bb77d158ad067f3f01abfddd50c4ec`。
官方 HiBurn 已完成只写 p9 的实机更新，独立审计覆盖全部 142 个连续写段。

同一配方在 EC6108V9C / Hi3798MV100 上完成只读 UART 冷启动、TF CID/UUID 与
12,242 项完整清单复核、10/10 核心动态装载/ABI 探测、TF 手柄数据库优先与
ROM 内置副本回退。S905 参考镜像中存在对应游戏的 FCEUmm、Snes9x 2010、
PicoDrive、FBNeo、MAME 2003-Plus 共 5 个核心完成真实 ROM 运行、Mali-450、
ALSA、逐例帧缓冲和受控退出验证；FBNeo 实际从 TF 的 S905 BIOS 树读取 NeoGeo
BIOS 并报告文件齐全。HDMI-UVC 捕获到 MAME 游戏可见画面，逻辑无 TF 时 ES、
10 个 ROM 内置核心、内置手柄库和实际 FCEUmm 启动均通过，随后 TF/ES 原样恢复。

Gambatte、gpSP、mGBA、Beetle PCE Fast、PCSX-ReARMed 因该 S905 镜像没有对应
游戏，只能报告目标机装载/ABI 和无 TF 回退 PASS，不能报告真实游戏运行 PASS。

项目所有者取消的六项压力测试继续是 `WAIVED / NOT RUN`，不是 PASS：100 次
ES→ 游戏 →ES、10 次冷启动、运行中断电恢复、配置/存档持久化、A/B 回滚、
连续 8 小时长稳。

## 名词解释

| 名词                  | 大白话解释                                                                                                                                    |
| --------------------- | --------------------------------------------------------------------------------------------------------------------------------------------- |
| SDK                   | 厂商给开发者的一整套源码、工具链、头文件和构建脚本。这里指 HiSTBLinux SDK。                                                                   |
| BSP                   | SDK 中专门让 Linux 适配某块板子的部分，包含芯片、启动和驱动配置。                                                                             |
| EmuELEC               | 面向电视盒子的复古游戏系统。本项目借用它的前端和软件组织方式。                                                                                |
| EmulationStation / ES | 开机后看到的游戏封面和系统菜单；它负责找游戏并启动模拟器。                                                                                    |
| RetroArch             | 统一运行各种模拟器核心的程序；ES 通常把游戏路径交给它。                                                                                       |
| libretro              | RetroArch 与模拟器之间的通用接口标准。                                                                                                        |
| 模拟器核心 / core     | 实际模拟某台主机的 `.so` 动态库，例如 FCEUmm；它不是游戏文件。                                                                                |
| ROM                   | 从游戏卡带、光盘等介质取得的游戏数据文件。请只使用自己有权使用的内容。                                                                        |
| BIOS                  | 某些主机启动所需的系统程序，例如部分 PlayStation 游戏需要；仓库不提供商业 BIOS。                                                              |
| rootfs                | Linux 的根文件系统，里面是程序、库和配置；MV100 放在 p9，MV200 放在 p7。                                                                      |
| p1–p9 / p1–p7         | 用户区分区。MV100 是九分区，p9 为 rootfs；MV200 是七分区，p7 为 rootfs。用户数据（/storage）都在 rootfs 内，MV200 没有独立 data/cadata 分区。 |
| sparse 镜像           | 省略大片空白块的镜像格式，文件较小，但写入前必须由兼容工具按逻辑位置还原。                                                                    |
| ext4                  | Linux 常用文件系统，支持大小写、权限和软链接；本项目构建必须放在它上面。                                                                      |
| WSL                   | Windows Subsystem for Linux，让 Windows 用户运行 Ubuntu 终端。                                                                                |
| Git submodule         | 主仓库记录另一个仓库的固定提交；这里用来固定 SDK 和 EmuELEC。记录这个固定提交的 Git 条目也叫 **gitlink**。                                    |
| bootstrap             | 第一次准备工作区：下载/检出固定源码、校验版本并复制移植文件，不等于完成编译。                                                                 |
| ABI                   | 二进制程序彼此怎样传参数、找库和调用函数的约定；不匹配时程序无法运行。                                                                        |
| ARM softfp            | ARM 浮点 ABI：可以使用硬件浮点计算，但函数参数仍按软浮点约定传递。它与 hard-float 不兼容。                                                    |
| framebuffer / fbdev   | Linux 直接操作屏幕像素的老式显示接口；本项目不用桌面窗口系统。                                                                                |
| EGL                   | 在 framebuffer 和 OpenGL ES 之间创建绘图表面/上下文的接口。                                                                                   |
| GLES1 / GLES2         | OpenGL ES 1.x 和 2.x 两代嵌入式 3D 图形接口；ES 和 RetroArch 会用到。                                                                         |
| ALSA                  | Linux 的声音接口；这里把模拟器声音送到 HDMI。                                                                                                 |
| HiBurn                | 海思的设备烧录工具。它不在仓库中，也不能只凭“工具显示成功”判断刷写完成。                                                                      |
| recipe ID             | 根据本次移植源码内容计算的版本 ID。源码变化必须产生新 ID，避免把新旧镜像混为一谈。                                                            |
| rootbox               | SDK 在制作 rootfs 前准备的目录树，可以理解为“尚未打包的系统文件夹”。                                                                          |
| 依赖闭包              | 一个程序运行时需要的所有动态库集合；审计会确认没有缺库。                                                                                      |
| payload audit         | 对最终镜像实际装入内容的检查；不是只看构建命令返回 0。                                                                                        |

## 许可证

项目原创脚本、测试和文档采用 [0BSD](LICENSE)。SDK、EmuELEC、RetroArch、
libretro 核心和衍生补丁继续受各自上游许可约束；根目录的 0BSD 不会覆盖它们。
详见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。

默认游戏列表不再包含 Ports/HiSTB Diagnostics 的 GLES/SDL 测试程序，也不再在启动时向 `/storage/ee/diagnostics` 自动复制测试入口。源码及 SSH 调试工具继续保留。
