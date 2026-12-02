# Samba 文件共享（HiSTB）

本移植使用 BusyBox init，不依赖 systemd。后端为 `histb-samba`，启动入口为
`S94histb-samba`；EmulationStation 的 EmuELEC 设置增加 `ENABLE SAMBA FILE SHARING`
开关，保存 `ee_samba.enabled=1/0`。默认关闭。开关启停失败时不保存新状态。

## 访问与认证

- Windows 地址：`\\EMUELEC` 或 `\\设备IP`，TCP 445。
- `nmbd` 提供 UDP 137/138 的 NetBIOS 名称服务，与 Samba 开关、开机策略联动。
  需要同一广播局域网且客户端允许 NetBIOS 名称解析；未添加 WS-Discovery。
  不参与主浏览器选举、不提供 WINS 服务，也不开放 TCP 139。
- 最低 SMB2，不支持 SMB1、匿名和 guest 访问，不需要开启 Windows 的不安全来宾登录。
- SMB 用户为 `root`，密码数据库独立于 SSH 登录密码。
- 在设备运行 `histb-samba password` 为共享账户设置密码（交互输入，不写入命令行）。
- 设置密码后，才可以在前端开启 Samba；没有账户时开启失败并显示错误。
- 共享：`roms`（含 BIOS）、`savefiles`、`savestates`、`screenshots`。
- 不共享系统根目录、SSH 密钥、网络密码、Samba 私有目录；不跟随共享中的符号链接。
- 只用于可信局域网，不应把 445 端口转发至互联网。

## 状态与排错

```
histb-samba status
histb-samba enable
histb-samba disable
```

命令行 enable/disable 仅改变本次服务状态；开机策略由前端保存的
`ee_samba.enabled` 决定。板级 `/etc/default/histb-samba` 可设置
`HISTB_ENABLE_SAMBA=0` 强制禁止开启。

持久状态、密码数据库与日志位于 `/storage/ee/samba`，运行时配置和 PID
位于 `/var/run/histb-samba`。密码数据库目录权限为 0700。

## 构建

Samba 作为独立交叉编译组件接入 `port/build-all.sh`，前端两个受支持版本
均在原有 HiSTB 补丁后调用 `port/components/patch-es-samba.py` 加菜单。
不使用来历不明的预编译服务程序，也不修改现有游戏或存档。

当前固定 Samba 4.24.9，源码 SHA-256 为
`05e52197edd036546ea0d3d586ab54d9fd3968be441ef4228db9488c5f8c210f`。
首次下载已用官方发布公钥校验该版本的分离签名。源码地址：
https://download.samba.org/pub/samba/stable/samba-4.24.9.tar.gz 。
加密依赖 GMP、Nettle、GnuTLS 为独立静态构建，不替换系统公共加密库。
链接必须使用 `--exclude-libs,ALL` 隐藏静态库符号，避免多个 Samba 私有
共享库之间的 ASN.1 符号抢占；设备上需要验证 GnuTLS 初始化及 testparm，
不能只以成功编译或 `smbd --version` 为验收标准。
交叉构建宿主需提供 QEMU 用户态及 binfmt（运行该版本内置的代码生成器）。

本地契约测试：

```
python3 port/tests/test-samba-backend.py
```
