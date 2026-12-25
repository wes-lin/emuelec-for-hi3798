# SSH 登录（Dropbear）

本移植用 Dropbear 提供 SSH，启动入口为 `/etc/init.d/S82dropbear`，
板级策略在 `/etc/default/histb-ssh`，前端开关后端为 `/usr/bin/histb-ssh`。

默认开发账号：`root` / `emuelec`（构建时由
`port/integration/configure-root-account.sh` 写入；可用
`HISTB_ROOT_PASSWORD_HASH` 换成自己的哈希，或设为 `!` 锁定）。
首次登录后请立刻运行 `passwd` 改掉公开密码。

## 开关与策略

两道独立闸门必须同时放行，SSH 才会监听：

| 闸门 | 位置 | 默认 |
| --- | --- | --- |
| 板级策略 | `/etc/default/histb-ssh` 的 `HISTB_ENABLE_SSH` | `1` |
| 玩家开关 | `emuelec.conf` 的 `ee_ssh.enabled` | 未设置时按放行处理 |

`ee_ssh.enabled` 由 EmulationStation 的 `ENABLE SSH` 开关写入。键**不存在**
表示玩家从没动过开关，此时只看板级策略——所以全新镜像开机即可 SSH 登录。
把板级策略设成 `0` 后，前端开关也无法再打开 SSH，这是有意设计。

```sh
histb-ssh status     # policy/configured/state/port
histb-ssh enable     # 立即启动（不写 emuelec.conf）
histb-ssh disable    # 立即停止
```

## 已知故障：端口 22 连不上，但其他端口正常

**现象**：`netstat -lntp` 里 `0.0.0.0:22` 正常 LISTEN，设备自己
`nc 127.0.0.1 22` 或 `nc <自己的局域网IP> 22` 都能拿到
`SSH-2.0-dropbear_...` 横幅，但**任何外部客户端**连接都是裸 SYN 超时；
同一时刻 445（Samba）、1234、23（telnetd）都正常。

**根因**：Dropbear 从 **2022.82** 起默认给 SSH 流量打 DSCP 标记。
交互/tty 会话以及**握手阶段的数据包**被标记为 AF21（`IP_TOS = 0x48`）：

```c
/* src/netio.c, dropbear */
if (prio == DROPBEAR_PRIO_LOWDELAY)
    val = 0x48;   /* IPTOS_DSCP_AF21 */
setsockopt(sock, IPPROTO_IP, IP_TOS, &val, sizeof(val));
```

上游 CHANGELOG 2022.82 条目：

> `>> Use DSCP for QoS traffic classes. Priority (tty) traffic is now set to
> AF21 "interactive". Previously TOS classes were used...`

不少交换机/路由器/AP 会对**未知 QoS 等级**的帧做丢弃或降级。此时服务端
完全正常（监听、本机自连、SYN-ACK 都在发，`/proc/net/snmp` 的
`RetransSegs` 持续暴涨），但 SYN-ACK 带 `0x48` 标记，在链路上被丢掉，
客户端只看到超时。这也解释了为什么**只有 22 受影响**：Samba、telnetd、
游戏串口服务都不打 DSCP。

**排查判据**（同端口换程序对照，最直接）：

```sh
# 停掉 dropbear，用不打 DSCP 的 nc 占同一端口
/etc/init.d/S82dropbear stop
nc -l -p 22 -e /bin/sh &
# 外部客户端此时能连  → 说明端口/防火墙没问题，是 dropbear 的标记被丢
```

同时可在设备上看重传暴涨：

```sh
awk '/^Tcp:/{getline; print "RetransSegs="$11}' /proc/net/snmp
netstat -an | grep SYN_RECV
```

**修复**：启动时加 `-z` 关闭 QoS 标记。`-z` 正是上游在 **2022.83** 补的
逃生开关，CHANGELOG 写得很明确：

> `Add '-z' flag to disable setting QoS traffic class. This may be necessary
> to work with broken networks or network drivers, exposed after changes to
> use AF21 in 2022.82`

本移植已在 `S82dropbear` 里固定：

```sh
"${DROPBEAR}" ${PASSWORD_ARGS} -z -P "${PID_FILE}" \
  -r "${HOST_KEY}" -p "${BIND_ADDRESS}:22"
```

`port/tests/test-fullflash-config.sh` 会断言 `-z` 存在，缺失即构建失败。

**不想改镜像时的临时绕过**：在客户端或路由器侧放行 AF21（`0x48`）标记，
或让流量绕开做 QoS 策略的那一跳。注意 `HISTB_SSH_BIND_ADDRESS` 只能改
绑定地址，**不能换端口**（`S82dropbear` 里端口固定为 22），所以“换端口规避”
需要改脚本或自行在前端之外另起一个 dropbear 实例。

## 排错

```sh
cat /tmp/histb-ssh.log          # 启动/开关动作日志
histb-ssh status                # 策略、配置、运行态
netstat -lntp | grep :22        # 是否监听
nc -w 3 127.0.0.1 22            # 本机能否拿到 banner
```

- `state=disabled` 且 `policy=allowed`：看 `ee_ssh.enabled` 是否为 `0`。
- `policy=blocked`：`/etc/default/histb-ssh` 里 `HISTB_ENABLE_SSH=0`。
- 监听正常但外部超时：先按上面的 DSCP 判据排查，确认 `-z` 在启动命令行上。

## 与 Samba 的关系

两者独立。Samba 的 445 不受 DSCP 影响，但**默认关闭**；公开镜像首次启用时会用
镜像内预置的初始 NT 哈希自动生成 Samba 账户，不需要先手动设密码，详见
[SAMBA.md](SAMBA.md)。
重刷 TF 卡会清空 `/storage`，Samba 账户数据库随之消失，需要重新设置；
SSH 账户在 rootfs 里，不受重刷影响。
