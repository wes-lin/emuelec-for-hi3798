# 移植层脚本导航

完整构建从项目根目录运行 `bash build.sh`，委托工作区调度。
MV200 / 6.12 使用 SDK 公共平台包，原生游戏消费独立仓库安装包。
构建与产物说明见 [BUILD.md](../docs/BUILD.md)。

| 位置 | 职责 |
| --- | --- |
| `build-all.sh` | 应用构建、rootbox 组装和审计调用顺序 |
| `env.sh` | 目标 ABI、SDK、工作路径与容量配置 |
| `components/` | ES、RetroArch、核心、PPSSPP、网络服务与独立游戏安装包装 |
| `components/legacy/` | 4.4 配置仍使用的 ALSA/SDL2 配方 |
| `kernel-612/` | 公共内核、模块和固件暂存与校验 |
| `integration/` | 公共运行库/游戏安装、账户、网络与 rootbox 集成 |
| `stage-runtime.sh` | 前端运行文件、配置、主题和许可证暂存 |
| `images/` | ext4、Android sparse 与历史镜像布局工具 |
| `packaging/` | 发布包、公共镜像和 TF 应用目录封装 |
| `checks/`、`tests/` | ABI、依赖、配置、启动器与镜像检查 |
| `runtime/`、`rootfs-overlay/`、`target/` | 设备运行文件与安装器 |

默认 ES 由 `components/build-emulationstation.sh` 构建固定版本。
SDLPAL/reVC/NFS3 引擎源码、补丁和依赖分别由独立游戏仓库维护；
`components/build-sdlpal.sh`、`build-revc.sh`、`build-nfs3.sh` 是安装集成包装。
`runtime/bin/ports-launch.sh` 管理前端会话、控制器与 framebuffer 恢复。

设备诊断条目由 `runtime/share/emulationstation/diagnostics/` 提供，按前端目录发现；
独立测试和设备诊断即使不在构建链中被逐个调用，也属于维护入口。
