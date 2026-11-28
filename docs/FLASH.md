# Adobe Flash / SWF（MV200）

Flash 游戏在 MV200 上由独立播放器 **Lightspark** 运行，不是 libretro 核心。
内部游戏放在 `/storage/roms/flash`，TF 游戏放在
`/media/emuelec-tf/EmuELEC/roms/flash`，扩展名为 `.swf`。
菜单启动 `run-lightspark.sh`，退出播放器后自动返回 EmulationStation。

该功能**只在 `HISTB_TARGET=mv200` 下构建**。MV100 既不构建也不在
`es_systems.cfg` 中发布 `flash` / `tf-flash`，原因见下一节。

## 为什么不是 Ruffle

MV200 的 GPU 是 Mali-450（Utgard）。厂商 `libMali.so` 只导出

```text
OpenGL ES 2.0 "bd8eb96"
OpenGL ES-CM 1.1
OpenGL ES GLSL ES 1.00
```

没有任何 GLES 3.x，也没有 Vulkan。而 Ruffle 的渲染后端是 wgpu，其 GL 后端
在建立上下文后立即检查版本：

```text
wgpu-hal src/gles/adapter.rs:
    if es_ver < (3, 0) { warn!("Returned GLES context is ... when 3.0+ was requested"); return None; }
```

因此 Ruffle 桌面版和实验性的 `ruffle_libretro` 在这块板子上都无法初始化。
官方预编译的 `ruffle-0.8.0-linux-aarch64` 还要求 `GLIBC_2.39` 与
`libssl.so.3`，而本目标的上限是 glibc 2.22（`HISTB_MAX_GLIBC`），ABI 也不通。

Lightspark 有原生 GLES2 后端（nanovg）和 SDL2 窗口路径，正好落在厂商
EGL/fbdev 链路上，所以选它。

## 兼容性预期

Lightspark 的上游 `SUPPORT_STATUS.md` 里，ActionScript 1/2 时代的小游戏多数
可用，AS3 的大型作品（Super Smash Flash 2 之类）基本不可用，部分条目标注
"partially working / slow / regressed"。Cortex-A7 级别的填充率下，nanoVG 的
2D 混合开销明显，复杂画面会掉帧。

**输入是鼠标与键盘，不是手柄。** Lightspark 的 SDL 事件循环
（`src/backends/sdl/event_loop.cpp`）只处理 `SDL_KEYDOWN/KEYUP`、
`SDL_MOUSEBUTTON*`、`SDL_MOUSEMOTION`、`SDL_MOUSEWHEEL` 和
`SDL_TEXTINPUT`，完全不读取 `SDL_GameController`。大量 Flash 游戏依赖鼠标
悬停与点击，因此：

- 只用 USB 键盘 / 鼠标（多数盒子可识别 HID）体验最好；
- 手柄目前**不可用**，启动器会在日志里明确提示一句，而不是静默无响应。

想要手柄必须另外加一层 joy2key/uinput 映射，本移植目前**没有**实现。

## 存档与配置位置

Lightspark 通过 XDG 变量解析路径，启动器把它们全部指向持久化分区：

| XDG 变量 | 位置 |
| --- | --- |
| `XDG_CONFIG_HOME` | `/storage/ee/config/.config`（播放器配置在 `lightspark/`） |
| `XDG_DATA_HOME` | `/storage/ee/config/.local/share`，其中 `lightspark` 链接到 `/storage/savefiles/flash` |
| `XDG_CACHE_HOME` | `/storage/ee/config/.cache` |

首次启动创建以下目录；已有真实目录或自定义链接会保留：

| 用途 | 位置 |
| --- | --- |
| 存档（SharedObject `.sol`） | `/storage/savefiles/flash` |
| 即时状态 | `/storage/savestates/flash` |
| 截图 | `/storage/screenshots/flash` |

Lightspark 与 RetroArch、PPSSPP 共用 `/var/run/histb-retroarch.lock`，并在
MV200 单一 ALSA PCM 上等待 `closed` 后才启动，因此不会出现第二个实例抢占声卡。

