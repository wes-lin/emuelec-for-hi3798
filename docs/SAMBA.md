# Samba 文件共享（HiSTB）

本移植使用 BusyBox init，不依赖 systemd。后端为 `histb-samba`，启动入口为
`S94histb-samba`；EmulationStation 的 EmuELEC 设置增加 `ENABLE SAMBA FILE SHARING`
开关，保存 `ee_samba.enabled=1/0`。默认关闭（服务不监听）。使用公开开发版
默认密码的镜像内置账户种子，首次打开开关不需要先手动设密码。

## 访问与认证

- Windows 地址：`\\EMUELEC` 或 `\\设备IP`，TCP 445。
- `nmbd` 提供 UDP 137/138 的 NetBIOS 名称服务，与 Samba 开关、开机策略联动。
  需要同一广播局域网且客户端允许 NetBIOS 名称解析；未添加 WS-Discovery。
  不参与主浏览器选举、不提供 WINS 服务，也不开放 TCP 139。
- 最低 SMB2，不支持 SMB1、匿名和 guest 访问，不需要开启 Windows 的不安全来宾登录。
- SMB 用户为 `root`。公开镜像首次启用时使用与系统 root 相同的**初始密码**；
  启用后两边独立维护，不会自动同步。
- 共享：`roms`（含 BIOS）、`savefiles`、`savestates`、`screenshots`。
- 不共享系统根目录、SSH 密钥、网络密码、Samba 私有目录；不跟随共享中的符号链接。
- 只用于可信局域网，不应把 445 端口转发至互联网。
- 生成配置使用 `create mask = 0755` / `directory mask = 0755`：Samba 默认把 DOS
  archive 属性映射为属主可执行位，从 Windows 复制进 `ports/` 的 `.run`、`.sh`
  和游戏引擎因此保留 `+x`。若仍遇到 Ports 报 `port entry is not executable`，
  在设备上执行 `chmod 755` 修复该入口文件即可。

## 账户：初始密码与运行时修改

公开构建把 `root` 的开发密码（默认 `emuelec`）在构建时换算成 Samba 需要的
**NT 哈希**，写入镜像的 `/etc/samba/root-nt-hash`。首次启用 Samba 时，
`histb-samba` 发现密码库缺失就用它自动生成
`/storage/ee/samba/private/smbpasswd`。已有非空密码库时直接使用，重启、重新
启用不会把运行时密码覆盖为默认值。

为什么必须预置而不能运行时推导：`/etc/shadow` 里只有 sha512crypt 哈希，
它是单向的，无法从中得到 Samba 需要的 NT 哈希（`MD4(UTF-16LE(密码))`）。
当前构建只知道公开开发密码的明文；自定义密码应由维护者在设备上交互设置。

自定义密码时不会预置：如果你用 `HISTB_ROOT_PASSWORD_HASH` 提供了自己的哈希
（或设成 `!` 锁定），构建无法得知明文，此时镜像**不含**种子文件，需要按下面的
交互方式设置。

改密码：

```sh
histb-samba password      # 交互输入，覆盖当前 SMB 密码（不影响 SSH 登录）
```

注意 `histb-samba password` 改的只是 SMB 侧密码；想让两者继续一致，
应同时用 `passwd` 改系统密码，并在设备上重跑一次 `histb-samba password`。
重刷或其他操作若让 `/storage` 中的密码库丢失，下一次启用会使用当前镜像内的
种子（公开构建是 `emuelec`），不会读取你之前用 `passwd` 设置的密码。
自定义或锁定系统 root 密码的构建没有种子，应在首次启用前运行
`histb-samba password`；设置 SMB 密码不会解锁系统 root 登录。

## 状态与排错

```
histb-samba status
histb-samba enable
histb-samba disable
```

命令行 enable/disable 仅改变本次服务状态；开机策略由前端保存的
`ee_samba.enabled` 决定。板级 `/etc/default/histb-samba` 可设置
`HISTB_ENABLE_SAMBA=0` 强制禁止开启。

Samba 走 TCP 445，**不受 Dropbear 的 DSCP 问题影响**；如果 SSH 连不上而
Samba 正常，按 [SSH.md](SSH.md) 排查。

持久状态、密码数据库与日志位于 `/storage/ee/samba`，运行时配置和 PID
位于 `/var/run/histb-samba`。密码数据库目录权限为 0700。

## 构建

Samba 作为独立交叉编译组件接入 `port/build-all.sh`。当前只支持一个固定版本的
EmulationStation（`port/components/build-emulationstation.sh`），在其原有 HiSTB
补丁顺序之后调用 `port/components/patch-es-samba.py` 加入菜单。
不使用来历不明的预编译服务程序，也不修改现有游戏或存档。

当前固定 Samba 4.24.9，源码 SHA-256 为
`05e52197edd036546ea0d3d586ab54d9fd3968be441ef4228db9488c5f8c210f`。
首次下载已用官方发布公钥校验该版本的分离签名。源码地址：
https://download.samba.org/pub/samba/stable/samba-4.24.9.tar.gz 。
加密依赖 GMP、Nettle、GnuTLS 为独立静态构建，不替换系统公共加密库。
链接必须使用 `--exclude-libs,ALL` 隐藏静态库符号，避免多个 Samba 私有
共享库之间的 ASN.1 符号抢占；设备上需要验证 GnuTLS 初始化及 testparm，
不能只以成功编译或 `smbd --version` 为验收标准。
交叉构建使用 GNU/Linux 宿主工具（包括原生 GCC、GNU Make、GNU tar、Bison、
Flex、Python 3 和 `pkg-config`，见[宿主依赖](BUILD.md#宿主依赖)）。还需
安装 QEMU 用户态及 binfmt 支持（Ubuntu 示例：`qemu-user qemu-user-binfmt`），
确认 binfmt 已启用且能执行目标 ABI。Samba 用目标编译器构建部分 Heimdal 代码生成器，
然后在宿主运行它们；只安装交叉编译器或把 QEMU 放到 PATH 不够。

本地契约测试：

```
python3 port/tests/test-samba-backend.py
```
