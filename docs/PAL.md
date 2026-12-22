# 仙剑 / SDLPAL

引擎、补丁、依赖和独立启动器由同级 `sdlpal-for-hi3798` 维护，
构建使用工作区 `make sdlpal REUSE_SDK=1`。本工程只提供公共 Ports dispatcher，
游戏包由独立仓库构建后单独部署到设备。
独立包和参数说明见 [仙剑仓库](https://github.com/wes-lin/sdlpal-for-hi3798/blob/main/README.md)。

游戏数据放在 `/storage/roms/ports/sdlpal/`，使用 DOS/95 版资源，文件名小写。
也可放到独立包的 `gamedata/`，或把数据目录作为 `sdlpal.sh` 的第一个参数。
启动器会检查所需 MKF、`m.msg`、`word.dat`，缺失时给出文件名并退出。
镜像与源码仓库不包含游戏数据。

从 Ports 菜单启动（顶层 `Sword and Fairy.run` 入口，包内启动器保持
`pal/sdlpal.sh`）；`es_systems.cfg` 的 Ports 规则只扫描 `.run`，由 `ports-launch.sh`
统一管理会话锁、音频等待、控制器数据库、画面恢复与停止信号转发。配置在
`/storage/ee/config/sdlpal/sdlpal.cfg`，存档在
`/storage/savefiles/ports/sdlpal/`。替换游戏程序不主动删除这些目录；重刷系统前仍应备份。
默认 `Music=RIX`、全屏、保持比例，画面补丁按 Mali 实际输出尺寸等比缩放。

构建检查覆盖 ABI、库依赖、补丁特征和启动路径；画面、声音、手柄和存档需要实机游玩验收。