## 构建

完整构建在 EmulationStation（步骤 13）之后调用
`port/components/build-lightspark.sh`；它依赖步骤 10 生成的 SDL2 头文件
（`SDL_config.h` 决定 Mali 视频驱动与 ALSA 音频驱动）和 EmulationStation
依赖前缀里的 libcurl 头文件。

组件脚本做四件事：

1. 用 `SOURCES.lock` 固定的 `xz-5.2.3` 构建静态 `liblzma`。上游
   `CMakeLists.txt` 无条件 `pkg_check_modules(LZMA REQUIRED liblzma)`，而厂商树
   只为 qt-player 样例附带该库。
2. 生成目标的 pkg-config 描述：`egl`、`glesv2`（厂商 tree）、`sdl2`、`libcurl`。
   `PKG_CONFIG_LIBDIR` 只指向该目录，避免链接到宿主机的同名库。
3. 用 `port/cmake/lightspark-mv200.cmake` 配置 Lightspark：GLES2 后端、
   关闭 NPAPI/PPAPI 插件、关闭 JIT/LLVM/RTMP/cairo。
4. 暂存 `bin/lightspark`、`lib/liblightspark.so.0.10.0`、`lib/libCore.so` 和许可，
   然后跑 ABI 门禁。

两个补丁位于 `port/patches/`：

| 补丁 | 原因 |
| --- | --- |
| `Lightspark-CMake320-Install.patch` | 上游 `INSTALL(TARGETS ... RUNTIME_DEPENDENCY_SET ...)` 需要 CMake ≥ 3.21，本移植固定使用 3.20.6 |
| `Lightspark-GCC5-StdIsnan.patch` | 厂商 gcc 5.1.1 在 `using namespace std` 下无法在 `::isnan` 与 `std::isnan` 之间选择重载，上游新工具链没有暴露该问题 |

固定提交 `597425a2b8cd79cdeebed0a5f5a4d49cfdee12e6`，归档 SHA-256 在
`SOURCES.lock` 中。

`ENABLE_LIBAVCODEC=OFF` 是刻意的：Lightspark 的 FFmpeg 胶水代码面向
libavcodec 55/56 API（`avcodec_decode_audio3`、`AVStream::codecpar`），与 PPSSPP
固定的 FFmpeg 3.1 头文件不兼容，而 FLV/H.264 视频只在少数带视频的 SWF 中出现。
关闭后 `SWF` 的位图、矢量、声音（MP3/ADPCM/Nellymoser）路径不受影响。

## 验证

| 门禁 | 内容 |
| --- | --- |
| `checks/check-elf-abi.sh` | ELF64 AArch64、解释器、`GLIBC_2.17` 上限 |
| `checks/check-lightspark.sh` | 运行文件齐全、soname 链接、不得依赖 libGL/X11/Wayland/Vulkan、必须链接厂商 `libEGL.so`、`es_systems.cfg` 已发布该入口 |
| `checks/check-runtime-deps.sh` | 依赖闭包覆盖 `lib/lightspark` |
| `tests/test-lightspark-launcher.py` | 真实启动器：argv 透传、持久化链接、共享锁拒绝第二个实例、缺 ROM/缺播放器的错误码 |
| `tests/test-lightspark-smoke.sh` | 用 `qemu-aarch64` 跑目标二进制加载真实 SWF，确认解析完成并进入事件循环（无 qemu 时跳过） |

镜像审核（`checks/check-rootfs-image.sh`）会从 rootfs 里提取
`/opt/emuelec` 再跑同样的 `check-lightspark.sh`，因此"打包了但没进镜像"会失败。

## 真机测试记录（2026-11-27，192.168.5.16）

板子：Hi3798MV200，6.12.0-20261126，Mali-450，1902×1080 fbdev。把构建产物手工
推到 `/opt/emuelec` 后实测：

