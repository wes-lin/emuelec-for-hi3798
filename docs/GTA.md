# 罪恶都市 / reVC

引擎、librw 补丁、OpenAL/mpg123 和私有 SDL2 由同级 `revc-for-hi3798` 维护。
工作区 `make revc REUSE_SDK=1` 生成独立包；游戏包单独部署到设备，本工程只提供
公共 Ports dispatcher。
构建和安装说明见 [reVC 仓库](https://github.com/wes-lin/revc-for-hi3798/blob/main/README.md)。

游戏数据使用 PC 版，默认放在 `/storage/roms/ports/gtavc/`，必须包含
`models/gta3.img` 等完整目录。也可放在独立包的 `gamedata/`，或将目录作为
`revc.sh` 第一个参数。显式目录优先。镜像与源码仓库不包含游戏数据。

Ports 菜单通过公共 dispatcher 启动游戏（顶层 `Grand Theft Auto - Vice City.run`
入口，包内启动器保持 `revcport/revc.sh`）；`es_systems.cfg` 的 Ports 规则只扫描
`.run`，会话锁、音频等待、控制器数据库和画面恢复由 `ports-launch.sh` 统一负责。
配置 `reVC.ini` 写在游戏数据目录，
默认请求 960×540；用户目录由启动器设为 `/storage/ee/config/revc/`。
备份时应同时保留游戏目录中的配置/存档和这个用户目录。

私有 SDL2 只供 reVC 使用，带 Mali 540p 显示模式适配，不替换 ES/RetroArch 的公共 SDL2。
独立包保留平铺动态库，可整体复制；设备仍需提供匹配的 vendor libc、Mali 和驱动。
构建检查覆盖 ABI、SDL2 补丁、OpenAL ALSA 后端及文件身份；实际玩法、声音和手柄需上板验收。
