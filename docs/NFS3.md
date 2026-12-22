# 极品飞车 3：热力追踪 / NFS3

引擎、补丁和 MV200 SDL2/GLES2 平台层由同级 `nfs3-for-hi3798` 维护。
工作区 `make nfs3 REUSE_SDK=1` 生成独立包，EmuELEC 负责 Ports 集成。
构建和安装说明见 [NFS3 仓库](https://github.com/wes-lin/nfs3-for-hi3798/blob/main/README.md)。

游戏数据使用带 Modern Patch v1.6.1 的 PC 版目录（`nfs3.exe`、`fedata/`、`gamedata/`，
其中 `nfs3.ini` 为补丁版），默认放在 `/storage/roms/ports/nfs3/`。也可放在独立包的
`gamedata/`，或将目录作为 `nfs3.sh` 的第一个参数。显式目录优先。镜像与源码仓库不包含
游戏数据；`nfs3.exe` 的 SHA-256 必须匹配 Modern Patch v1.6.1。

Ports 菜单通过公共 dispatcher 启动游戏。用户目录由启动器设为
`/storage/ee/config/nfs3/`（`HOME`，日志写入其中的 `nfs3.log`）。备份时应同时保留游戏
目录中的配置/存档和这个用户目录。

渲染默认 960×540，再由 GPU 线性放大并按比例居中（letterbox）到面板分辨率；可用
`NFS3_RES=WxH` 或游戏目录 `port.txt` 的 `resolution` 覆盖，上限 1920×1080。本平台
`resolution = auto` 固定按 960×540 处理，`antialias` 与 `anisotropy` 被忽略。

独立包自带平铺动态库（`libSDL2-2.0.so.0`、`libasound.so.2`）和 ALSA 配置，可整体复制；
设备仍需提供匹配的 vendor libc、Mali 和驱动。构建检查覆盖 ABI、库身份、SDL2 Mali 驱动、
构建路径清理和文件哈希；实际玩法、声音和手柄需上板验收。