| 项目 | 结果 |
| --- | --- |
| `lightspark --version` | `Lightspark version 0.10.0`，与目标 ABI 一致 |
| 动态依赖 | `ld-linux-aarch64.so.1 --list` 对三个 ELF 全部 `all resolved` |
| GLES2 上下文 | `OpenGL Vendor=ARM Version=OpenGL ES 2.0 "bd8eb96" Renderer=Mali-450 MP GLSL=OpenGL ES GLSL ES 1.00` |
| 帧缓冲输出 | 抓到真实画面（测试 SWF 的图形 + "Hello World" 文本），非黑屏 |
| 帧率 | 简单 AVM1 测试 SWF 稳定 `FPS: 23` |
| 退出码 | 三个测试 SWF 经 `run-lightspark.sh` 全部 `exit=0` |
| 从 ES 侧 | `es_systems.cfg` 的 `flash` 条目与 `/storage/roms/flash/*.swf` 都被识别 |

### 真实游戏实测（`/storage/roms/flash`）

| 游戏 | SWF 版本 | 大小 | 结果 |
| --- | --- | --- | --- |
| 拳皇wing 1.2 完全版 | 8 (AS2) | 15.3 MB | 脚本执行超时（`Script limit error`），AS2 脚本过慢；需单独排查，与 use-after-free 崩溃无关 |
| 死神VS火影 1.6 | 9 (AS2) | 7.4 MB | 能启动并渲染出"正在载入…"（中文正常），约 4 秒后 SIGSEGV |
| 造梦西游2 升级版 | 10 (AS3) | 8.9 MB | 能启动并渲染，运行中 SIGSEGV，伴随 `GL_OUT_OF_MEMORY` |

两个失败案例的根因是**显存上限，不是渲染管线**：

- 设备树的 `reserved-memory/mmz-pool/size` 是 **256 MiB**，这是 Mali-450 唯一能用的
  显存池（`mem=1G` 的系统内存不参与 GPU 分配）；
- 游戏加载期间 Mali 返回 `GL error 505`，即 `GL_OUT_OF_MEMORY`（见
  `include/GLES2/gl2.h:147`），紧接着 Mali 驱动内部解引用空指针导致 SIGSEGV
  ——这类崩溃没有 glibc 的 backtrace，因为它不是堆破坏；
- 加载阶段 RSS 从 326 MB 涨到 634 MB 后进程死亡；`dmesg` 里没有 OOM killer 记录，
  确认是 GPU 侧而不是 Linux 侧的资源耗尽；
- `-sc 0.5`（缩小窗口）和 `-q low`（降质量）**都不能绕过**，因为瓶颈在一次性加载
  的位图纹理总量。

拳皇wing 的失败形态与另外两个不同：它**不崩**，而是 AS2 脚本执行超过 20 秒触发
`ScriptLimitException`（`Reached maximum script execution time of 20 seconds`），
游戏逻辑没真正跑起来。这跟死火/造梦西游2 的 use-after-free 是两码事——拳皇wing
的问题是 AVM1 解释器对它的 AS2 脚本执行过慢，需要单独排查。


真机上发现并修复了两个问题，都已固化成补丁或脚本修正：

1. **退出时堆破坏**（`free(): invalid next size (fast)`，exit 134）。
   `delete sys` → `SystemState::~SystemState` → `ASWorker::finalize()` 用
   `it = constantrefs.erase(it); delete o;` 遍历，`Class_base` 的析构又去销毁迭代器
   已经释放的那个 `std::set` 节点。**只在渲染线程真正出过帧时复现**：同一个二进制
   加 `--disable-rendering` 退出是干净的。修复见
   `port/patches/Lightspark-Shutdown-Crash.patch`：`sys->destroy()`（已停好渲染与
   输入线程）之后直接 `_exit()`，跳过这段必然崩溃的析构。
