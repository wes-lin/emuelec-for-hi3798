# 移植层脚本导航

完整构建从项目根目录运行 `bash build.sh`，委托工作区调度。
MV200 / 6.12 使用 SDK 公共平台包；独立游戏包由各自仓库构建并单独部署到设备。
构建与产物说明见 [BUILD.md](../docs/BUILD.md)。

| 位置 | 职责 |
| --- | --- |
| `build-all.sh` | 应用构建、rootbox 组装和审计调用顺序 |
| `env.sh` | 目标 ABI、SDK、工作路径与容量配置 |
| `components/` | ES、RetroArch、核心、PPSSPP 与网络服务 |
| `components/legacy/` | 4.4 配置仍使用的 ALSA/SDL2 配方 |
| `kernel-612/` | 公共内核、模块和固件暂存与校验 |
| `integration/` | 公共运行库、通用 Ports 安装工具、账户、网络与 rootbox 集成 |
| `stage-runtime.sh` | 前端运行文件、配置、主题和许可证暂存 |
| `images/` | ext4、Android sparse 与历史镜像布局工具 |
| `packaging/` | 发布包、公共镜像和 TF 应用目录封装 |
| `checks/`、`tests/` | ABI、依赖、配置、启动器与镜像检查 |
| `runtime/`、`rootfs-overlay/`、`target/` | 设备运行文件与安装器 |

默认 ES 由 `components/build-emulationstation.sh` 构建固定版本，依次应用
`port/patches/` 下的静态补丁以及 `components/patch-es-{samba,languages,power,system-switch,volume}.py`；
其中 `patch-es-system-switch.py` 在 Quit 菜单加入动态的内部/外部系统切换条目，
`tests/test-es-system-switch.py` 在构建链中校验该补丁与中英文文案。
`patch-es-volume.py` 把默认音乐音量对齐系统音量（`MusicVolume` 与 `SystemVolume` 同值）、
把默认混音器名从树莓派的 `PCM` 改为 AIAO 的 `Master`，并在 ES 打开音频后由
`AudioManager::init()` 恢复 `emuelec.conf` 中已保存的 `audio.volume`（AIAO 驱动在音频流打开前
会丢弃混音器写入，模块加载时增益重置为 30）。`tests/test-es-volume-default.py` 校验以上行为。

SDLPAL、reVC、NFS3 引擎源码、补丁和依赖分别由独立游戏仓库维护，系统构建
不再编译或烘入这三个游戏包；`integration/install-port.py` 仅作为通用可选
安装工具，把已校验的独立包安装到运行时目录。
`runtime/bin/ports-launch.sh` 是 Ports 菜单的公共 dispatcher：负责会话锁（`flock`）、
音频等待、控制器数据库、framebuffer alpha 恢复与停止信号转发，并导出
`HISTB_PORT_DISPATCHER=1` 让包内启动器跳过自身兜底；`es_systems.cfg` 的 Ports 与
TF-Ports 规则只扫描 `.run .RUN`，菜单入口是 `/storage/roms/ports/` 顶层的 `.run`
包装脚本，包内启动器（`nfs3.sh`/`revc.sh`/`sdlpal.sh`）保持原名。

6.12 的公共 rootfs 组件（`histb-resize-root`、`histb-system-switch` 及两份
bootargs 镜像）以 SDK 公共打包器注入的版本为准；`rootfs-overlay/usr/sbin/`
仍保留 `histb-resize-root`、`histb-mbr-grow`、`histb-deviceinfo`、`resize2fs`，
其中 `histb-resize-root` 在 6.12 打包时会被 SDK runtime 版本覆盖。

设备诊断条目由 `runtime/share/emulationstation/diagnostics/` 提供，按前端目录发现；
独立测试和设备诊断即使不在构建链中被逐个调用，也属于维护入口。
