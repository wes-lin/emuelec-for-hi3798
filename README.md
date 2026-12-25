# EmuELEC / Hi3798

本工程维护 Hi3798 的 EmulationStation、RetroArch、模拟器核心、PPSSPP、
BusyBox 运行系统及通用 Ports 能力。MV200 / Linux 6.12 使用同级工作区统一构建；
SDLPAL、reVC 与 NFS3 由独立仓库构建为可选游戏包，单独部署到设备，不进入系统镜像。

## MV200 / 6.12

```sh
bash build.sh --plan
bash build.sh -j 4 --outputs partitions disk
bash build.sh --reuse-sdk --reuse-emuelec --outputs partitions disk
```

依赖和宿主准备见 [构建说明](docs/BUILD.md)。公共 SDK 提供同一日期版本的
内核、DTB、媒体/GPU/Wi-Fi 模块、固件、bootloader、Logo 保护和启动参数；
本工程不另外构建一套系统专属内核。

工作区 `artifacts/images/emuelec/` 同时提供：

| 输出 | 用途 |
| --- | --- |
| `partitions/` | eMMC 分区刷机包、XML 和校验文件 |
| `emuelec-mv200.img` | USB / TF 通用整盘镜像 |
| `manifest.json`、`SHA256SUMS` | 版本、容量和完整性记录 |

根文件系统初始为 **768 MiB**，保留原有主题资源和至少 64 MiB 空闲。
卷标统一为 `HISTBBOOT`、`SYSTEM`，首次启动扩展根分区及文件系统。
整盘镜像可通过 `--emuelec-roms-tar` 注入资源归档；eMMC 分区包不注入 ROM。

## 内部与外部系统切换

公共打包器给 rootfs 注入 `/usr/sbin/histb-system-switch` 和两份 64 KiB
bootargs 镜像（`/etc/histb-bootargs-auto.bin`、`/etc/histb-bootargs-force-emmc.bin`）。
`port/components/patch-es-system-switch.py` 在 EmulationStation 的 Quit 菜单加入
动态切换条目：从内部 eMMC 启动时显示“切换到外部系统”，从 TF/USB 启动时显示
“切换到内部系统”；点击确认后调用 `histb-system-switch switch`，改写 eMMC p2
并重启，内部系统启动后由公共 `histb-resize-root` 恢复默认 USB → TF → eMMC 顺序。
菜单文案包含英文、简体中文和繁体中文，不出现具体产品名。
适配补丁由 `port/tests/test-es-system-switch.py` 在 `port/build-all.sh` 中校验。

## 游戏与系统使用

- [TF 卡应用目录和介质配置](docs/TF-CARD.md)
- [PSP / PPSSPP](docs/PSP.md)
- [NDS](docs/NDS.md)
- [仙剑 / SDLPAL](docs/PAL.md)
- [罪恶都市 / reVC](docs/GTA.md)
- [极品飞车 3 / NFS3](docs/NFS3.md)
- [SSH](docs/SSH.md)
- [Samba](docs/SAMBA.md)
- [SDK 边界](docs/SDK-SCOPE.md)
- [脚本目录导航](port/README.md)

游戏数据和个人存档不入源码仓库。独立游戏包包含引擎、启动器、运行库、
ALSA 配置和许可证，由各游戏仓库单独构建并部署；EmuELEC 镜像只提供公共
Ports dispatcher、菜单扫描规则（Ports 只扫描 `/storage/roms/ports` 顶层的
`.run` 入口，包内 `nfs3.sh`/`revc.sh`/`sdlpal.sh` 不被当成条目）、控制器、
音频会话锁和画面恢复能力。
镜像离线校验不代替画面、声音、手柄和实际游戏验收。

## 旧 4.4 配置

MV100 / 4.4 和历史 MV200 / 4.4 保留 `easy-build.sh`、`build-flash-image.sh`
及旧源码锁。它们不使用当前 6.12 公共模块包；使用前核对所选 SDK、板型与布局。
各入口参数以 `--help` 为准，详见 [构建说明](docs/BUILD.md)。

第三方来源与许可证见 [THIRD_PARTY_NOTICES.md](THIRD_PARTY_NOTICES.md)。