2. **启动器把播放器带进 imgui 窗口**（`Failed to initialize OpenGL loader!` + SIGSEGV）。
   Lightspark 的自写参数解析只认两段式 `--log-level 3`；写成 `--log-level=3` 时该参数
   落进位置参数分支被当成影片名，程序转而进入 imgui 启动器窗口，而 Mali fbdev 没有
   它需要的 GL loader。`run-lightspark.sh` 已改成两段式，测试里也钉住了这一点。

`-fno-strict-aliasing` 也加进了构建参数（GCC 5.1 对 `src/utils/optional.h` 的
type-punning 有告警），但它**不是**上面崩溃的原因——加上之后复现照旧，保留它只是
稳妥。

## 崩溃根因排查（AS2 大作的 SIGSEGV）

`死神VS火影1.6` 和 `造梦西游2升级版` 在加载阶段稳定 SIGSEGV，退出码 139。这一节
记录定位过程，避免以后重复踩坑。

**先纠正一个早期误判**：第一轮怀疑是 Mali 显存耗尽（曾看到 `GL error 505`）。
把 MMZ 池从 256 MiB 扩到 384 MiB 后崩溃依旧，且 `GL_OUT_OF_MEMORY` 消失，
因此**不是显存问题**。扩大池子的改动保留（池子是 `reusable`，不减少系统内存），
但它不是这两个游戏崩溃的原因。

**定位方法**：板上没有 gdb，用三步把问题收敛到一个指令。

1. 抓 core，解析 `NT_PRSTATUS` 和 `NT_FILE`：

   ```text
   pc = 0xfffb000000000072      ← 不是代码地址
   lr → ACTIONRECORD::executeActions  (avm1_interpreter.cpp:2105)
   ```

2. 给 `main()` 加临时 `SIGSEGV` handler（`HISTB_FAULT_TRACE=1` 才启用），
   打印 `si_addr` / `pc` / `lr` / `sp`、寄存器、以及 `/proc/self/maps` 里的
   模块基址，再用 `addr2line` 换算。两次不同构建都落到同一偏移 `0x84f7f8`。

3. 反汇编那个调用点，看到的是：

   ```asm
   84f7d0: ldr x6, [x0,#56]     ; 从对象 +56 取“虚函数”
   84f7f0: mov x0, x20          ; x20 = 该对象
   84f7f4: blr x6               ; 跳过去
   ```

   崩溃时 dump 出的对象内容是决定性的：

   ```text
   +0  = 0xffff280001d8    ← vtable 指针本身就是野的
   +56 = 0x3f800000        ← 这是浮点 1.0，被当成函数指针
   pc  = 0xffff280001f8    ← = 野基址 0x1d8 + 0x20
   ```

   即：**一个已经被释放/覆盖的对象仍被当作 `ASObject*` 使用**，它的 vtable 槽
   里正好残留着数值 1.0（Number 对象的 `dval`）。这与 `AVM1` 的 `ActionGetMember`
   对数值 atom 调 `toObject()` → `abstract_d()` 分配 Number 的路径吻合。

**这不是我的构建配置问题**：`debug` 构建在更早的地方先撞上
`addStoredMember` 的断言（那是 debug-only 的边界误报，`insertVar` 里
`addStoredMember()` 先于 `storedmembercountstatic++` 调用），
而 `release` 优化构建才稳定复现到上面那个 `GetMember` 路径。

**已尝试并排除的修复**：`asfreelist::pushObjectToFreeList()` 没有像
`setRefConstant()` 那样清除 `storedmembercount`，复用对象会带着上一次的脏值，
确实会让 `removeStoredMember()` 多减别人的引用计数。补丁见
`Lightspark-Freelist-StoredMemberCount.patch`，**但实测不能解决这两个游戏**，
所以它属于顺带修掉的一个真实缺陷，不是本次崩溃的根因。

**上游状态（2026-11-27 核对）**：固定的提交 `597425a2b8cd`（2026-11-23）
**就是当前 master 的最新提交**，之后没有新提交，所以不存在"更新一下就好了"的选项。

已知的引用计数相关修复全部早于这个提交，因此都已包含在镜像里：

