# 移植层脚本导航

日常完整构建从仓库根目录运行 `./easy-build.sh` 或 `./build-flash-image.sh`。
只重编一部分时使用下面的目录；路径均相对本目录，也适用于同步后的
`emuelec/tools/histb/`。所有宿主机构建脚本仍共用顶层 `env.sh`。

| 位置 | 职责 |
| --- | --- |
| `build-all.sh` | 完整构建流程与各阶段调用顺序 |
| `prepare-sdk-integration.sh` | 安装 SDK 配置、补丁及 rootfs overlay |
| `stage-runtime.sh` | 暂存运行时、配置、主题和授权材料 |
| `components/` | ALSA、Dropbear、SDL2、RetroArch、核心、ES 和 EGL 诊断程序编译 |
| `kernel-612/` | 6.12 内核编译和模块暂存 |
| `integration/` | rootbox 的 SSH 安装、root 账户和元数据规范化 |
| `images/` | ext4 规范化、Android sparse 转换/拆分及整盘组装 |
| `packaging/` | 发布包、eMMC rootfs、TF 目录和 TF/U 盘启动镜像封装 |
| `checks/` | ABI、运行库、SFTP、镜像内容及 ext4 扩容元数据校验 |
| `tests/` | 回归测试 |
| `target/`、`runtime/`、`rootfs-overlay/` | 设备端安装和运行文件，不是宿主机构建入口 |

例如，在仓库根目录只编译图形诊断程序或重新封装启动镜像：

```sh
HISTB_TARGET=mv200 ./port/components/build-egl-smoke.sh
HISTB_TARGET=mv200 ./port/components/build-egl-smoke.sh gles1
HISTB_TARGET=mv200 ./port/packaging/package-usb-boot.sh
```

已有的 `HISTB_WORK_ROOT`、`HISTB_SDK_ROOT`、`HISTB_KERNEL_SERIES` 等环境设置
仍需与工作区匹配。EGL 构建默认生成 GLES1、GLES2 两个诊断程序，也可单独
指定 `gles1` 或 `gles2`。产物名称和设备上的诊断入口保持一致。

旧的平铺路径已迁到对应目录，不保留重复包装脚本。未接入构建、打包及设备
诊断的 `egl-texture-smoke` 实验程序已删除。镜像工具用法见
[images/README.md](images/README.md)，完整构建说明见 [docs/BUILD.md](../docs/BUILD.md)。
