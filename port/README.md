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

默认 ES 由 `components/build-emulationstation.sh` 构建固定版本。
SDLPAL、reVC、NFS3 引擎源码、补丁和依赖分别由独立游戏仓库维护，系统构建
不再编译或烘入这三个游戏包；`integration/install-port.py` 仅作为通用可选
安装工具，把已校验的独立包安装到运行时目录。
`runtime/bin/ports-launch.sh` 是 Ports 菜单的公共 dispatcher：负责会话锁（`flock`）、
音频等待、控制器数据库、framebuffer alpha 恢复与停止信号转发，并导出
`HISTB_PORT_DISPATCHER=1` 让包内启动器跳过自身兜底；`es_systems.cfg` 的 Ports 与
TF-Ports 规则只扫描 `.run .RUN`，菜单入口是 `/storage/roms/ports/` 顶层的 `.run`
包装脚本，包内启动器（`nfs3.sh`/`revc.sh`/`sdlpal.sh`）保持原名。

设备诊断条目由 `runtime/share/emulationstation/diagnostics/` 提供，按前端目录发现；
独立测试和设备诊断即使不在构建链中被逐个调用，也属于维护入口。