| 提交 | 日期 | 内容 |
| --- | --- | --- |
| `7c8e0f1c36` | 2023-08-18 | `[AVM1] remove unnecessary refcounting`，修复 issue #1090「AVM1 function/method calls in registers finalizing too early」 |
| `7804597a8a` | 2026-10-07 | `[ABCVm] fix refcounting for localresults` |
| `58ab536d00` | 2026-10-31 | `fix refcounting for optimized function calls` |
| `578ad97dea` | 2026-11-07 | `[Sound] fix refcounting` |
| `6dd92a560c` | 2026-11-08 | `[ArgumentConversion] fix refcounting` |
| `99a4973a4f` | 2026-11-09 | `fix several possible crashes on shutdown` |

`7c8e0f1c36` 与我们的症状（AVM1 寄存器里的对象过早终结）最接近，说明**这一类
bug 上游历史上修过至少一次**，而我们遇到的是同族的另一个实例：用
`git compare` 确认该提交是我们固定版本的第 1720 个祖先，`behind_by=0`。

上游仍然 open 的相关 issue 只有 `#1114 memory leak`（长时间运行内存持续增长），
与这里的 use-after-free 崩溃不是同一问题。

### 进一步收窄：这是渲染线程相关的堆覆盖

禁用渲染后**两个游戏都能跑完并 `exit=0`**：

```sh
lightspark --disable-rendering 死神VS火影1.6.swf   → exit=0
lightspark --disable-rendering 造梦西游2升级版.swf → exit=0
```

所以不是纯脚本逻辑错误，而是渲染线程参与时才会发生的对象生命周期/内存覆盖问题。

两个游戏崩溃时 dump 出的对象布局**完全一致**，说明是同一处：

```text
死神VS火影    +0 = 0xffff280001d8  ...  +56 = 0x000000003f800000
造梦西游2     +0 = 0xffff440001d8  ...  +56 = 0x448ac0003f800000
```

`+56` 里的 `0x3f800000` 是 float `1.0`（造梦西游那个还叠了一个 `1110.0`），
即内存被浮点数据覆盖；`+0` 的 `0xffff?_00001d8` 是一个不存在的页
（`0xffff44000000` 不在 `/proc/self/maps` 里），即 vtable 指针本身已经被写坏。
调用点仍是 `ldr x6,[x0,#56]; blr x6`。

单线程模式（`SystemState(..., runSingleThreaded=true)`）在这块板子上会挂死在
事件循环里，**不能作为绕过方案**，所以没有采用。

### 根因与修复（已解决）

用「释放内存毒化 + 故障转储」最终定位到真正的根因（ASan 在这块板的高地址空间上
无法运行，`libasan` 的固定 shadow 映射与 `0xffff...` 堆地址冲突，所以改用手工手段）：

- 给 `operator delete` 加 `memset(obj, 0xdd, size)` 后，崩溃时 `x0` 变成
  `0xdddddddddddddddd`，证明是 **use-after-free**；
- 在 `handleDestruction` 的 `delete this` 处打回溯，找到释放者：
  `LSTimers::updateTimers` → 定时器回调（用户脚本重入）；
- 在 `ActionGetMember` pop 处记录对象引用计数，发现 `scriptobject` 在 pop 时
  `refcount` 已经是 `0xDDDDDDDD`（已 free）。

**根因**：AVM1 操作数栈（`std::stack<asAtom>`）对对象 atom 只是「借用」，`PushStack`/
`PopStack` 是纯值拷贝，不持有引用。对象被 push 到栈上后，如果只有这一个引用，
那么任何脚本重入（定时器回调、GC）都可能把引用减到 0 并 free 它；栈上残留的
atom 就成了悬空指针，下一次 `ActionGetMember` 解引用时崩溃。这解释了为什么
`--disable-rendering` 不崩（渲染线程不参与时定时器回调时序不同）、为什么金丝雀
不触发（不是越界写，是同尺寸对象复用）、为什么扩大 MMZ 无效。

