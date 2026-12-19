# NDS / melonDS

NDS 使用 libretro 版 melonDS（`melonds_libretro.so`，固定提交见 `SOURCES.lock`）。
内部游戏放在 `/storage/roms/nds`，TF 游戏放在
`/media/emuelec-tf/EmuELEC/roms/nds`，支持 `.nds` / `.srl`。

MV200 的 Mali-450 只有 GLES 2.0，而该核心的 OpenGL 渲染路径需要
GL 3.1 / GLES 3.0，因此走软件渲染器（`melonds_opengl_renderer` 默认
`disabled`），并启用线程化软件渲染与 RetroArch 线程化视频。实测范围见下文，
不代表所有游戏和布局都能满速。

## 屏幕布局

本机没有触摸屏，也没有接鼠标，默认按「两屏都看得清、下屏可点触」配置：

| 选项 | 默认值 | 说明 |
| --- | --- | --- |
| `melonds_screen_layout` | `Left/Right` | 上屏左、下屏（触屏）右，并排等大 |
| `melonds_touch_mode` | `Joystick` | 右摇杆移光标，R3 按下 |
| `melonds_screen_gap` | `0` | 只对上下布局生效，左右/混合布局忽略 |

**为什么选左右而不是混合布局**：混合布局（`Hybrid Top`）把主屏放大到 2×，
但右侧那一栏只有下半截有画面，**上半截是黑区**，导致重心偏左、右边显空。
左右并排则两块屏完全对称、没有死区。二者在 1080p 下的实际尺寸：

| 布局 | 每屏实际尺寸 | 未用区域 |
| --- | --- | --- |
| `Left/Right`（默认） | **960×720 + 960×720** | 上下各 180px 黑边 |
| `Hybrid Top` | 1273×955 + 637×477 | 右上角一整块黑 |

DS 单屏原生是 256×192（4:3），`Left/Right` 的 960×720 正好是 4:3 等比放大，
**无拉伸**；且每块屏比 `Top/Bottom` 的 720×540 大 78%。

全部 8 种布局（按核心真实缓冲区几何绘制）：

![全部八种布局](images/nds-all-layouts.png)

其余可选布局：`Top/Bottom`（上游默认上下屏）、`Bottom/Top`、`Right/Left`、
`Top Only`、`Bottom Only`、`Hybrid Top`、`Hybrid Bottom`。

**混合布局比例**：本项目的软件渲染构建使用 2×，不提供 3×、4× 可调选项；
不要把其他 melonDS 构建的 `melonds_hybrid_ratio` 设置套用到这里。

各布局的核心缓冲区（`retro_get_system_av_info` 上报，软渲染 scale=1）以及整屏等比
撑满后的实际尺寸。下表以 1920×1080 输出为例（`ee_videomode` 决定的实际模式不同时
按比例缩放）：

| 布局 | 核心缓冲区 | 上屏 | 下屏 |
| --- | --- | --- | --- |
| `Top/Bottom` | 256×384 | 720×540 | 720×540 |
| `Left/Right` | 512×192 | 960×720 | 960×720 |
| `Hybrid Top` | 772×384 | 约 1273×955（主画面 2×） | 约 637×477（右下） |

**性能注意**：`Top/Bottom` 和 `Left/Right` 在核心内部都是 `memcpy` 直接拷贝
（`Left/Right` 按行拷贝，量相同），混合布局则走 `copy_hybrid_screen()` 的逐点放大
循环。按核心源码算，每帧写入量：

| 布局 | 每帧写入 | 60 fps 时 |
| --- | --- | --- |
| `Top/Bottom` | 384 KiB | ≈ 22 MiB/s |
| `Left/Right`（默认） | 按行 `memcpy`，384 KiB | ≈ 22 MiB/s |
| `Hybrid Top` | 1728 KiB（约 4.5 倍） | ≈ 101 MiB/s |

约 57–61 fps、0 丢帧是此前在 `Top/Bottom` 布局下的实测结果。当前默认的
`Left/Right` 尚未重新做帧率验收；相同的拷贝量不代表实际帧率一致。可以打开
`SHOW RETROARCH FPS` 查看当前游戏与布局的帧率。

想调换左右顺序用 `Right/Left`（触屏在左）；`Bottom Only` 只显示下屏，仍可触摸；
`Top Only` 只显示上屏，不能触摸。

## 触屏操作

`melonds_touch_mode` 决定 DS 触摸屏怎么由手柄驱动，默认 `Joystick`：

