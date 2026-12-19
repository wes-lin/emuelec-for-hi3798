Grand Theft Auto: Vice City (reVC)

本目录是自包含的：reVC（引擎）、lib/（SDL2、OpenAL、mpg123、atomic）
和 revc.sh（启动脚本）一起搬走就能在其它 EmuELEC 设备运行。

游戏数据（约 1.5 GB）不包含在这里。放到以下任一位置：
  1) 本目录下的 gamedata/     （需要 models/gta3.img 等）
  2) /storage/roms/ports/gtavc/ （历史位置，默认）
或把数据目录作为第一个参数传给 revc.sh。

配置 reVC.ini 位于游戏数据目录（默认 960x540），首次运行会生成。