**修复**：`PushStack` 对被 push 的对象 atom `incRef`，让栈持有强引用；`PopStack`
保持值拷贝（不 `decRef`），由各指令既有的 `ASATOM_DECREF` 释放栈这份引用。这样
push/pop 与指令的 DECREF 配对，引用计数平衡，对象在栈上静置期间始终存活。

补丁 `Lightspark-AVM1-Stack-Root.patch`，实测：

| 游戏 | 结果 |
| --- | --- |
| 拳皇wing 1.2 | 脚本执行超时（`Script limit error`，AS2 脚本过慢），**与本次崩溃无关，需另查** |
| 死神VS火影 1.6 | `exit=0`（原 `exit=139`），渲染正常 |
| 造梦西游2 升级版 | `exit=0`（原 `exit=139`），渲染正常 |

180 秒内存采样（死火）：30s 926MB → 180s 940MB，增长放缓，**无线性泄漏**；
6 次连续运行后内存归还正常（无跨进程泄漏）。三游戏 × 2 次运行全部 `exit=0`。

> 注：曾尝试在 `PopStack` 里对称 `decRef`，结果两个游戏重新崩溃——因为部分
> 指令 pop 后不 `ASATOM_DECREF`（对象被转移而非释放），对称释放会 double-free。
> 所以保留「只 push incRef、pop 不 decRef、由指令 DECREF 平衡」的非对称方案。

### 对照实验澄清：拳皇wing 不是本次修复的回归

补丁落地后拳皇wing 出现 `Script limit error`（黑屏、fps=0），一度被怀疑是
`PushStack` 的 incRef 引入回归。做了无补丁对照构建（`build/lightspark-control`，
`avm1_interpreter.cpp` 回退 pristine），拳皇wing **同样黑屏 + 脚本超时**：

| 游戏 | 无补丁对照 | 有 AVM1 补丁 |
| --- | --- | --- |
| 拳皇wing 1.2 | 黑屏，脚本超时 | 黑屏，脚本超时 |
| 死神VS火影 1.6 | 崩溃 139 | 正常 exit=0 |
| 造梦西游2 | 崩溃 139 | 正常 exit=0 |

上述对照只能说明撤掉栈补丁仍然超时，不能证明是执行性能问题；2026-11-28
的指令跟踪确认是初始化作用域的变量写入错误，见下节。此前报告它“可玩”也没有
完成菜单及战斗验证。

### 2026-11-28：拳皇wing 初始化变量写错作用域

真机当前版本复现黑屏，20 秒后报 `Script limit error`。Debug 指令跟踪发现
`AVM1:11993` 在偏移 4966–5016 之间循环：读取变量 `\x01` 得到 564，减去
310 后 `ActionSetVariable` 写入 254，但下一次读取依然得到 564，操作数栈也持续增长。
因此不能靠延长超时时间解决。

`AVM1Scope::setVariableByMultiname` 原先跳过所有带 `AVM1GetForInitAction()`
标记的 MovieClip。但 `ActionDefineLocal` 可以先在这个 clip 上创建局部变量，
后续赋值却越过它写到父作用域，读取仍优先读 clip 上的旧值。

补丁 `Lightspark-AVM1-InitAction-Local-Write.patch` 允许更新初始化 clip 上
**已存在**的变量，仍保留对新隐式变量的原有处理。保留 freelist 和操作数栈补丁。

最小 SWF 对照：`DoInitAction` 中先 `var x = 564`，再 `x = x - 310`，
最后 `trace(x)`；原库输出 564，修正版输出 254。此测试必须启用渲染，
`--disable-rendering` 不会执行这段时间轴动作，不能作为通过依据。

拳皇使用独立修复库测试后越过死循环，显示加载画面及“开始”，点击后进入
`KOF-WING v1.2 Update Information`，持续有 FPS 输出。继续进入菜单时曾出现
`GL error 505` 后退出 139。停止 EmulationStation 后单独启动同一修复库，
仍可进入说明页，但继续进入菜单时再次持续报 `GL error 505`，画面缺失。
因此还存在独立的图形资源问题，不能只归因于前端竞争，也不能将进入说明页等同于
完整可玩。设备当前 MMZ 为 384 MiB，Mali `mali_shared_mem_size` 为 512 MiB；
尚未定位具体分配点，未修改内核或显存配置。