| 取值 | 行为 |
| --- | --- |
| `Joystick` | **右摇杆移动光标，按住 R3 表示按下**；滑动 = 按住 R3 再推右摇杆 |
| `Mouse` | 相对位移鼠标指针 + 左键点击（需要插 USB 鼠标；手柄没有鼠标事件，选它触屏会完全无效） |
| `Touch` | 直接使用指针触摸事件，仅真触摸屏/触摸板有效 |
| `disabled` | 关闭触摸；纯按键游戏可用它避免误触 |

光标由核心自己绘制（反色方块），会画在触摸屏那一块（默认是右侧的 `Left/Right` 右半屏，
混合布局下则是 `melonds_hybrid_small_screen` 指定的那一格），只在光标真正落在
该屏范围内时触摸才生效。`Joystick` 模式下光标初始在触摸屏左上角，
进入游戏后先用右摇杆把它移到目标位置。

实机注意：`Joystick` 模式把触摸放在右摇杆 + R3 上，不占用 A/B/X/Y/L/R 这些 DS 按键，
所以需要按键边玩边点的游戏不会有冲突；按住 R3 再推右摇杆就是 DS 上的「拖动」，
松开 R3 即抬笔。需要长时间按住 R3 的场景（划线类）手感一般，可临时切 `Mouse`
并插 USB 鼠标。

其他核心按键（`RETRO_ENVIRONMENT_SET_INPUT_DESCRIPTORS`）：

| 按键 | 作用 | 对应选项 |
| --- | --- | --- |
| R2 | 交换上下屏 | `melonds_swapscreen_mode`（默认 `Toggle`：按一下切换） |
| L2 | 模拟吹麦克风 | `melonds_mic_input` |
| L3 | 合盖（休眠） | — |
| R3 | 触摸按下（`Joystick` 模式） | `melonds_touch_mode` |

`melonds_swapscreen_mode = "Hold"` 时按住 R2 才交换，松开恢复，适合只在下屏点几下的场景。

## 修改配置

运行时的核心选项文件（首次启动时由启动器从镜像默认值播种）：

```text
/storage/ee/config/.config/retroarch/config/melonDS/melonDS.opt
```

启动器只在文件缺失时拷贝镜像里的 `etc/retroarch-core-defaults/melonDS/melonDS.opt`，
已存在的用户文件不会被覆盖，所以直接编辑上面的文件即可长期生效。
从旧镜像升级上来的机器会保留旧值（早先是 `Top/Bottom` + `Mouse`，中间版本是
`Hybrid Top`），想恢复本镜像默认的「Left/Right + Joystick」就删掉该 `.opt`，
再进一次 NDS 游戏让启动器重新播种。

游戏内修改：L3+R3（或键盘 F1）打开 RetroArch 菜单 → Quick Menu → Options →
Screen Layout / Touch Mode，改完立即生效，退出游戏时自动写回 `.opt`。

### 单个游戏单独配置

RetroArch 1.9.0 支持按游戏的核心选项覆盖（`game_specific_options` 默认开启）。
文件名是 ROM 名去掉最后一个扩展名，放在同一个 melonDS 目录下：

```text
/storage/ee/config/.config/retroarch/config/melonDS/Pokemon_B.opt
```

两种做法，**推荐手抄复制**：

1. **复制后修改（推荐）**：把 `melonDS.opt` 整个复制成 `<ROM 名>.opt`，只改需要改的行。
   基线仍是「Left/Right + Joystick」，其余选项保持不变。
2. **菜单里创建**：Options 页顶部的 `Create Game Options file`。注意它建的是**空文件**，
   此时该游戏的核心选项回到**核心内置默认值**（`Top/Bottom` + `Mouse`），不是本镜像
   的默认值；之后在菜单里把 Screen Layout 和 Touch Mode 都改一遍，退出时会写全所有键。

游戏选项文件存在时，RetroArch **只**读它，不会再回落到全局 `melonDS.opt`，所以手抄时
不要只写一行。

典型用法：默认「Left/Right + Joystick」；个别主屏信息量特别大、希望上屏尽量大的游戏
单独给 `melonds_screen_layout = "Hybrid Top"`，个别纯按键游戏给
`melonds_touch_mode = "disabled"`。

## 存档

`savefile_directory` 为 `/storage/savefiles`，即时存档为 `/storage/savestates`，
退出游戏时核心会 flush SRAM。切换布局/触摸模式不影响存档数据。
