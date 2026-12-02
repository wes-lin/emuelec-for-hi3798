# 移植层脚本导航

6.12 完整系统统一入口：在项目根目录执行 `bash build.sh`，先用 `bash build.sh --plan` 查看顺序。
公共 SDK 自动作为依赖构建；`--reuse-sdk --reuse-emuelec` 可复用已有编译产物并重新组装镜像。
详见 [SDK 统一构建](../../HiSTBLinuxV100R005C00SPC060-6.12/docs/build.md)。下面的旧入口及默认 4.4/MV100 说明不用于此统一构建。

6.12 分支现直接消费 SDK `histb-common-v1` 公共内核/模块包（`6.12.0-YYYYMMDD`），不再维护单独内核配置；启动顺序和 Logo 保护见 SDK 的 `docs/common-platform.md`。

日常完整构建从仓库根目录运行 `./easy-build.sh` 或 `./build-flash-image.sh`。
只重编一部分时使用下面的目录；路径均相对本目录，也适用于同步后的
`emuelec/tools/histb/`。所有宿主机构建脚本仍共用顶层 `env.sh`。

| 位置                                     | 职责                                                                          |
| ---------------------------------------- | ----------------------------------------------------------------------------- |
| `build-all.sh`                           | 完整构建流程与各阶段调用顺序                                                  |
| `prepare-sdk-integration.sh`             | 安装 SDK 配置、补丁及 rootfs overlay                                          |
| `stage-runtime.sh`                       | 暂存运行时、配置、主题和授权材料                                              |
| `components/`                            | ALSA、Dropbear、wpa_supplicant、SDL2、RetroArch、核心、ES、EGL 诊断程序编译 |
| `certs/`                                 | 随镜像发布的 CA 根证书，供 libcurl 的 HTTPS 校验使用                          |
| `kernel-612/`                            | 6.12 内核编译和模块暂存（含 `rtl8xxxu.ko` 与固件）                            |
| `integration/`                           | rootbox 的 SSH / wpa_supplicant 安装、root 账户和元数据规范化                 |
| `images/`                                | ext4 规范化、Android sparse 转换/拆分及整盘组装                               |
| `packaging/`                             | 发布包、eMMC rootfs、TF 目录和 TF/U 盘启动镜像封装                            |
| `checks/`                                | ABI、运行库、SFTP、WiFi 组件、镜像内容及 ext4 扩容元数据校验                  |
| `tests/`                                 | 回归测试（含 `test-wifi-backend.sh` 的 WiFi 后端契约测试）                    |
| `target/`、`runtime/`、`rootfs-overlay/` | 设备端安装和运行文件，不是宿主机构建入口                                      |

例如，在仓库根目录只编译图形诊断程序或重新封装启动镜像：

```sh
HISTB_TARGET=mv200 ./port/components/build-egl-smoke.sh
HISTB_TARGET=mv200 ./port/components/build-egl-smoke.sh gles1
HISTB_TARGET=mv200 HISTB_KERNEL_SERIES=6.12 ./port/packaging/package-images.sh
```

已有的 `HISTB_WORK_ROOT`、`HISTB_SDK_ROOT`、`HISTB_KERNEL_SERIES` 等环境设置
仍需与工作区匹配。EGL 构建默认生成 GLES1、GLES2 两个诊断程序，也可单独
指定 `gles1` 或 `gles2`。产物名称和设备上的诊断入口保持一致。

`components/build-emulationstation-upstream-head.sh` 是可选的新版本前端构建入口。
默认构建仍使用 `build-emulationstation.sh`（`2afe6efe`）。两者写入相同的
运行时暂存目录，不应并行执行。

旧的平铺路径已迁到对应目录，不保留重复包装脚本。未接入构建、打包及设备
诊断的 `egl-texture-smoke` 实验程序已删除。镜像工具用法见
[images/README.md](images/README.md)，完整构建说明见 [docs/BUILD.md](../docs/BUILD.md)。

6.12 发布目录为 `artifacts/images/emuelec/`：`partitions/` 和唯一的
`emuelec-mv200.img`。后者可写入 USB 或 TF 整盘。原 `package-usb-boot.sh`、
`package-flash-image.sh` 在 6.12 下仅转交同一入口；4.4 保持旧流程。
`package-tf-card.sh` 是核心/资源复制目录，不是第二份启动盘镜像。

ROM 只进整盘镜像：`HISTB_ROMS_TAR`（由 `EMUELEC_ROMS_TAR` 或工作区根目录
`roms.tar.gz` 提供）在生成 `emuelec-mv200.img` 时写入该镜像 p2 的
`/storage/roms`，`partitions/rootfs.ext4` 与 raw rootfs 保持无 ROM。只打包
eMMC 时不读取归档；`EMUELEC_ROMS_TAR=none` 可强制无 ROM 的整盘镜像。带 ROM
的镜像超过 10 GiB，因此只做必要检查：ROM 树单次遍历、扩容后不额外整盘
`e2fsck`、写入后仅查 `debugfs` 错误流与顶层目录，rootfs 直接流式拷入 p2。