死神VS火影、造梦西游2 各使用新库运行 40 秒后发送 TERM，均退出 0；这是启动及
短时运行回归，不代表全流程通关验证。补丁零 fuzz 试应用、增量交叉编译、启动器
测试及构建脚本语法检查通过。设备诊断记录保存在
`/storage/ee/diagnostics/kof-check/`；该轮正式库保留原样，测试结束恢复前端。

### 后续：GLES2 图片格式和实际渲染分辨率

继续逐个跟踪 GL 调用，确认了两个独立问题：

- NanoVG 用 `internalformat=GL_RGBA` 配合 `format=GL_BGRA` 上传图片，
  Mali GLES2 返回 `GL_INVALID_OPERATION`（502），导致 Logo、背景、按钮缺图。
  GLES2 的 BGRA 扩展要求两者都使用 BGRA，见
  [Khronos 扩展规范](https://registry.khronos.org/OpenGL/extensions/EXT/EXT_texture_format_BGRA8888.txt)。
  `Lightspark-GLES2-Texture-Formats.patch` 同时修正 EngineData 的 GLES2
  RGBA/BGRA 上传格式；其他 GL 后端保持原有格式。
- 1080p 下真正报 505 的调用包括仅 192 字节的 `glBufferData`，当时已上传的
  图片合计只有约 6 MiB，不能再归因于一次性加载了几百 MiB 图片。
  极端情况下随后在厂商 `libGLESv2.so + 0xb5c44` 解引用 `0x48` 崩溃。
  分批 `glFinish` 可缓解，但有明显性能代价，且某些批次仍出现 505；仅复用 VBO
  或增加 `glFlush` 也没有可靠解决，因此没有保留这些试验性同步补丁。

此前“`-sc 0.5` 无效”的实验没有实际降低渲染分辨率：参数解析会把小于 1 的值
钳制到 1，Mali SDL 窗口又使用帧缓冲实际尺寸。单独执行 `fbset` 后关闭设备也
无效，因为 HiFB 在最后一个描述符关闭后重新初始化为默认 1080p。

最终启动器在打开 `/dev/fb0` 后保持 FD 8，切换到 **960×540、双缓冲**，
再启动 SDL/EGL。真机日志确认 `Window resized to 960x540`，HiFB 显示输入
`(960,540)`、GP0 输出仍是 `(1920,1080)`，由显示层放大全屏。
播放器正常退出、异常退出或启动器收到终止信号后恢复原始 geometry，期间仍持有
游戏共享锁。`HISTB_FLASH_LOWRES=0` 可禁用该模式。启动器测试覆盖 FD 生命周期、
非零退出码传递、参数保留和信号退出时的模式恢复。
若收到终止信号后播放器关闭卡住，启动器等待最多 8 秒后终止子进程，再恢复
geometry 并返回 143；不会直接杀掉负责恢复模式的父进程。测试包含忽略 TERM 的
模拟播放器。该保护针对外部终止，不能替代游戏自身退出路径的完整验证。

使用格式修正版、没有强制 GPU 同步的独立库，在实际 540p 下已进入
拳皇模式选择主菜单，暂未再出现 505；GPU 内存峰值约 85 MiB。简单页面可达
39 FPS，主菜单约 7 FPS，复杂片头仍可能只有 1–2 FPS；这些不是战斗帧率或
完整可玩的保证。

修正版库和启动器已安装到设备，并同步到本地 `artifacts/overlay/opt/emuelec/`。
原文件备份为设备上的
`/storage/ee/diagnostics/kof-check/liblightspark.original.so.0.10.0` 和
`/storage/ee/diagnostics/kof-check/run-lightspark.original.sh`。

安装版本的死神VS火影、造梦西游2 各运行 40 秒，分别观察到约 13、20 FPS，
未出现 505 或脚本超时。随后对启动器发送 TERM，均按设计返回 143，帧缓冲从
`960,1080` 恢复为 `1920,2160`；这是受控终止和启动回归，不是完整游戏验证。
测试结束已恢复 EmulationStation，临时 debugfs 挂载已移除。

### 性能：矩形遮罩缓存

同一份拳皇 SWF、实际 960×540、日志级别 1 的复杂标题画面对照：

| 配置 | 观察结果 |
| --- | --- |
| 原渲染器，20 秒 | 平均约 1.65 FPS（17 次整数 FPS 报告） |
| 矩形遮罩缓存 | 复杂标题循环约 8–10 FPS；正式启动回归末段记录约 10–12 FPS |

GL 调用跟踪显示，原来大量小图形都会重新上传、绘制同一个矩形遮罩。
`Lightspark-GLES2-RectMask-Cache.patch` 对整条遮罩链都是轴对齐矩形的情况，
在一次 NanoVG flush 内只生成一次矩形交集的 stencil 覆盖，并保留高位 `0x80`；
后续填充只清除低位绕组位。每次 flush 重新判断和生成，矩形动画不会复用旧覆盖。
少于 4 次绘制的小批次保持原路径，避免没有复用收益时增加清理开销。
旋转矩形、三角形、多路径或其他复杂遮罩保持原路径。

这里保留了原来的逐采样覆盖，而不是直接改成整数 scissor：直接裁剪在分数坐标
边缘出现过像素差异。最终缓存实现与原版的静态测试截图在 **518,400 个像素上
完全一致**，包含矩形交集、分数坐标边缘、旋转矩形、三角形、空交集、凹多边形、
半透明叠加及同一形状的多次填充（扩展测试有 141 种输出颜色）。

测试素材由本项目生成，不包含游戏资源：

```sh
python3 port/tests/make-lightspark-mask-fixture.py /tmp/mask-fixture.swf
# 两个版本在真机 960×540、32 位 framebuffer 上运行同一静态素材，稳定后各抓一帧。
python3 port/tests/compare-lightspark-mask-pixels.py reference.raw candidate.raw
```

比较器忽略帧缓冲末尾的页对齐填充，并拒绝空白参考图。默认启动日志也改为 INFO
（`--log-level 1`），避免持续输出 CALLS；需要诊断时可以额外传 `--log-level 3`。
标题画面数据不代表完整对战帧率，实体键盘和战斗仍需单独验证。

最终正式库已安装，三个游戏均完成启动回归（拳皇约 35 秒，另外两款各 40 秒），
未见 505、脚本超时或崩溃。受控终止均返回 143，帧缓冲均从 `960,1080` 恢复为
`1920,2160`，测试结束恢复 EmulationStation。库和启动器也已同步到本地 overlay。
本轮记录、截图以及优化前备份在设备 `/storage/ee/diagnostics/kof-perf/`。

后续在同一标题场景测试了复杂遮罩链缓存和位图专用着色器。前者与当前版均约
10.7 FPS，后者为 10.3 FPS、对应当前版为 10.5 FPS，未测出稳定收益，均未纳入
正式库。上述对照使用相同的 35 秒启动和鼠标输入流程，取末段 10 次 FPS 报告。

## 仍未验证的部分

- **声音**：真实游戏音效和声道尚未做听感验证。
- **输入和战斗**：远程鼠标输入已验证可进入拳皇主菜单；实体键盘和完整对战仍待验证。
- **手柄映射**：如上，未实现。
- **复杂游戏**：当前设备 MMZ 为 384 MiB，具体瓶颈要按调用跟踪分析，不能仅根据
  SWF 文件大小判断是否耗尽显存。更大场景的性能、稳定性和长期内存增长尚未验证。

打包不包含任何 SWF 游戏；测试用的 SWF 来自 Lightspark 上游测试语料，只存在于
构建机的 `cache/`，不进镜像也不进发布包。
