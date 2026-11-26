# 从零开始编译（详细操作手册）

6.12 完整系统统一入口：在项目根目录执行 `bash build.sh`，先用 `bash build.sh --plan` 查看顺序。
公共 SDK 自动作为依赖构建；`--reuse-sdk --reuse-emuelec` 可复用已有编译产物并重新组装镜像。
详见 [SDK 统一构建](../../HiSTBLinuxV100R005C00SPC060-6.12/docs/build.md)。下面的旧入口及默认 4.4/MV100 说明不用于此统一构建。

当前 6.12 构建以 SDK 的 `histb-common-v1` 为准：SDK 日期后缀、无固定根 initramfs、统一 Logo 保护与 USB → TF → eMMC 顺序。EmuELEC 直接复制同批内核和模块；下文旧版独立内核构建描述仅供历史参考。

这份手册面向第一次编译本项目的人：不需要懂交叉编译、SDK 或 Linux 内核，
按顺序照做即可。每一步都写了"应该看到什么"和"出错了怎么办"。

如果只想知道最短路径，看 [第 0 节](#0-最短路径)；编译报错时直接跳到
[第 11 节 常见错误对照表](#11-常见错误对照表)。

6.12 当前发布使用 `packaging/package-images.sh`，输出
`artifacts/images/emuelec/partitions/` 与唯一 `emuelec-mv200.img`，USB/TF 通用。
普通分区镜像、sparse 转换、ext4 扩容校验和整盘布局均委托 SDK
`scripts/images/package.py`。

**ROM 只写进 USB/TF 整盘镜像。** `EMUELEC_ROMS_TAR` 默认指向工作区根目录的
`roms.tar.gz`（内容为 `roms/<平台>/...`），打包整盘镜像时解包写入 p2 的
`/storage/roms` 并把 p2 扩到足够容量；`partitions/`（eMMC 烧写包）和发布用
raw `rootfs.ext4` 始终不含 ROM。只输出 eMMC 包时（如 `OUTPUTS=partitions`）
ROM 归档根本不会被读取；`EMUELEC_ROMS_TAR=none` 可生成无 ROM 的整盘镜像。

带 ROM 的整盘镜像通常 10 GiB 以上，注入过程刻意只做必要检查：ROM 树单次遍历
（同时统计并生成 `debugfs` 命令）、扩容不做额外整盘 `e2fsck`、写入后只校验
`debugfs` 错误流与顶层目录、rootfs 直接流式拷进 p2 且跳过镜像自身的 `.sha256`。
发布目录的 `SHA256SUMS` 是唯一一次完整读取。详见
[SDK 文档的「USB/TF 镜像内置 ROM」](../../HiSTBLinuxV100R005C00SPC060-6.12/docs/build.md#usbtf-镜像内置-rom)。

下文 `usb-boot/*-usb.img` 仅是 4.4 历史流程。

## 目录

- [0. 最短路径](#0-最短路径)
- [1. 你真的需要编译吗](#1-你真的需要编译吗)
- [2. 电脑要求](#2-电脑要求)
- [3. Windows 用户：安装 WSL2 和 Ubuntu](#3-windows-用户安装-wsl2-和-ubuntu)
- [4. 安装编译依赖](#4-安装编译依赖)
- [5. 网络与代理（国内用户必看）](#5-网络与代理国内用户必看)
- [6. 获取源码](#6-获取源码)
- [7. 开始编译](#7-开始编译)
- [8. 编译产物在哪里](#8-编译产物在哪里)
- [9. 定制与二次开发](#9-定制与二次开发)
- [10. 更新、重编与清理](#10-更新重编与清理)
- [11. 常见错误对照表](#11-常见错误对照表)
- [12. 求助时请附带的信息](#12-求助时请附带的信息)

---

## 0. 最短路径

已经有 x86-64 的 Ubuntu 24.04（原生或 WSL2），磁盘剩余 50 GiB 以上，并且能
访问 GitHub 时，在 **Ubuntu 终端** 里依次执行：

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

./easy-build.sh --check          # 只检查电脑，几秒钟
./easy-build.sh --setup-only     # 准备固定版本源码，不编译
./build-flash-image.sh           # 完整编译 + 生成 rootfs 镜像和 TF 目录，约 1–3 小时
```

默认编译 Hi3798MV100（p9/rootfs）。编译 Hi3798MV200 时先设置目标：

```bash
export HISTB_TARGET=mv200        # Hi3798MV200：AArch64、七分区、p7/rootfs
```

成功后最后几行是（分区随目标变化：MV100 为 p9，MV200 为 p7）：

```text
Everything required for an almost ready-to-play installation is present.
  burnable <分区>/rootfs image: .../artifacts/flash/histb-emuelec-...-p7-rootfs.img
  copy-ready TF directory: .../artifacts/tf-card
```

任何一步失败，看终端最后一段的 `Build check failed:` / `Next step:` 提示，或者
查 [第 11 节](#11-常见错误对照表)。

---

## 1. 你真的需要编译吗

| 你的目的                               | 是否需要编译                                                                                             |
| -------------------------------------- | -------------------------------------------------------------------------------------------------------- |
| 只想把模拟器核心、手柄数据库放到 TF 卡 | **不需要**。仓库里的 `tf-card/EmuELEC` 就是已验证的成品，直接复制到卡根目录，见 [TF-CARD.md](TF-CARD.md) |
| 需要 rootfs 镜像（写入盒子的系统分区） | **需要**。仓库不提供成品镜像，只能自己编译                                                               |
| 想改模拟器、前端、启动脚本、默认密码等 | **需要**                                                                                                 |

编译得到的是 **只能写入目标 rootfs 分区的镜像**（MV100 为 p9，MV200 为 p7），
不是整盘刷机包。写入范围和风险见
[README 的完整分区边界](../README.md#完整-p1p9-文件的边界)。编译成功只说明源码和
镜像通过了检查，不代表已经在你的盒子上验收。

---

## 2. 电脑要求

| 项目     | 要求                               | 说明                                                                             |
| -------- | ---------------------------------- | -------------------------------------------------------------------------------- |
| CPU 架构 | **x86-64**（Intel/AMD）            | SDK 自带的交叉编译器只能在 x86 主机上运行；ARM 的 Mac、树莓派、ARM 版 Linux 不行 |
| 系统     | **Ubuntu 24.04 LTS**（已验证）     | 原生安装、虚拟机或 Windows 的 WSL2 都可以。其他发行版未验证                      |
| 文件系统 | 仓库必须在 **ext4** 上             | 不能放在 NTFS/FAT/exFAT、`/mnt/c`、`/mnt/d`、`/mnt/e`、虚拟机共享文件夹里        |
| 磁盘     | 最低 40 GiB 空闲，建议 50 GiB 以上 | 脚本会检查，不足 40 GiB 直接拒绝开始完整编译                                     |
| 内存     | 建议 8 GiB 以上                    | 内存小时需要调低并行数，见 [7.3](#73-并行数与内存)                               |
| 网络     | 能访问 GitHub 和 gitcode.com       | 国内一般需要代理，见 [第 5 节](#5-网络与代理国内用户必看)                        |
| 时间     | 约 1–3 小时                        | 取决于 CPU、磁盘和首次下载速度                                                   |
| 路径     | 不能含空格                         | 例如 `~/emuelec-for-hi3798mv100` 可以，`~/my build/...` 不行                     |

**为什么非要 ext4？** 厂商 SDK 里有只差大小写的同名文件、Unix 权限位和软链接。
Windows 的 NTFS 目录（包括 WSL 里的 `/mnt/c` 等）无法可靠保存它们，编译会
出现莫名其妙的错误。所以脚本在一开始就检查文件系统，不是 ext4 就拒绝继续。

使用 VMware/VirtualBox 虚拟机时：把仓库放在虚拟机自己的虚拟磁盘里（通常是
ext4），不要放在"共享文件夹"里；虚拟磁盘至少分 60 GiB。

---

## 3. Windows 用户：安装 WSL2 和 Ubuntu

Linux 用户跳到 [第 4 节](#4-安装编译依赖)。

### 3.1 安装

以 **管理员身份** 打开 PowerShell，执行：

```powershell
wsl --install -d Ubuntu-24.04
```

按提示重启电脑。重启后会自动弹出 Ubuntu 窗口，要求创建一个 Linux 用户名和
密码（输入密码时屏幕不显示字符，这是正常的）。这个密码之后 `sudo` 会用到。

### 3.2 确认是 WSL **2**

在 PowerShell 执行：

```powershell
wsl -l -v
```

`Ubuntu-24.04` 那一行的 `VERSION` 必须是 `2`。如果是 `1`：

```powershell
wsl --set-version Ubuntu-24.04 2
```

WSL1 的文件系统不是 ext4，脚本会拒绝编译。

### 3.3 以后怎么打开 Ubuntu 终端

开始菜单搜索 **Ubuntu 24.04** 打开即可。本手册中所有 `bash` 命令都在这个窗口
里执行，**不要** 在 PowerShell、CMD 或 Git Bash 里执行。

在 Ubuntu 终端里执行 `explorer.exe .` 可以用 Windows 资源管理器打开当前目录，
方便取出编译产物；也可以在资源管理器地址栏输入
`\\wsl$\Ubuntu-24.04\home\你的用户名`。

### 3.4（可选）调整内存和 CPU

WSL2 默认最多使用电脑一半的内存。电脑内存 16 GiB 以上一般不用改。内存较小
时，可以在 Windows 中创建或编辑 `C:\Users\你的用户名\.wslconfig`：

```ini
[wsl2]
memory=8GB
processors=4
swap=8GB
```

保存后在 PowerShell 执行 `wsl --shutdown`，再重新打开 Ubuntu 生效。

### 3.5（可选）C 盘空间不够

WSL 的 Linux 磁盘默认在 C 盘。C 盘剩余不足 50 GiB 时，**不要** 把仓库放到
`/mnt/d` 或 `/mnt/e` 来"借用"其他盘，那是 NTFS，一定会失败。正确做法是把整个
Ubuntu 搬到其他盘。在 PowerShell 中执行（以 D 盘为例）：

```powershell
wsl --shutdown
mkdir D:\wsl
wsl --export Ubuntu-24.04 D:\wsl\ubuntu-24.04.tar
# 确认上一步生成的 tar 文件确实存在且大小正常，再执行下面这行。
# 这一行会删除 C 盘上原来的 Ubuntu，里面的文件只保留在刚导出的 tar 中。
wsl --unregister Ubuntu-24.04
wsl --import Ubuntu-24.04 D:\wsl\Ubuntu-24.04 D:\wsl\ubuntu-24.04.tar --version 2
```

导入后默认以 root 登录。在 Ubuntu 中执行下面命令（把 `你的用户名` 换成 3.1 里
创建的用户名），然后 `wsl --shutdown` 再打开即可恢复原来的用户：

```bash
printf '[user]\ndefault=你的用户名\n' | sudo tee -a /etc/wsl.conf
```

确认一切正常后，可以删除 `D:\wsl\ubuntu-24.04.tar`。

---

## 4. 安装编译依赖

在 Ubuntu 终端执行（整段复制）：

```bash
sudo apt update
sudo apt install -y \
  build-essential git patch make ninja-build cmake pkg-config \
  python3 perl gawk bison flex gettext texinfo autoconf automake libtool \
  rsync file bc curl wget libncurses-dev \
  tar gzip bzip2 xz-utils unzip e2fsprogs zlib1g-dev libssl-dev openssl \
  libc6-i386 lib32z1
```

其中 `libc6-i386`、`lib32z1` 是 SDK 自带工具需要的 32 位兼容库，不能省略。
`easy-build.sh` 会逐个检查这些包，缺哪个会直接告诉你。

**不要** 运行 SDK 里的 `server_install.sh`：它会替换系统的 `/bin/sh` 并强制安装
过时的工具版本。本项目的脚本已经在需要的地方单独指定 `SHELL=/bin/bash`。

---

## 5. 网络与代理（国内用户必看）

编译过程会联网访问下面这些地址：

| 用途                                                 | 地址                                                                      |
| ---------------------------------------------------- | ------------------------------------------------------------------------- |
| 本仓库、EmuELEC、RetroArch、各模拟器核心             | `github.com`、`api.github.com`、`codeload.github.com`                     |
| 厂商 HiSTBLinux SDK                                  | `gitcode.com`                                                             |
| SDL2、FreeImage、curl、Ogg/Vorbis、Dropbear 等源码包 | `libsdl.org`、`sourceforge.net`、`curl.se`、`xiph.org`、`matt.ucc.asn.au` |

GitHub 访问不稳定时，需要让 Ubuntu 终端走代理。`git` 和 `curl` 都会读取下面的
环境变量，只对当前终端窗口有效，关闭窗口就失效：

```bash
export http_proxy=http://127.0.0.1:7890
export https_proxy=http://127.0.0.1:7890
```

`7890` 只是示例，请换成你代理软件实际的 HTTP 代理端口。

### WSL2 使用 Windows 上的代理

WSL2 默认是 NAT 网络模式，Ubuntu 里的 `127.0.0.1` 指向的是 Linux 自己，**不是**
Windows，所以上面的写法直接用会连不上。打开 Ubuntu 时如果看到"检测到 localhost
代理配置，但未镜像到 WSL"之类的提示，就是这个原因。两种解决办法任选其一：

**办法 A：镜像网络模式（Windows 11 22H2 及以上推荐）**

在 `C:\Users\你的用户名\.wslconfig` 中加入：

```ini
[wsl2]
networkingMode=mirrored
```

PowerShell 执行 `wsl --shutdown` 后重新打开 Ubuntu，此后 Ubuntu 里的
`127.0.0.1` 就是 Windows，上面的 `export` 写法可以直接用。

**办法 B：使用 Windows 主机地址**

在代理软件里打开"允许局域网连接 / Allow LAN"，然后在 Ubuntu 中执行：

```bash
host_ip="$(ip route show default | awk '{print $3}')"
export http_proxy="http://${host_ip}:7890"
export https_proxy="http://${host_ip}:7890"
```

### 验证代理是否生效

```bash
curl -I https://github.com
```

能看到 `HTTP/2 200` 之类的响应就说明可以了。

`sudo apt` 默认不会继承你的代理变量；如果 apt 也需要代理，用 `sudo -E apt ...`。
apt 本身直连国内网络通常也能工作，只是可能较慢。

---

## 6. 获取源码

### 6.1 推荐：git clone（带子模块）

```bash
cd ~
git clone --recurse-submodules --shallow-submodules \
  https://github.com/ghkjgod/emuelec-for-hi3798mv100.git
cd emuelec-for-hi3798mv100
```

- `cd ~` 进入 Linux 自己的家目录（ext4），这一步不要省。
- 仓库包含两个子模块：`sdk/`（厂商 SDK，来自 gitcode.com，体积较大）和
  `emuelec/`（EmuELEC，来自 GitHub）。两者都被固定在精确的提交上。
- 克隆中途断网也没关系，进入目录后执行 `./easy-build.sh --setup-only`，它会
  自动补全子模块并校验版本。

### 6.2 备用：下载 ZIP

GitHub 页面 **Code → Download ZIP** 下载的压缩包 **不含子模块**。用法：

```bash
cd ~
# 把 ZIP 复制到家目录后在 Linux 里解压，不要在 Windows 里解压
unzip emuelec-for-hi3798mv100-main.zip
cd emuelec-for-hi3798mv100-main
./easy-build.sh --setup-only
```

引导脚本发现不是 Git 仓库时，会按 `WORKSPACE.lock` 自动克隆固定版本的 SDK 和
EmuELEC。**一定要在 Linux 里解压**：在 Windows 里解压再复制进来，会丢失脚本的
可执行权限，还可能把换行符变成 Windows 格式，导致脚本无法运行。

### 6.3 不要这样做

- 不要在 Windows 上用 Git for Windows 克隆，再复制到 WSL。
- 不要把仓库放在 `/mnt/c`、`/mnt/d`、`/mnt/e` 等 Windows 盘下。
- 不要用 `sudo` 克隆或编译；以后所有文件都会属于 root，普通用户无法修改。

---

## 7. 开始编译

以下命令都在仓库根目录（`~/emuelec-for-hi3798mv100`）执行。

### 7.1 第一步：检查电脑

```bash
./easy-build.sh --check
```

它只做检查，不下载、不编译，几秒钟完成。检查内容：是否在 Linux 中运行、路径
有无空格、是否在 ext4 上、依赖工具和 apt 包是否齐全、剩余空间、仓库文件是否
完整。通过时显示：

```text
Computer check passed.
  project:    /home/你的用户名/emuelec-for-hi3798mv100
  filesystem: ext2/ext3
  free space: 123 GiB
No files were downloaded or built (--check).
```

`filesystem: ext2/ext3` 是 `stat` 对 ext4 的正常显示，不用担心。

失败时会显示 `Build check failed:`（原因）和 `Next step:`（下一步该执行的命令），
照着做再重新检查即可。

### 7.2 第二步：准备源码

```bash
./easy-build.sh --setup-only
```

这一步会：

1. 拉取或补全 `sdk/`、`emuelec/` 两个子模块，并核对它们的提交号与
   `WORKSPACE.lock` 完全一致；
2. 核对所选目标（MV100 / MV200）板级配置文件的 SHA-256；
3. 把 `port/` 同步到 `emuelec/tools/histb/`（编译实际使用这份副本）；
4. 运行 7 组脚本回归测试，并校验仓库自带的 `tf-card/` 成品目录。

成功时显示 `Workspace ready.` 和两个固定提交号。子模块较大，首次可能需要十几
分钟到更久，取决于网速。

### 7.3 并行数与内存

用环境变量 `HISTB_JOBS` 控制同时编译的任务数。不设置时各阶段默认值不同：
SDK 为 2，SDL2/RetroArch/模拟器核心为 4，EmulationStation 为 8。设置后所有
阶段统一使用这个值。

建议取 **CPU 线程数** 和 **内存 GiB 数 ÷ 2** 中较小的那个，例如：

| 电脑（WSL 可用内存） | 建议           |
| -------------------- | -------------- |
| 8 GiB 及以下         | `HISTB_JOBS=2` |
| 16 GiB               | `HISTB_JOBS=4` |
| 32 GiB 及以上        | `HISTB_JOBS=8` |

编译中出现 `Killed`、`internal compiler error: Killed` 或
`Killed signal terminated program cc1plus`，基本就是内存不足，把 `HISTB_JOBS`
调小后重新运行即可。

### 7.3.1 选择目标：MV100 还是 MV200

`HISTB_TARGET` 决定工具链、ABI、分区布局和 rootfs 大小。默认 `mv100`，保持原有
行为不变；Hi3798MV200 必须显式设置为 `mv200`：

```bash
export HISTB_TARGET=mv200
```

| 项               | `mv100`（默认）                | `mv200`                                      |
| ---------------- | ------------------------------ | -------------------------------------------- |
| SoC / 板级目录   | `hi3798mv100` / `hi3798mdmo1g` | `hi3798mv200` / `hi3798mv2dmo`               |
| 用户态 ABI       | 32 位 ARMv7 EABI5 softfp       | 64 位 AArch64 LP64                           |
| 分区布局         | 九分区                         | 七分区                                       |
| rootfs 分区      | `p9`（`/dev/mmcblk0p9`）       | `p7`（`/dev/mmcblk0p7`）                     |
| data/cadata 分区 | `p13`（仅防误用）              | 无（`HISTB_DATA_DEVICE=none`）               |
| rootfs 大小      | 6846 MiB                       | 512 MiB                                      |
| 参考 SDK         | `HiSTBLinuxV100R005C00SPC050`  | `HiSTBLinuxV100R005C00SPC060-4.4`            |
| alsa-lib         | 使用厂商预置                   | 由 `components/build-alsa.sh` 自建 64 位版本 |

> 表中的 `data/cadata` 指厂商分区表里的 `cadata`（MV100 参考布局中为 p13，通常
> 只有几 MiB，属于条件接收/板级数据区），**不是** EmuELEC 的 ROM 或存档区。
> 本移植从不挂载、格式化或写入该分区，只在 storage guard 中拒绝把它当作
> rootfs。EmuELEC 的 `/storage`（roms、saves、配置、日志、release）始终位于
> rootfs 分区内：MV100 为 p9，MV200 为 p7。

该变量必须在一个 shell 中先导出，再运行构建脚本；`port/env.sh` 会在每个脚本
开头被 source，因此子进程能继承同一目标。切换目标后建议清掉旧的 `build/` 与
`artifacts/`，避免不同 ABI 的产物混在一起。

如果本机已经有解压好的参考 SDK（例如
`$HOME/histb/HiSTBLinuxV100R005C00SPC060-4.4`），不必等脚本重新克隆，可以直接
指定。SDK 树必须放在 `HISTB_WORK_ROOT` 之内，`port/env.sh` 会拒绝工作根之外的
SDK、工具链或输出路径：

```bash
export HISTB_TARGET=mv200
export HISTB_WORK_ROOT="$HOME/histb"
export HISTB_SDK_ROOT="$HISTB_WORK_ROOT/HiSTBLinuxV100R005C00SPC060-4.4"
./easy-build.sh --setup-only      # 只校验配置，不编译
```

`scripts/bootstrap-workspace.sh` 允许该目录没有 `.git`：它只校验
`configs/hi3798mv200/hi3798mv2dmo_hi3798mv200_cfg.mak` 的 SHA-256 是否与
`WORKSPACE.lock` 中的 `HISTB_SDK_CONFIG_SHA256_MV200` 一致，然后原样使用整棵树，
不会覆盖或搬动 SDK。校验失败会报 `SDK board config mismatch`，此时说明目录里的
板级配置和本仓库锁定的版本不同，应换用匹配的 SDK，而不是改校验值。

`HISTB_WORK_ROOT` 同时决定 `artifacts/`、`build/`、`cache/`、`host-tools/`
的位置，不设置时这些目录都在仓库根目录。SDK 的 `out/` 位于
`${HISTB_SDK_ROOT}/out/<soc>/<board>/`。工作根必须是 ext4 文件系统。

### 7.3.2 选择内核系列：4.4 还是 6.12（仅 MV200）

Hi3798MV200 目标可以在两套内核之间切换，用 `HISTB_KERNEL_SERIES` 选择：

| 取值          | 内核来源                                                      | 适用场景                   |
| ------------- | ------------------------------------------------------------- | -------------------------- |
| `4.4`（默认） | `HISTB_SDK_ROOT` 指向的 `HiSTBLinuxV100R005C00SPC060-4.4`     | 历史行为，保持完全不变     |
| `6.12`        | `HISTBLinuxV100R005C00SPC060-6.12` 中的 `linux-6.12.y` 源码树 | 使用新内核 + 新的 DTB/驱动 |

```bash
export HISTB_TARGET=mv200
export HISTB_KERNEL_SERIES=6.12
export HISTB_WORK_ROOT="$HOME/histb"
export HISTB_SDK_ROOT="$HISTB_WORK_ROOT/HiSTBLinuxV100R005C00SPC060-6.12"
```

选择 `6.12` 后，构建流水线会额外执行以下工作：

1. 统一入口先构建并校验 SDK 公共包，`port/kernel-612/stage-kernel.sh`
   只复制公共包的 Image、DTB 和 FIP，不再维护
   EmuELEC 专属内核配置。公共内核无 initramfs，内建 USB/TF/eMMC 启动驱动，
   并包含统一的 Logo 显存保护。
2. 通过 `LOCALVERSION=`（空字符串）消除 SDK git 工作区导致的 release 尾部 `+`，
   使内核 release 固定为 `6.12.0-YYYYMMDD`，与随后编译的模块 vermagic 一致。
3. 用 `port/kernel-612/stage-kmod.sh` 把 kernel-candidate 中的 media/GPU 模块
   复制到 `build/kernel-612/kmod/`，逐个校验 vermagic 后才允许进入 `/kmod`。
4. `bootargs.bin` 和 fastboot 直接取 SDK 公共包，不再由 EmuELEC 生成。
   所有系统使用同一份 USB → TF → eMMC 启动环境。6.12 由设备树保留 MMZ，
   不传递旧的 `mmz=ddr,...`。
5. `rootbox_compose` 使用 `HI_MODULE_DIR=${HISTB_KMOD_DIR}`，保证镜像内
   `/kmod` 与 6.12 内核严格配对。由于 SDK 的 `scripts/Makefile` 会在
   `rootbox_compose` 期间用 4.4 厂商清单覆写 `/kmod/load`、`/kmod/unload`，
   流水线随后执行 `port/kernel-612/sync-rootbox-kmod.sh` 重新断言 6.12 清单：
   它会重跑 `stage-kmod.sh`、整体替换 `rootbox/kmod`，并逐条检查 `load` 中的
   模块真实存在、每个 `.ko` 的 vermagic 等于 `6.12.0-YYYYMMDD`。
6. 强制内建 32 位兼容：`CONFIG_COMPAT=y` 与 `CONFIG_COMPAT_32BIT_TIME=y`。
   前者不可省：rootfs 的 `/sbin/init` 是 32 位 armhf busybox，没有 COMPAT 时
   内核无法 `execve` 它；后者保证 time32 兼容系统调用存在，否则 32 位
   busybox 的 `sleep`、`timeout`、`read -t` 会立即返回，所有等待逻辑失效。
   `build-kernel.sh` 在内核构建完成后逐个 `grep` 这两个配置，缺失即报错退出，
   不会产出“能启动但定时器全坏”的内核。

4.4 与 6.12 的产物使用不同的内核 release 和模块树，镜像、发布包和
`BUILD-INFO` 都会记录实际 release；混用会在 `vermagic`/依赖审计阶段失败，
因此切换内核系列后建议清掉旧的 `build/` 与 `artifacts/` 再编译。

### 7.3.3 MV200 的模拟器核心汇编适配

MV200 的 BSP 使用 binutils 2.25，其 AArch64 汇编器不接受 `lr` 作为寄存器别名。
上游 gpsp（`arm/arm64_stub.S`）与 pcsx_rearmed
（`libpcsxcore/new_dynarec/linkage_arm64.S`）的 64 位后端都写了 `str lr`、
`mov lr, x21` 一类的指令，会被该汇编器拒绝。移植层提供两个补丁，并由
`components/build-libretro-cores.sh` 在解压源码后自动应用（MV100 不编译这两个文件，行为不变）：

| 补丁                                                        | 作用                                               |
| ----------------------------------------------------------- | -------------------------------------------------- |
| `port/patches/gpsp-AArch64-lr-register-alias.patch`         | 把 gpsp arm64 后端中的 `lr` 改为架构名 `x30`       |
| `port/patches/PCSX-ReARMed-AArch64-lr-register-alias.patch` | 把 pcsx_rearmed arm64 linkage 中的 `lr` 改为 `x30` |

### 7.3.4 MV200 的 mGBA 固定采样率修复

mGBA 的 GBA 音频硬件会在运行时改变采样率（`SOUNDBIAS` 分辨率变化会让核心在
32917 Hz 与 65835 Hz 之间切换），上游 libretro 层每次变化都通过
`RETRO_ENVIRONMENT_SET_SYSTEM_AV_INFO` 通知前端。RetroArch 收到后会销毁并重开
音频驱动，而在本板卡上 ALSA 重开失败，核心此后**永久静音**。

`port/patches/mGBA-Fixed-Sample-Rate-HiSTB.patch` 把对前端上报的采样率固定为
32768 Hz，并在核心内部用 sinc 重采样把硬件当前的实际采样率转换过去；同时
`_audioRateChanged()` 不再发送 `SET_SYSTEM_AV_INFO`，`retro_deinit()` 释放重采样器。
GB/GBC 仍上报其恒定的 131072 Hz。

该补丁由 `components/build-libretro-cores.sh` 在 mGBA 解包后以 `--fuzz=0` 应用：
补丁是针对 `cache/sources/mgba-<commit>.tar.gz` 逐字节校验过的源码生成的，一旦
源码或补丁漂移就立即构建失败，而不是静默产出无声核心。`port/tests/test-multicore-config.sh`
会校验构建脚本仍然引用该补丁、补丁仍然包含固定采样率与重采样调用。

12 个核心（fceumm、gambatte、gpsp、mgba、melonds、picodrive、snes9x2010、
mednafen_pce_fast、pcsx_rearmed、fbneo、mame2003_plus、flycast_naomi）均已在本仓库的 MV200
配置下完整编译，并通过 ELF ABI（ELF64 AArch64）、GLIBC 与 libretro 入口符号检查。
其中 MV200 的 flycast_naomi（Dreamcast / NAOMI / Atomiswave）用 `FORCE_GLES=1 HAVE_VULKAN=0` 构建，
链接厂商 Mali GLESv2；其 `libretro-core-info` 元数据由 `port/core-info/` 提供，
因为固定的上游快照早于该核心。

### 7.4 第三步：完整编译

推荐用这条命令，它包含完整编译，并在最后再次核对 rootfs 镜像和 TF 目录的校验值：

```bash
HISTB_JOBS=4 ./build-flash-image.sh
```

`./easy-build.sh`（不带参数）执行的是同样的完整编译，只是最后不做那一步额外
核对。两者任选其一，不需要都跑。

**防止中途断掉**：编译要一两个小时，关闭终端窗口会让编译进程一起退出，电脑
睡眠也会让它暂停。建议用 `tmux`（Ubuntu 一般已自带，没有就
`sudo apt install -y tmux`）：

```bash
tmux new -s build
HISTB_JOBS=4 ./build-flash-image.sh
# 按 Ctrl+B 然后按 D，可以离开而不中断编译
# 之后重新打开终端，用下面命令回来查看进度：
tmux attach -t build
```

**保存完整日志**：`logs/histb-emuelec-build-all.log` 只记录移植层 19 个阶段，
不包含前面的下载和 SDK 编译。想保留从头到尾的完整输出，可以这样运行：

```bash
mkdir -p logs
HISTB_JOBS=4 ./build-flash-image.sh 2>&1 | tee "logs/full-build-$(date +%Y%m%d-%H%M).log"
```

### 7.5 编译过程中会发生什么

整个流程按顺序执行，任何一步失败都会立即停止，不会把半成品当作成功：

| 顺序 | 终端里看到的                             | 做什么                                                                          | 备注                                                           |
| ---- | ---------------------------------------- | ------------------------------------------------------------------------------- | -------------------------------------------------------------- |
| 1    | `Computer check passed.`                 | 电脑检查                                                                        | 同 7.1                                                         |
| 2    | `Workspace ready.`                       | 准备源码                                                                        | 同 7.2（会再运行一次，很快）                                   |
| 3    | `Downloading ...`、`Pinned ...`          | 下载 29 个源码包、2 个 Git 仓库和 CMake 3.20.6，逐个校验 SHA-256                | 保存在 `cache/sources/`，下次不再下载                          |
| 4    | `SDK integration ready`                  | 生成 SDK 板级配置（按目标：MV100 p9/6846 MiB，MV200 p7/512 MiB），给 SDK 打补丁 | 可以重复执行                                                   |
| 5    | `Building the pinned HiSTBLinux SDK ...` | 编译厂商 SDK：内核、驱动、BusyBox、厂商库                                       | **最耗时**，维护者机器上约 36 分钟；这期间屏幕输出很多是正常的 |
| 6    | `[1/19]`                                 | 再次确认 SDK 集成                                                               |                                                                |
| 7    | `[2/19]`                                 | 6.12 内核镜像（`HISTB_KERNEL_SERIES=6.12` 时构建，4.4 跳过）                    | 产物在 `build/kernel-612/hi_kernel.bin`                        |
| 8    | `[3/19]`                                 | 重新生成 bootloader 环境镜像（6.12 会去掉 `mmz=`）                              | 产物 `out/.../image/emmc_image/bootargs.bin`                   |
| 9    | `[4/19]`                                 | 暂存 6.12 内核模块并校验 vermagic（4.4 跳过）                                   | 产物在 `build/kernel-612/kmod/`，含 `rtl8xxxu.ko`              |
| 10   | `[5/19]`                                 | Dropbear SSH 服务端                                                             |                                                                |
| 11   | `[6/19]`                                 | wpa_supplicant / wpa_cli（静态 libnl3，仅 nl80211 后端）                        | WiFi 后端依赖这两个二进制，见 [9.7](#97-wifimv200--612)        |
| 12   | `[7/19]`                                 | alsa-lib（仅当目标厂商树没有 `libasound` 时构建，MV200 会执行）                 |                                                                |
| 13   | `[8/19]` `[9/19]`                        | EGL/GLES2、EGL/GLES1 图形冒烟测试程序                                           | 验证 Mali-450 fbdev 图形库能正确链接                           |
| 14   | `[10/19]`                                | SDL2（Mali-fbdev 后端）                                                         |                                                                |
| 15   | `[11/19]`                                | RetroArch                                                                       |                                                                |
| 16   | `[12/19]`                                | 12 个 libretro 模拟器核心                                                       | 较耗时                                                         |
| 17   | `[13/19]`                                | EmulationStation 及其依赖                                                       | 较耗时，内存占用高                                             |
| 18   | `[14/19]`                                | 运行时文件暂存、配置测试、生成 `artifacts/tf-card/`                             | 含 `test-wifi-backend.sh`                                      |
| 19   | `[15/19]`                                | 合成 rootfs 目录（rootbox），装入 SSH、wpa_supplicant、设置 root 账户           | 6.12 时 `/kmod` 来自 `HISTB_KMOD_DIR`                          |
| 20   | `[16/19]`                                | 生成 Android sparse 格式的 rootfs 分区（MV100：p9；MV200：p7）                  |                                                                |
| 21   | `[17/19]`                                | 规范化镜像，`e2fsck` 检查，raw↔sparse 往返逐字节比较                            |                                                                |
| 22   | `[18/19]`                                | 检查所有目标 ABI 程序的依赖库，打包发布包，生成烧录镜像                         | 出现 `PASS: HiBurn .../rootfs image is ready`                  |
| 23   | `[19/19]`                                | 生成 MV200 USB 启动盘（MV100 自动跳过）                                         | 产物在 `artifacts/usb-boot/`                                   |
| 24   | `Everything required ...`                | `build-flash-image.sh` 最终核对                                                 | 只有用 `build-flash-image.sh` 才有这一步                       |

### 7.6 中断或失败后怎么继续

修好问题后，**重新运行同一条命令** 即可：

- 已下载并校验过的源码包会保留，不会重新下载；
- 子模块会自动补全；
- SDK 编译会重新执行一遍；
- 移植层的各个组件每次都会从空目录重新编译，这是有意为之，保证产物可复现。

如果 SDK 已经完整编译成功过一次，只是后面的移植阶段失败，可以跳过 SDK 编译
节省时间，见 [10.2](#102-只重编一部分)。

---

## 8. 编译产物在哪里

| 内容                                | 路径                                                                                                                                                      |
| ----------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------- |
| **HiBurn 用 rootfs 烧录镜像**       | `artifacts/flash/<版本ID>-<分区>-rootfs.img`（MV100：`p9`，MV200：`p7`）                                                                                  |
| 该镜像的 SHA-256                    | `artifacts/flash/<版本ID>-<分区>-rootfs.img.sha256`                                                                                                       |
| 镜像信息与审计记录                  | `artifacts/flash/<版本ID>-<分区>-rootfs.info.txt`、`.audit.txt`                                                                                           |
| 写入范围说明                        | `artifacts/flash/FLASH-INSTRUCTIONS.txt`                                                                                                                  |
| **可直接复制到 TF 卡的目录**        | `artifacts/tf-card/EmuELEC/`                                                                                                                              |
| **MV200 USB 启动盘**                | `artifacts/usb-boot/*-usb.img`、`.sha256`、`fastboot.bin`、`bootargs.bin`、`README.txt`（仅 MV200；镜像名形如 `*-p7-usb-usb.img`）                        |
| 应用发布包                          | `artifacts/releases/`                                                                                                                                     |
| root 账户策略（默认密码还是自定义） | `artifacts/root-account-policy.txt`                                                                                                                       |
| SDK 原始 rootfs sparse 镜像         | MV100：`sdk/out/hi3798mv100/hi3798mdmo1g/image/emmc_image/rootfs_6846M.ext4`；MV200：`sdk/out/hi3798mv200/hi3798mv2dmo/image/emmc_image/rootfs_512M.ext4` |
| 移植层构建日志                      | `logs/histb-emuelec-build-all.log`                                                                                                                        |

`artifacts/` 与 `logs/` 默认在仓库根目录；如果设置了 `HISTB_WORK_ROOT`（见
[7.3.1](#731-选择目标mv100-还是-mv200)），这两个目录就在该目录下。SDK 原始镜像
位于 `${HISTB_SDK_ROOT}/out/<soc>/<board>/image/emmc_image/`，默认的
`HISTB_SDK_ROOT` 是仓库内的 `sdk/`，所以表中写成 `sdk/out/...`。

`<版本ID>` 形如 `histb-emuelec-20211020T162750Z-65b3db37ebdc-r1234567890ab`：
中间是 EmuELEC 固定提交，末尾 `r` 后面 12 位是根据 `port/` 全部文件内容计算的
配方 ID。只要源码没改，重复编译得到的文件名和内容都相同；改了任何一个文件，
配方 ID 就会变。

`artifacts/flash/` 里的 `.img` 与 SDK 原始 `rootfs_<大小>M.ext4` 内容相同，只是把
数据块切成不超过 4 MiB 的片段，以满足官方 HiBurn 的传输限制。**写入时用
`artifacts/flash/` 里的那个。**

### 8.1 校验

```bash
(cd artifacts/flash && sha256sum -c ./*.sha256)
(cd artifacts/tf-card && sha256sum -c MANIFEST.sha256)
```

每行都显示 `OK` 即为完好。

### 8.2 复制到 Windows

编译必须在 ext4 里进行，但编译 **完成后** 的成品可以随意复制到 Windows 盘：

```bash
mkdir -p /mnt/d/emuelec-output
cp -r artifacts/flash artifacts/tf-card /mnt/d/emuelec-output/
```

复制后在 Windows 上可以用 PowerShell 的 `Get-FileHash 文件名 -Algorithm SHA256`
再核对一次。

### 8.3 USB 启动盘（仅 MV200）

MV200 的 bootloader 由本移植打了 `SDK-fastboot-hush.patch`，启用
`CONFIG_SYS_HUSH_PARSER`。`emmc_bootargs.txt` 里的 `bootcmd` 会在每次启动时先
探测 U 盘：

```text
usb start
if fatload usb 0:1 0x1FFFFC0 HIKERNEL.BIN; then
    setenv bootargs ${bootargs_usb}      # root=/dev/sda2
    bootm 0x1FFFFC0
fi
setenv bootargs ${bootargs_emmc}         # root=/dev/mmcblk0p7
mmc read 0 0x1FFFFC0 0x7000 0x10000
bootm 0x1FFFFC0
```

因此：**插着 U 盘开机 → 内核和 rootfs 都从 U 盘；拔掉 U 盘开机 → 完全回 eMMC。**
不需要 `histb-boot-media`，也不需要改写环境。

内核侧还有一个前提：USB 主机驱动必须**内建**。海思原始 `hi3798mv200_defconfig`
把 `CONFIG_USB_XHCI_PLATFORM`、`CONFIG_USB_EHCI_HCD_PLATFORM`、
`CONFIG_USB_OHCI_HCD_PLATFORM` 都写成 `=m`，而设备树里的节点是
`generic-xhci` / `generic-ehci` / `generic-ohci`，只有这三个 platform 驱动能绑定。
模块文件又放在 U 盘的 rootfs 里，内核必须先挂上 `/dev/sda2` 才能读它们——鸡生蛋，
结果是 `VFS: Unable to mount root fs` 后停住。`prepare-sdk-integration.sh` 会自动
把 `linux-4.4.y.patch` 和 `linux-4.4.y` 两份 defconfig 改成 `=y` 并校验，改完需重新
编译内核（SDK 根目录下 `source ./env.sh && make linux`），再重新打包 U 盘镜像。

完整构建会在最后一步执行 `packaging/package-usb-boot.sh`，自动生成：

- `*-p7-usb-usb.img`：MBR 整盘镜像。p1 是 64 MiB FAT32（内含 `HIKERNEL.BIN`），
  p2 是 ext4 rootfs（由 `rootfs_512M.ext4` 展开）；
- 同名 `.sha256` 校验文件；
- `fastboot.bin` 与 `bootargs.bin`：带上自动探测 `bootcmd` 的 bootloader 副本；
- `README.txt`。

整盘镜像由 6.12 SDK 的 `scripts/kernel612/build/make-boot-media.py` 统一生成，
与 Debian 侧共用同一份实现（可用 `HISTB_BOOT_MEDIA_TOOL` 覆盖路径）。EmuELEC
使用 `--fit-rootfs` 模式：p2 与 rootfs 等长，复制后统一卷标为 `SYSTEM`，镜像止于 rootfs 末尾；
首次启动由 `histb-resize-root` 把分区和文件系统扩展到 TF/U 盘实际容量。
启动分区 p1 的 FAT32 卷标统一为 `HISTBBOOT`，系统分区 p2 的 ext4 卷标为
`SYSTEM`；启动定位继续使用分区路径和 UUID。

`packaging/package-usb-boot.sh` 需要 Python 3 和 `mkfs.fat`（Ubuntu 包 `dosfstools`）；
封装前用 `checks/check-ext4-resize.py` 检查全部预留 GDT 指针，必要时使用 `debugfs`
和 `e2fsck`（Ubuntu 包 `e2fsprogs`）重建扩容专用 inode 7。旧 `make_ext4fs`
生成的指针尾部可能缺失，普通 fsck 仍报告正常，首次启动则扩容失败。
此修复只用于离线 raw 镜像，已启动的 TF/U 盘需要卸载后修复。
`--fit-rootfs` 本身不调用 resize2fs。MV100 不会生成 USB 镜像，
`build-all.sh` 会直接跳过这一步。

**第一步：让盒子运行新 bootloader（只需一次）。** 厂版 `fastboot.bin` 没有
hush，无法在启动时探测 U 盘。两种方式任选：

```bash
# A. 在盒子系统里（已有 SSH 或串口 shell）
cd /path/to/artifacts/usb-boot
dd if=fastboot.bin of=/dev/mmcblk0 bs=512 conv=fsync
dd if=bootargs.bin of=/dev/mmcblk0p2 bs=512 conv=fsync
sync
```

```text
# B. 用 HiTool（USB 烧写）
fastboot.bin -> eMMC 用户区 0 偏移（1 MiB 的 boot 分区）
bootargs.bin -> bootargs 分区（1 MiB 偏移，1 MiB 大小）
```

**第二步：写 U 盘。** 写到整块 U 盘，不要写到分区：

```bash
lsblk                      # 先确认设备名，例如 /dev/sdb
sudo umount /dev/sdb1 2>/dev/null || true
sudo dd if=artifacts/usb-boot/*-usb.img of=/dev/sdb bs=4M conv=fsync
```

**第三步：验证。** 串口（TTL）应能看到 `usb start`、`fatload` 输出；插着 U 盘
启动后 `findmnt /` 显示 `/dev/sda2`，拔掉 U 盘重启后显示 `/dev/mmcblk0p7`。
eMMC 内容不会因为 U 盘启动而被修改。

注意：

- 第一次刷入新 `fastboot.bin` 前，建议先备份 eMMC 前 2 MiB：
  `dd if=/dev/mmcblk0 of=boot-backup.img bs=1M count=2`。真刷坏时可用 HiTool
  或 TTL 重新烧写原厂 `fastboot.bin`。
- USB 根分区固定为 `/dev/sda2`（U 盘整盘第一个分区 FAT32、第二个分区 ext4）。
  如果 U 盘被识别成 `sdb`，需要修改 `bootargs_usb`；单盘环境下通常就是 `sda`。
- U 盘中的内核来自 `hi_kernel.bin`，与 eMMC 使用的是同一份。所以内建 USB 驱动
  之后必须重编内核并重新打包，只换 rootfs 不会修复 U 盘启动。
- 如果 U 盘启动后串口/HDMI 只看到日志、进不了 UI，先确认前台不是被 storage 守卫
  拦下：`HISTB_STORAGE_ROOT=/storage /usr/bin/histb-storage-guard --require-marker`。
  MV200 的 `/etc/histb-emuelec-root-storage.conf` 由 `prepare-sdk-integration.sh`
  生成，除 `root_device=mmcblk0p7` 外还必须写入 `usb_root_device=sda2`；缺这一行时
  守卫会报 `root filesystem is not the authenticated mmcblk0p7 partition`，
  `S95emuelec` 打印 `HiSTB EmuELEC not started: /storage failed the authenticated
p9 guard` 后直接跳过前台。守卫本身只接受这两种设备名，其他分区仍会被拒绝。

### 8.4 下一步

- **TF 卡**：把 `tf-card/EmuELEC` 整个文件夹复制到 TF 卡根目录，再放入自己
  合法持有的 BIOS 和游戏，详见 [TF-CARD.md](TF-CARD.md)。
- **rootfs 镜像**：只能写入对应目标、且已确认分区布局的设备 rootfs 分区：
  MV100 为 **EC6108V9C / Hi3798MV100、九分区布局** 的 p9；
  MV200 为 **Hi3798MV200、七分区布局** 的 p7。写入前务必备份原机分区；
  **不能** 当作整盘镜像，也不能写入其他分区、分区表、boot0、boot1 或 RPMB。
  详见 README 和 `artifacts/flash/FLASH-INSTRUCTIONS.txt`。

---

## 9. 定制与二次开发

### 9.1 修改默认 SSH 密码或放入公钥

公开构建默认开启 DHCP 和 SSH，账号 `root`，密码 `emuelec`。这是所有人都知道的
密码，只适合可信的家庭内网。想在编译时就换掉它：

```bash
# 交互输入新密码，生成密码哈希（密码本身不会被保存）
export HISTB_ROOT_PASSWORD_HASH="$(openssl passwd -6)"
# 可选：放入自己的 SSH 公钥
export HISTB_ROOT_AUTHORIZED_KEYS_FILE="$HOME/.ssh/id_ed25519.pub"
# 可选：完全禁止密码登录，只允许密钥（需同时提供上面的公钥）
# export HISTB_ROOT_PASSWORD_HASH='!'

HISTB_JOBS=4 ./build-flash-image.sh
```

这些变量只在当前终端窗口有效，必须和编译命令在同一个窗口里执行。编译后查看
`artifacts/root-account-policy.txt`：`root_account=builder-supplied` 或 `locked`
表示已生效，`public-development-default` 表示仍是默认密码。

也可以不改编译，首次 SSH 登录盒子后执行 `passwd` 修改密码。

### 9.2 关闭网络 / SSH、设置静态 IP

这些是 **盒子上** 的运行时配置，不是编译参数，在编译前 `export` 它们没有作用。
在盒子上编辑：

- `/etc/default/histb-network`：`HISTB_ENABLE_NETWORK=0` 关闭网络；
  `HISTB_DUT_ADDRESS`、`HISTB_DUT_NETMASK` 设置静态 IP（留空为 DHCP）。
- `/etc/default/histb-ssh`：`HISTB_ENABLE_SSH=0` 关闭 SSH；
  `HISTB_SSH_ALLOW_PASSWORD=0` 只允许密钥登录。

不要为此修改源码里 `port/rootfs-overlay/etc/default/` 下的默认值：编译过程中的
测试会检查公开版默认值，改了会导致编译失败。

### 9.2.1 SSH 开关（EMUELEC SETTINGS → ENABLE SSH）

上游 EmuELEC 用 `systemctl start|stop sshd` 加 `/storage/.cache/services/sshd.conf`
标记实现这个开关，但本镜像用 busybox init、没有 systemd 也没有 `sshd` unit，
所以那两条命令是静默失效的：开关只写了 `ee_ssh.enabled`，Dropbear 仍在 :22
监听。表现就是**界面显示关、端口实际开着**。

现在这条链路由四部分组成，缺一项前端就会说谎：

| 组成 | 由谁提供 | 校验位置 |
| --- | --- | --- |
| 开关调用后端并回读真实结果 | `port/patches/EmulationStation-HiSTB.patch` 的 `GuiMenu.cpp` hunk | `tests/test-fullflash-config.sh` 断言补丁里没有 `systemctl … sshd` |
| 后端启停 Dropbear | `port/rootfs-overlay/usr/bin/histb-ssh` | `tests/test-ssh-backend.sh`（桩环境契约测试） |
| 开机按 `ee_ssh.enabled` 决定是否启动 | `S82dropbear` 调用 `histb-ssh boot` | 同上 |
| 缺键迁移与首次种子 | `runtime/bin/run-emulationstation.sh` | `checks/check-rootfs-image.sh` 在镜像里 `grep ee_ssh.enabled` |

两级门槛同时满足才启动 SSH：前端选择（`ee_ssh.enabled`，缺省按开启处理）和
板级策略（`/etc/default/histb-ssh` 的 `HISTB_ENABLE_SSH`）。板级为 0 时开关
被强制显示为关且前端无法重新打开。`histb-ssh` **从不写 `emuelec.conf`**
（那是 `SystemConf` 的文件，`GuiSettings::save()` 会在保存回调之后重写它），
前端先落盘再调用后端，失败时回滚键值并把开关拨回去并提示
`SSH CONFIGURATION ERROR`。

板上排查：

```bash
histb-ssh status        # policy / configured / state / port
cat /tmp/histb-ssh.log  # 每次启停与拒绝原因
tail -n 20 /etc/init.d/S82dropbear   # 只在调试时直接跑
```

### 9.2.2 EMUELEC SETTINGS 其余条目

上游这一页有十几个条目，它们的真实执行者分散在 EmuELEC 自己的 shell 脚本
（`/emuelec/scripts/*`、`emuelec-utils` 的 `audio`/`video`/`setemu` 子命令）里。
本 port 只移植了 EmulationStation 二进制和一份精简的 `emuelec-utils`，所以整页
默认是「界面有、后台空」。按实际能力分三类处理：

| 条目 | 键 | 状态 |
| --- | --- | --- |
| VIDEO MODE | `ee_videomode` | **已重做**，走 HiSTB 真实接口 |
| AUDIO DEVICE | `ee_audio_device` | **已接通** `run-retroarch.sh` |
| SHOW RETROARCH FPS | `global.showFPS` | **已接通** `run-retroarch.sh` |
| ENABLE SSH | `ee_ssh.enabled` | 见 9.2.1 |
| START AT BOOT / ALWAYS SHOW BOOT VIDEO / DEFAULT YOUTUBE SEARCH WORD / AUTO CONFIG ADVANCEMAME GAMEPAD / ENABLE RA SPLASH / ENABLE BLUETOOTH | — | **已移除** |
| ENABLE RA BEZELS（本页的那份） | `global.bezel` | **已移除**，见下 |

**VIDEO MODE 为什么必须重做**：上游列的是 Amlogic 模式名（`1080p60hz`、`480cvbs`），
并用 `echo … > /sys/class/display/mode` 应用。这个节点在 HiSTB 驱动树里**不存在**
（`grep -rn class_create` 在 `msp/drv/{vo,hifb}` 下无匹配），HiSTB 走的是
`/proc/msp/disp0` 的 `echo fmt <mode>`，模式名是 `HI_DRV_DISP_FMT` 那一套
（`1080p60`、`720p50`、`pal`…）。原来的写法只是改了一个配置值，屏幕不动。

现在 `emuelec-utils` 新增 `setres`：

- 探测 `/sys/class/display/mode`（Amlogic）与 `/proc/msp/disp0`（HiSTB），写哪个由驱动决定；
- 写完后**回读** `/proc/msp/disp0` 的 `Formt/DispMode` 行，驱动保留旧模式（面板不支持）
  时返回非 0，而不是谎报成功；
- 拒绝把含空白的模式名交给驱动（那是 root 权限的 procfs 命令字）；
- `resolutions` 也改为走同一接口，并把驱动的大写拼写（`1080P60`）原样输出，
  前端做大小写无关比较。

**AUDIO DEVICE**：`run-retroarch.sh` 每次启动重新生成运行时配置，现在会读
`ee_audio_device` 并映射成 RetroArch 的 `audio_device`（`0,0` → `hw:0,0`）。
`auto` 不写该键，保留 RetroArch 默认；音频交接失败、本次以 null 驱动运行时也
不写，避免日志里出现无意义的设备名。非数字字段一律忽略。

**SHOW RETROARCH FPS**：同处生成 `fps_show = "true"|"false"`，缺省 `false`，
所以旧镜像的行为不变。

**ENABLE RA BEZELS 为什么删本页那份**：`UI SETTINGS` 里已有同名条目和一个
`DECORATION` 选择器，两者写同一个 `global.bezel`。本页这份写的是 `"1"`/`"0"`，
而唯一的读者（`SystemScreenSaver.cpp`）期望的是装饰套名，永远匹配不上，
还会把 `UI SETTINGS` 选好的值覆盖掉。

**移除的条目**都只写了键、没有任何消费者：`START AT BOOT` 与开机实际依赖的
`/storage/ee/enable-autostart` 无关；`ENABLE BLUETOOTH` 在这套 rootfs 里连
`bluetoothd` 都没有；其余三个（启动视频、YouTube、AdvanceMAME）对应的系统或
播放器本 port 都没有。全部由 `tests/test-fullflash-config.sh` 反向断言锁住，
不能悄悄加回来。

新增测试：`tests/test-display-mode.sh`（驱动桩，覆盖接受/拒绝/回读失败/非法参数）、
`tests/test-retroarch-settings.sh`（提取启动器的生成块，覆盖取值矩阵与注入）。

### 9.3 修改代码

- **只改 `port/` 目录。** 每次准备源码时，`port/` 会以覆盖方式同步到
  `emuelec/tools/histb/`，直接改 `emuelec/tools/histb/` 里的文件会被覆盖丢失。
- 改完后重新运行 `./build-flash-image.sh`，或按 [10.2](#102-只重编一部分)
  跳过 SDK 以加快速度。
- 改了任何文件，配方 ID 都会变，`artifacts/flash/` 中会多出一个新文件名的镜像。
  重编前请先把旧的挪走，否则 `build-flash-image.sh` 会因为发现两个镜像而报错：

  ```bash
  mv artifacts/flash "artifacts/flash-old-$(date +%Y%m%d-%H%M)"
  ```

- 目标 ABI 由 `HISTB_TARGET` 决定，不要自行覆盖：
  - `mv100`：ARMv7 EABI5 **softfp**（Cortex-A7，VFPv3-D16），动态加载器
    `/lib/ld-linux.so.3`，不要改成 `-mfloat-abi=hard`；
  - `mv200`：**AArch64 LP64**，动态加载器 `/lib/ld-linux-aarch64.so.1`。
    两种目标都能编译通过但运行不兼容的 ABI，最后的 `checks/check-elf-abi.sh` 会拒绝。
- 图形走厂商 Mali-450 **fbdev** EGL/GLES，没有 X11、Wayland、DRM/KMS 或 Mesa。
- 不要在 `sdk/` 目录里手动执行 `make build`。厂商 SDK 自带的 `mksquashfs` 在新版
  Linux 上会崩溃，本项目脚本已经用 `IMAGES=extfs` 绕开；确实需要手动执行时，
  参考 `scripts/build-workspace.sh` 里的完整命令。

### 9.4 MV200 的 Mali-450 厂商 GPU 链路

`HISTB_TARGET=mv200` 使用 SPC060-2 自带的 64 位 Mali 用户态与内核模块，不引入
Mesa、DRM/KMS 或 X11：

| 环节         | 位置                                          | 说明                                                                                                              |
| ------------ | --------------------------------------------- | ----------------------------------------------------------------------------------------------------------------- |
| 内核模块     | `out/.../kmod/mali.ko`                        | ELF64 AArch64；由 `/kmod/load` 中的 `insmod mali.ko` 加载（`hi_fb.ko` 之后），`/etc/init.d/S90modules` 执行该脚本 |
| 内核模块部署 | `rootbox/kmod/mali.ko`                        | SDK rootbox 自带，不要手工删除                                                                                    |
| 用户态库     | `out/.../lib64/share/libMali.so`              | 厂商原版；`libEGL.so`、`libGLESv1_CM.so`、`libGLESv2.so` 都软链到它                                               |
| 运行库部署   | `rootbox/usr/lib64/`                          | 已 strip 的 `libMali.so` + 完整的 EGL/GLES 软链；AArch64 动态加载器默认搜索 `/lib64` 与 `/usr/lib64`              |
| 头文件       | `out/.../include/EGL`、`GLES`、`GLES2`、`KHR` | 编译 `-DEGL_API_FBDEV=1 -DEGL_API_UTGARD=1`                                                                       |

构建顺序与验证点：

1. `components/build-egl-smoke.sh gles2` / `components/build-egl-smoke.sh gles1`：直接链接 `-lEGL -lGLESv2`
   （或 `-lGLESv1_CM`），产物必须是 `ELF64 AArch64`；
2. `components/build-alsa.sh`：MV200 厂商树没有 64 位 `libasound`，先构建并暂存到
   `/opt/emuelec/lib`；
3. `components/build-sdl2.sh`：Mali 启用补丁固定在 `port/patches/SDL2-git-001-enable_mali.patch`，
   configure 汇总里应出现 `Video drivers : dummy opengl_es2 mali`；
4. `components/build-retroarch.sh`：`config.mk` 中 `HAVE_MALI_FBDEV = 1`、`HAVE_EGL = 1`，
   可执行文件应动态依赖 `libEGL.so`、`libGLESv2.so`；
5. `components/build-emulationstation.sh`：用上一步暂存到 `/opt/emuelec/lib` 的 SDL2 构建
   GLES1 界面（`-DGLES=ON -DGL=OFF`），并自带 `libogg`/`libvorbis`/`SDL2_mixer`/
   `FreeImage`/`curl` 源码包；产物应动态依赖 `libEGL.so`、`libGLESv1_CM.so`。
   依赖前缀和构建目录都带 `HISTB_TARGET`
   （`build/emulationstation-deps-${HISTB_TARGET}-prefix-v1`、
   `build/emulationstation-<commit>-histb-${HISTB_TARGET}-v1`），MV100 与 MV200
   不会互相复用 32 位/64 位库；
6. 运行时 `run-retroarch.sh` 与 `run-emulationstation.sh` 均默认
   `SDL_VIDEODRIVER=mali`，其 `MALI_Available()` 以 `/dev/fb0` 是否存在决定是否启用。

排查提示：

- 出现 `mali-fbdev: Could not open framebuffer device`：确认 `hi_fb.ko` 与
  `mali.ko` 已加载，且 `/dev/fb0` 存在；
- 出现 `cannot find -lasound` 或 `alsa/asoundlib.h: No such file`：MV200 必须
  先跑 `components/build-alsa.sh`，并让 RetroArch 的 `CFLAGS` 带上
  `-I${HISTB_ALSA_INCLUDE}`、`LDFLAGS` 带上 `-L$(dirname "$HISTB_ALSA_LIBRARY")`；
- 出现 `lvalue required as unary '&' operand`（`es-app/src/ApiSystem.cpp` 的
  `WEXITSTATUS(pclose(pipe))`）：这是 glibc 2.22 的 `__WAIT_INT()` 在 C++ 下展开成
  `(*(int *) &(status))` 造成的，工具链只提供这一版 glibc。
  `port/patches/EmulationStation-Glibc222WaitStatus-HiSTB.patch` 已把退出码先存进局部
  变量再解码，不要删除这个补丁；
- 图形库只认 fbdev：不要额外加 `-DEGL_API_GBM` 或链接 `libgbm`/`libdrm`；
- `rootbox_compose` 在 `test -x .../target/install-release.sh` 处失败：SPC060-2 的
  `rootbox.mak` 默认把工具树解析为 `<work>/emuelec/tools/histb`，本仓库实际是
  `<repo>/port`。`port/env.sh` 已导出 `HISTB_EMUELEC_TOOL_ROOT=${HISTB_TOOLS_DIR}`，
  不要在外部覆盖它；
- `python3: can't open file '.../source/rootfs/scripts/check_sparse_ext4.py'`：
  SPC060-2 的 `extfs` 规则引用了发布树里并不存在的脚本。`prepare-sdk-integration.sh`
  会把 `port/images/check_sparse_ext4.py` 安装到该路径（内容相同则跳过），不要手工
  修改厂商 `Makefile`；
- `rootfs runtime recipe differs from release recipe`：`stage-runtime.sh` 的
  `RUNTIME_RECIPE_SHA256` 与 `packaging/package-release.sh` 的 `RECIPE_SHA256` 必须使用同一算法
  （`cd ${HISTB_EMUELEC_TOOL_ROOT}` 后对 `find .` 做相对路径哈希，排除 `.git` 与
  `__pycache__`）。若手工改过其中一处，先删除 `port/images/__pycache__` 再重跑；
- `Lightspark` 相关：`cannot find -lEGL` / `curl/curl.h: No such file` 说明
  `build-lightspark.sh` 的 pkg-config 目录或链接参数被绕过；该脚本用
  `PKG_CONFIG_LIBDIR` 只暴露它自己写的 `egl`/`glesv2`/`sdl2`/`libcurl` 描述。
  `INSTALL TARGETS given target "RUNTIME_DEPENDENCY_SET"` 表示
  `Lightspark-CMake320-Install.patch` 没应用（固定 CMake 是 3.20.6）。详见
  [FLASH.md](FLASH.md)。
- `missing pinned RetroArch checkout` 或 `missing pinned RetroArch joypad profiles`：
  缓存仓库缺少固定 commit，需要先
  `git -C cache/sources/retroarch.git fetch --depth 1 origin <commit>` 和
  `git -C cache/sources/retroarch-joypad-autoconfig.git fetch --depth 1 origin <commit>`。

> 2026-10-24：MV200 的完整流水线（14 个构建阶段）已完整跑通；2026-10-26
> 新增的 USB 启动盘打包（第 15 步）也已单独验证通过。产物为
> `out/hi3798mv200/hi3798mv2dmo/image/emmc_image/rootfs_512M.ext4`（Android sparse，
> 536,870,912 字节逻辑大小）、`artifacts/flash/*-p7-rootfs.img`（HiBurn 用）与
> `artifacts/releases/*.tar.gz`；`checks/check-rootfs-image.sh` 审计结果为 `storage_layout=p7-root-ext4`、
> `result=PASS`。这只证明构建与镜像门禁通过，**仍不等于实机验收**。

### 9.5 运行期保护：单实例锁与音频交接

MV200 的 AIAO PCM 只暴露一个播放子设备（`/dev/snd/pcmC0D0p`），RetroArch 与
EmulationStation 不能同时占用它。`runtime/bin/run-retroarch.sh` 在启动核心前做两项
保护，均可用环境变量调整，默认值适合正常使用：

| 保护             | 行为                                                                                                                             | 可调变量                                  |
| ---------------- | -------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------- |
| 单实例锁（P0-1） | 在 `/var/run/histb-retroarch.lock` 上取 `flock(2)`；第二个实例轮询等待，超时后拒绝启动并 `exit 3`                                | `HISTB_RETROARCH_LOCK_WAIT`（默认 10 秒） |
| 音频交接（P0-2） | 读 `/proc/asound/card0/pcm0p/sub0/status` 首行判断声卡是否空闲；仍被占用时先等待，超时后改用 `null` 驱动继续启动（无声音但可玩） | `HISTB_AUDIO_WAIT`（默认 8 秒）           |

实现细节：

- 锁文件以追加模式（`exec 9>>`）打开。等待失败的实例不会截断持锁者写入的 PID，
  因此拒绝信息里仍能打印 `Active launcher pid: <pid>.`；
- 锁由内核在持锁进程退出时自动释放，进程崩溃不会留下需要手工清理的死锁；
- BusyBox 的 `flock` 没有 `-w`，脚本用 `flock -n 9` 加 1 秒轮询实现等待超时；
- `retroarch-histb-runtime.cfg` 每次启动都会重写，`audio_driver` 只反映本次判断，
  不需要手工修改或备份；
- 上述等待依赖内核的 32 位时间兼容（见
  [7.3.2](#732-选择内核系列44-还是-612仅-mv200)）。若 6.12 内核缺少
  `CONFIG_COMPAT_32BIT_TIME=y`，32 位 busybox 的 `sleep` 会立即返回，锁与音频
  等待都会退化成“瞬间超时”。

### 9.6 内置主题：Alekfull-NX 与独立系统封面

镜像只内置一个 EmulationStation 主题 **Alekfull-NX**（上游
`fagnerpc/Alekfull-NX`，固定 commit `9b4e7bea2494f0bed7075d13bf6bf1514b9d2d5f`）。
主题来源、归档名和 SHA-256 固定在 `port/env.sh` 的 `HISTB_THEME_*` 变量中：

| 变量                        | 用途                                                     |
| --------------------------- | -------------------------------------------------------- |
| `HISTB_THEME_NAME`          | 镜像内的主题目录名，同时是 stage/打包/镜像审计的唯一真源 |
| `HISTB_THEME_COMMIT`        | 上游固定提交                                             |
| `HISTB_THEME_ARCHIVE_NAME`  | `cache/sources/` 中的归档文件名                          |
| `HISTB_THEME_SOURCE_SHA256` | 归档 SHA-256，下载或缓存被篡改时 stage 直接失败          |
| `HISTB_THEME_SYSTEMS`       | 必须存在独立 logo/封面的系统清单                         |

为控制 MV200 512 MiB 的 rootfs，`stage-runtime.sh` 解包后删除
`assets/arts/540p`、`assets/arts/720p` 和两套 systemview 变体，并把
`theme.xml` 的 detailed 视图从 `./assets/arts/540p/${system.theme}.jpg`
改为 `./assets/arts/${system.theme}.jpg`。改动记录在主题目录的
`HISTB-CHANGES.txt`，满足 CC BY-NC-SA 对“注明修改”的要求。

`es_systems.cfg` 中 arcade、fbneo、mame 使用三个不同的 `<theme>` 名，主题里
分别提供 `assets/logos2/{arcade,fbneo,mame}.png` 与
`assets/arts/{arcade,fbneo,mame}.jpg`，因此三个系统显示各自独立的封面，不再
共用 MAME 图标。注意 EmulationStation 会忽略没有任何匹配 ROM 的系统：
`/storage/roms/arcade` 为空时 arcade 卡片不会出现，放入 ROM 后才可见。

启动脚本 `run-emulationstation.sh` 把运行时主题软链到
`/storage/ee/config/.emulationstation/themes/`，并清理指向已移除主题的悬空
软链。若 `es_settings.cfg` 没有 `ThemeSet`，或仍指向已退役的主题，而当前只剩
一个内置主题，脚本会把它写成 `ThemeSet=<主题名>`；用户自行放入多个主题后该
逻辑不再干预。`packaging/package-release.sh` 与 `checks/check-rootfs-image.sh` 会用同一组变量
检查主题入口和每个系统的 logo/封面资源，缺失即失败。

### 9.7 WiFi（MV200 / 6.12）

EmulationStation 的 **NETWORK SETTINGS** 只在
`ApiSystem::isScriptingSupported(WIFI)` 探测到
`/emuelec/scripts/batocera/batocera-wifi` 时才出现（`GuiMenu.cpp` 的
`_ENABLEEMUELEC` 分支）。这个 port 的 WiFi 支持由七部分组成，缺任何一项前端就会
隐藏菜单或给出 `WIFI CONFIGURATION ERROR`：

| 组成                                                          | 由谁提供                                                             | 校验位置                                                                |
| ------------------------------------------------------------- | -------------------------------------------------------------------- | ----------------------------------------------------------------------- |
| `CONFIG_CFG80211=y`、`CONFIG_MAC80211=y`、`CONFIG_RTL8XXXU=m` | SDK `scripts/kernel612/build/platform.sh`                            | `tests/test-kernel-612-config.sh` 检查 `kernel-candidate/kernel.config` |
| `rtl8xxxu.ko` + RTL8188FU 固件                                | `kernel-612/stage-kmod.sh`、`kernel-612/sync-rootbox-kmod.sh`        | `checks/check-rootfs-image.sh` 校验固件 SHA-256 与 `/kmod/load`         |
| `wpa_supplicant` / `wpa_cli`（静态 libnl3，仅 nl80211）       | `components/build-wpa-supplicant.sh`                                 | 同上：字节比较 + `check-elf-abi.sh` + 拒绝 `libnl` 动态依赖             |
| 装入 rootbox                                                  | `integration/install-wifi-rootbox.sh`                                | 在 rootbox strip 之后按校验和安装                                       |
| 后端脚本                                                      | `rootfs-overlay/emuelec/scripts/batocera/batocera-wifi`              | `tests/test-wifi-backend.sh`（桩环境契约测试）                          |
| PATH 入口                                                     | `rootfs-overlay/usr/bin/batocera-wifi`、`batocera-config`            | `tests/test-fullflash-config.sh`                                        |
| 开机自动连接                                                  | `rootfs-overlay/etc/init.d/S93histb-wifi`、`/etc/default/histb-wifi` | `dump_and_compare` 逐字节比较                                           |

后端只实现 EmulationStation 真正调用的四个子命令，外加两个排查用命令：

```text
batocera-wifi list                    # wpa_cli list_networks，每行一个 SSID
batocera-wifi scanlist                # wpa_cli scan_results，每行一个 SSID
batocera-config wifi enable "SSID" "KEY"   # enable + select_network + udhcpc
batocera-config wifi disable               # 停止 supplicant 与 DHCP，接口 down
batocera-wifi boot                    # S93 调用：读 emuelec.conf 后自动连接
batocera-wifi status                  # interface / supplicant / wpa_state / ip
```

`list` 和 `scanlist` 的 stdout 会被 `executeEnumerationScript` 逐行转换成菜单项，
因此它们**只能**输出 SSID，不能带表头或提示行。`enable` / `disable` 的退出码
决定 `executeScript` 返回 `WIFI ENABLED` 还是 `WIFI CONFIGURATION ERROR`，
所以只有真正关联成功才允许 `exit 0`。

两个关键约束：

- `CONFIG_CFG80211_WEXT` 必须保持**未设置**。`wpa_supplicant` 只编译了
  `CONFIG_DRIVER_NL80211`，WEXT 的 ioctl 路径没有实现；
  `tests/test-kernel-612-config.sh` 会在内核包打开 WEXT 时直接失败。
- 密码不落盘到日志。`batocera-wifi` 只把 SSID 写进 `/tmp/histb-wifi.log`，
  `tests/test-wifi-backend.sh` 用桩环境断言日志里没有 PSK。
  凭据的唯一来源是 EmulationStation 写入的
  `/storage/.config/emuelec/configs/emuelec.conf`
  （`wifi.enabled`、`wifi.ssid`、`wifi.key`）——脚本不自己写这个文件，因为
  `GuiSettings::save()` 先执行保存函数、随后才由 `SystemConf` 重写配置。

板上手工验证（SSH 或串口）：

```bash
lsmod | grep rtl8xxxu                     # 驱动是否已加载
dmesg | grep -i rtl8xxxu                  # 固件加载是否成功
batocera-wifi status
batocera-wifi scanlist
tail -n 40 /tmp/histb-wifi.log
```

MV100（4.4）没有这套内核与用户态组件，也没有 `platform.sh` 的 WiFi 配置项，
所以 **NETWORK SETTINGS 不会出现**；这是刻意的，不要通过手工放脚本的方式在
MV100 上"打开"它。

---

## 10. 更新、重编与清理

### 10.1 更新到仓库最新版本

```bash
cd ~/emuelec-for-hi3798mv100
git pull
./easy-build.sh --setup-only        # 自动把子模块切换到新的固定版本
mv artifacts/flash "artifacts/flash-old-$(date +%Y%m%d-%H%M)" 2>/dev/null || true
HISTB_JOBS=4 ./build-flash-image.sh
```

如果更新后 `WORKSPACE.lock` 里的 SDK 提交号变了，必须完整编译，不要用下面的
跳过 SDK 方式。

### 10.2 只重编一部分

**跳过 SDK，只重编移植层 19 个阶段**（前提：SDK 已经完整编译成功过一次）：

```bash
HISTB_SKIP_SDK_BUILD=1 HISTB_JOBS=4 ./scripts/build-workspace.sh
```

产物位置与完整编译相同，`artifacts/flash/` 中同样会生成目标分区镜像（MV100：p9；MV200：p7）。

**只重编模拟器核心和 TF 目录**（前提：完整编译成功过一次）：

```bash
./easy-build.sh --setup-only        # 若改过 port/，先同步
HISTB_JOBS=4 ./emuelec/tools/histb/components/build-libretro-cores.sh
./emuelec/tools/histb/stage-runtime.sh
./emuelec/tools/histb/packaging/package-tf-card.sh
```

这只更新 `artifacts/tf-card/`，不会更新 rootfs 分区镜像。

**只重编 MV200 的 Flash 播放器**（前提：SDL2 与 EmulationStation 依赖前缀已存在）：

```bash
HISTB_TARGET=mv200 HISTB_KERNEL_SERIES=6.12 \
  ./emuelec/tools/histb/components/build-lightspark.sh
./emuelec/tools/histb/stage-runtime.sh
```

`build-lightspark.sh` 自带 liblzma 构建、pkg-config 描述生成、Lightspark 编译和
ABI 门禁；只有改过 SDL2 或 curl 时才需要重跑对应组件。Flash 的架构约束、
Ruffle 为何不可用、输入限制与验证方式见 [FLASH.md](FLASH.md)。

**只重新生成 MV200 USB 启动盘**（前提：`hi_kernel.bin` 与 `rootfs_512M.ext4`
已存在；保持与完整编译相同的 `HISTB_WORK_ROOT` / `HISTB_SDK_ROOT` 环境变量）：

```bash
HISTB_TARGET=mv200 ./emuelec/tools/histb/packaging/package-usb-boot.sh
```

USB 产物不会进入 rootfs 分区镜像，也不影响 TF 包。

### 10.3 清理

| 目的                     | 命令                                                                                               | 说明                                              |
| ------------------------ | -------------------------------------------------------------------------------------------------- | ------------------------------------------------- |
| 清掉移植层产物，重新编译 | `rm -rf build artifacts logs`                                                                      | 保留下载缓存和 SDK 编译结果                       |
| 连 SDK 输出一起清掉      | `rm -rf build artifacts logs sdk/out`                                                              | 下次必须完整编译，不能用 `HISTB_SKIP_SDK_BUILD=1` |
| 彻底重来                 | 先 `mv cache ~/histb-cache-backup`，删除整个仓库目录，重新克隆，再 `mv ~/histb-cache-backup cache` | 移回的下载缓存会重新校验哈希，校验通过就不再下载  |

---

## 11. 常见错误对照表

在终端输出中搜索下表左列的关键字：

| 报错关键字                                                                                                                             | 原因                                                                                            | 解决办法                                                                                                                                                                                                                          |
| -------------------------------------------------------------------------------------------------------------------------------------- | ----------------------------------------------------------------------------------------------- | --------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------------- |
| `this script is running outside Linux`                                                                                                 | 在 PowerShell、CMD 或 Git Bash 里执行了脚本                                                     | 打开 Ubuntu 终端执行，见 [3.3](#33-以后怎么打开-ubuntu-终端)                                                                                                                                                                      |
| `not Linux ext4` / `is not the isolated ext filesystem` / `Setup cannot continue: this folder is on ...`                               | 仓库放在 `/mnt/c`、`/mnt/d` 等 Windows 盘，或 WSL1                                              | `cd ~` 后重新克隆；确认是 WSL2                                                                                                                                                                                                    |
| `the project path contains spaces`                                                                                                     | 路径里有空格                                                                                    | 移到没有空格的路径，如 `~/emuelec-for-hi3798mv100`                                                                                                                                                                                |
| `required tools are missing` / `Ubuntu packages are missing`                                                                           | 缺依赖                                                                                          | 复制提示里的 `sudo apt install ...` 执行                                                                                                                                                                                          |
| `only about N GiB is free`                                                                                                             | 磁盘不够                                                                                        | 清理空间；WSL 用户见 [3.5](#35可选c-盘空间不够)                                                                                                                                                                                   |
| `/usr/bin/env: 'bash\r'` 或 `$'\r': command not found`                                                                                 | 文件被转换成了 Windows 换行符（在 Windows 上克隆或解压后复制进来）                              | 在 Ubuntu 里 `cd ~` 重新 `git clone`                                                                                                                                                                                              |
| `./easy-build.sh: Permission denied`                                                                                                   | 可执行权限丢失（同上原因）                                                                      | 同上，在 Linux 里重新克隆或解压                                                                                                                                                                                                   |
| `Failed to connect to github.com`、`Could not resolve host`、`RPC failed`、`early EOF`、`Operation too slow`                           | 网络不通或太慢                                                                                  | 配置代理（[第 5 节](#5-网络与代理国内用户必看)），然后重新运行同一条命令，已完成的部分会保留                                                                                                                                      |
| `download checksum mismatch`                                                                                                           | 下载到的文件内容不对，常见于代理/网络返回了错误页面                                             | 检查代理后重新运行；文件未通过校验不会被保存                                                                                                                                                                                      |
| `refusing to overwrite cache file with wrong hash: .../cache/sources/xxx`                                                              | 缓存里有一个损坏的文件                                                                          | `rm cache/sources/xxx`（用提示里的实际文件名），再重新运行                                                                                                                                                                        |
| `refusing to replace non-Git SDK directory` / `non-Git EmuELEC directory`                                                              | ZIP 方式下 `sdk/` 或 `emuelec/` 里有残缺内容                                                    | 确认里面没有你自己的文件后，`rm -rf sdk`（或 `emuelec`）再重新运行                                                                                                                                                                |
| `fatal: reference is not a tree` / `SDK checkout mismatch` / `EmuELEC checkout mismatch`                                               | 子模块不在固定提交上（ZIP 方式下上游分支已更新时也会出现）                                      | Git 克隆方式：`git submodule update --init --depth 1 -- sdk emuelec`。ZIP 方式：`git -C sdk fetch --depth 1 origin <WORKSPACE.lock 中的提交号> && git -C sdk checkout --detach <提交号>`（EmuELEC 同理，把 `sdk` 换成 `emuelec`） |
| `SDK board config mismatch` / `pinned SDK configuration checksum mismatch`                                                             | SDK 里的板级配置被改动                                                                          | `git -C sdk checkout -- configs/` 后重新运行                                                                                                                                                                                      |
| `SDK rootbox.mak is neither the pinned base nor the expected HiSTB patch state`                                                        | 手动改过 `sdk/rootbox.mak`                                                                      | `git -C sdk checkout -- rootbox.mak` 后重新运行                                                                                                                                                                                   |
| `refusing to overwrite unmanaged EmuELEC tools/histb`                                                                                  | `emuelec/tools/histb/` 里有不是脚本放进去的文件                                                 | 把该目录移到别处备份后重新运行                                                                                                                                                                                                    |
| `HiSTB cross compiler not found`                                                                                                       | SDK 子模块不完整                                                                                | `git -C sdk status` 检查；执行 `git submodule update --init --depth 1 -- sdk`，仍不行就重新克隆                                                                                                                                   |
| 交叉编译器文件明明存在，执行时却提示 `No such file or directory`                                                                       | 缺 32 位兼容库                                                                                  | `sudo apt install -y libc6-i386 lib32z1`                                                                                                                                                                                          |
| `Killed`、`internal compiler error: Killed`、`Killed signal terminated program cc1plus`                                                | 内存不足                                                                                        | 调小 `HISTB_JOBS`（[7.3](#73-并行数与内存)），WSL 用户可加大内存/交换空间（[3.4](#34可选调整内存和-cpu)）                                                                                                                         |
| 用 `HISTB_SKIP_SDK_BUILD=1` 后在 `[6/19]`–`[8/19]` 找不到厂商头文件或库                                                                | SDK 从未完整编译成功过                                                                          | 去掉 `HISTB_SKIP_SDK_BUILD=1`，完整编译一次                                                                                                                                                                                       |
| `expected one gated <分区>/rootfs image, found 2`                                                                                      | `artifacts/flash/` 里留着旧版本镜像                                                             | 按 [9.3](#93-修改代码) 把旧的 `artifacts/flash` 移走后重新运行                                                                                                                                                                    |
| `hard-float`、`Tag_ABI_VFP_args`、解释器不是 `/lib/ld-linux.so.3`                                                                      | 编译选项被改成了与目标不兼容的 ABI                                                              | 恢复 `port/env.sh` 中该目标的 ABI 设置，不要自行覆盖 `CFLAGS`；MV200 应检查是否为 AArch64                                                                                                                                         |
| `mksquashfs` 崩溃                                                                                                                      | 手动在 `sdk/` 里执行了 `make build`                                                             | 用本项目脚本编译，见 [9.3](#93-修改代码) 最后一条                                                                                                                                                                                 |
| SSH 能登录，但 SFTP 报 `sh: /usr/libexec/sftp-server: not found`、`Connection closed`（MobaXterm/WinSCP 传不了文件）                   | rootfs 里缺少 dropbear 内置路径的 SFTP helper；MV100 镜像没有该 helper                          | MV200 重新编译即可：`port/checks/check-sftp-server.sh` 校验固定 helper 的校验和与 ABI，`port/checks/check-rootfs-image.sh` 再校验镜像内确实存在该文件                                                                             |
| 开机画面正常，但几分钟后黑屏、看着像死机（网络和 SSH 仍正常，`es_log.txt` 在启动约 5 分钟后出现 `SDL AUDIO Deinitialized` 后再无输出） | EmulationStation 默认闲置 5 分钟进屏保并休眠（`ScreenSaverTime = 5*60*1000`），随后前端停止绘制 | `runtime/bin/run-emulationstation.sh` 会写入 30 分钟默认值（`HISTB_SCREENSAVER_MS` 可覆盖，`0` 表示关闭）；只对缺失该键的配置生效，不会覆盖用户在设置菜单里选的值                                                                 |
| `A game session is already running; refusing to start a second instance.`                                                              | 单实例锁生效：前一个启动器仍持有 `/var/run/histb-retroarch.lock`                                | 正常行为。等前一个游戏退出；确需延长等待可调大 `HISTB_RETROARCH_LOCK_WAIT`。日志中的 `Active launcher pid` 就是持锁进程                                                                                                           |
| `ALSA write failed (unrecoverable): Input/output error` 或 `ALSA: Couldn't open audio device: Device or resource busy`                 | 声卡唯一的播放子设备被其他进程占用（前端尚未释放、上一个会话残留或手工测试占用）                | 启动器会等待 `HISTB_AUDIO_WAIT`（默认 8 秒）后自动改用 `null` 驱动继续运行；若一直无声音，用 `cat /proc/asound/card0/pcm0p/sub0/status` 确认占用者已退出                                                                          |

表里没有的错误：往上翻，找到第一个 `error`、`Error` 或 `failed`（而不是最后一行），
那通常才是真正的原因。

---

## 12. 求助时请附带的信息

在 GitHub Issues 提问时，请贴出下面命令的输出，能大幅减少来回询问：

```bash
cd ~/emuelec-for-hi3798mv100
uname -m; lsb_release -ds; stat -f -c %T .
git rev-parse HEAD; git submodule status
./easy-build.sh --check
tail -n 100 logs/histb-emuelec-build-all.log
```

另外请说明：

- 原生 Linux / 虚拟机 / WSL2 中的哪一种；
- 执行的具体命令（包括 `HISTB_JOBS` 等变量）；
- 停在哪个阶段（例如 `[7/18]`），以及报错前后约 50 行输出。

贴日志前请检查，**不要** 贴出密码、私钥或自己的密码哈希。

### MV200 Dreamcast / NAOMI / Atomiswave

这三个平台（内置与 TF ROM 目录）均直接使用 Flycast，文件名为
`flycast_naomi_libretro.so`。固定提交为
`4c293f306bc16a265c2d768af5d0cea138426054`，源码和哈希见 `SOURCES.lock`。
归档顶层目录及下载仓库沿用上游历史名称，不代表固件含有另一套核心。
构建关闭 OpenMP，使用 GLES2 异步渲染和本移植的着色器优化补丁。

默认启用音频同步，延迟请求值为 64 ms；慢速场景仍可能无法满帧。
NAOMI、Atomiswave 保留 `/storage/savefiles/naomi-audio` 与
`/storage/savestates/naomi-audio`；Dreamcast 使用
`/storage/savefiles/dreamcast-flycast` 与 `/storage/savestates/dreamcast-flycast`，
不会自动导入其他核心的即时存档。正式 BIOS/VMU 目录与原有游戏存档保留。
经过 ABI、哈希校验的显式 TF 核心仍优先。MV100 未构建此 Flycast，
因此运行时不显示这三个平台的菜单条目。
