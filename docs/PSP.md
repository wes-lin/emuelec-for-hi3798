# PSP / PPSSPP（MV200）

MV200 使用独立 PPSSPP v1.13.2（GLES2、SDL2 Mali fbdev），并非 libretro 核心。
内部游戏放在 `/storage/roms/psp`，TF 游戏放在
`/media/emuelec-tf/EmuELEC/roms/psp`，支持 ISO、CSO、PBP、ELF。
菜单启动 `run-ppsspp.sh`，退出模拟器后自动返回 EmulationStation。
手柄 Select+Start 退出；Guide 键可打开 PPSSPP 暂停菜单，键盘 Escape 退出。

配置保存在 `/storage/ee/config/.config/ppsspp/PSP/SYSTEM`。
首次启动创建以下目录链接；已有真实目录或自定义链接会保留：

| PSP 目录 | 持久化位置 |
| --- | --- |
| SAVEDATA | `/storage/savefiles/psp` |
| PPSSPP_STATE | `/storage/savestates/psp` |
| SCREENSHOT | `/storage/screenshots/psp` |

默认原生 1× 分辨率、不跳帧、1 GB 虚拟记忆棒，避免部分老游戏误判空间不足。
已有 ini 不覆盖。实际可用空间仍受存储分区剩余容量限制。

## 战神：幽灵斯巴达的帧率优化

《God of War: Ghost of Sparta》（`UCUS98737`）在 MV200 上走默认 60 帧节奏会拖慢到不可玩。
镜像直接内置 30 帧优化，**不需要用户自己放任何覆盖文件**：

| 位置 | 内容 | 作用 |
| --- | --- | --- |
| `share/ppsspp/assets/compat.ini` | `[GoWFramerateHack30]` → `UCUS98737 = true` | 每帧等待两个虚拟 vblank，回到原生 30 帧节奏 |
| `etc/ppsspp/UCUS98737_ppsspp.ini` | `FrameSkip = 1`、`AutoFrameSkip = True` | 掉帧时自动跳过绘制，保持游戏逻辑速度 |

上游 PPSSPP 的 `compat.ini` 把 `GoWFramerateHack30` 整段注释掉了（注释理由是
“most people wouldn't need it”），MV200 正好属于需要它的设备，所以
`port/components/build-ppsspp.sh` 在拷贝 assets 后取消这一条注释，并断言其确实生效。
该文件的 `[GoWFramerateHack60]` 段在上游本来就启用，两者在同一次编译里共存：
`Hook_gow_fps_hack` 先看 30 帧标志决定等待 2 个还是 1 个 vblank，而
`Hook_gow_vortex_hack` 只依赖 60 帧标志，因此别的 GOW 作品和本作都正常。

游戏专属 ini 拷贝自调优后的实测配置，已剔除 `MacAddress`、`NickName`、`Language`
等设备身份字段，避免把另一台机器的标识带进镜像。

**已有的用户配置不会被覆盖**：`run-ppsspp.sh` 只在文件缺失时才写入
`ppsspp.ini`、`controls.ini`、`UCUS98737_ppsspp.ini`，手工调过的设置始终优先。
若 `PSP/SYSTEM` 下还留着早期手工放的 `compat.ini`，删掉即可——内置版本已经包含同样的
30 帧标志，不需要再覆盖一层。

`port/checks/check-ppsspp.sh` 会在打包和镜像审计时校验内置 `assets/compat.ini` 的
30 帧条目处于启用状态、且不再需要用户级 `compat.ini`；
`port/tests/test-ppsspp-launcher.py` 覆盖“新装种入”与“用户配置不被改写”两条路径。

启动器强制在 SDL 创建窗口前启用全屏；保存 HIFB 像素透明度，并在窗口初始化后再次关闭像素透明度。退出或
收到终止信号时恢复，避免出现有声音无画面及退出后菜单透明度异常。
PPSSPP 与 RetroArch 共用启动锁，等待独占 ALSA 声卡释放后才启动。

完整构建在 SDL2 后调用 `port/components/build-ppsspp.sh`。
`port/ppsspp-sources.json` 和 `SOURCES.lock` 固定主仓及子模块归档；xBRZ 的 GCC5
兼容补丁位于 `port/patches`。FFmpeg 使用 PPSSPP 固定的
`3ad7ddb9eb2af898dce8c4b5e9a28b77b3f7ddd7` 源码静态构建，保留 PSP 过场视频
解码；不使用要求更新 glibc 的上游预编译库。
正式构建、运行和打包不依赖 `/storage/poc` 或本地 `poc-ppsspp` 目录。

程序、完整 assets、启动器、默认 ini、源码版本及许可进入 overlay 和发布包。
`checks/check-ppsspp.sh` 检查 assets、FFmpeg 解码实现和 AArch64/glibc ABI，
镜像审核检查实际从 rootfs 提取的文件。打包不包含 PSP 游戏或商业 BIOS。

设备手柄的端口映射位于 `etc/ppsspp/gamecontrollerdb.txt`，随后加载共享或 TF 卡手柄数据库，用户映射优先。现有自定义 controls.ini 不会被启动器覆盖。
