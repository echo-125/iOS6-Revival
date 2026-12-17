# DEV_AND_TESTING — 构建、部署、自测与 URL Scheme 手册

## 1. 构建与门禁（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
```
- 通过标准：`VERIFY PASSED: five gates green`；正式版 `build_mode=0 PPAutotestRunner=0 trigger=0`。
- 构建日志：`.theos/build-autotest-0.log` / `-1.log`（每次构建重建）。

## 2. 部署
```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW="<设备 root 密码>"
bash scripts/deploy.sh
```
- 脚本使用 `sshpass` + 旧算法：`KexAlgorithms=+diffie-hellman-group1-sha1`、`HostKeyAlgorithms=+ssh-rsa`、`PubkeyAcceptedAlgorithms=+ssh-rsa`、`ConnectTimeout=25`。
- 部署后 `su mobile -c /usr/bin/uicache`，`/usr/bin/uiopen 'piliplus://'` 拉起。
- 设备日志 `/var/mobile/PiliPlusIOS6.log`；崩溃 `/var/mobile/Library/Logs/CrashReporter/PiliPlusIOS6_*.plist`；trigger `/var/mobile/piliplus_autotest.trigger`。

## 3. 自测模式
```bash
bash scripts/autotest.sh <mode>
```
| 模式 | 内容 |
|---|---|
| `proto` / `poc` | 离线协议冒烟 / 在线播放 PoC。 |
| `phase1a` | 播放内核、详情、评论、空间、全屏/倍速/Seek。 |
| `phase1b` | 首页 4 频道、搜索、布局、设置、缓存。 |
| `phase2` | 多账号、TV QR、动态、个人只读、心跳。 |
| `phase3` | URL Scheme、压力/路线回归。 |
| `bugfix` | 登录态 19 项回归（起播、按钮、全屏、20s 监控、崩溃差量）。 |
| `switch5` | 原地复用连切 5 视频：RSS 曲线、栈深、active、dealloc。 |
| `hotstart` | 同视频二次打开热起播 + `bytes=0-1`。 |
| `failover` | 注入首路线失败，验证 ≤8s 切备用路线。 |
| `qn80` | 登录态 Route C `qn=80` 只读探针（两 BV）。 |
| `p1` | P1/P2 逐项：设置/缓存淘汰/meta/日期/评论头栏/竖横屏清晰度/CDN 测速。 |
| `screens` | 抓取登录态 10 屏（`/var/mobile/piliplus_shots/`）。 |

## 4. URL Scheme
```text
piliplus://video/<bvid>
piliplus://search?q=<encoded>
piliplus://space/<mid>
piliplus://settings
piliplus://me
piliplus://dynamics | piliplus://feed
piliplus://home
```

## 5. 常见排查
- `-12935`：缓存短 206；检查 Range 是否完整覆盖。
- `-11819`：旧 AVPlayer 状态粘连；确认失败时 `resetPlayerInstance` + generation。
- 请求 60s 超时：检查 CURLSH 锁是否递归、是否误共享 `SSL_SESSION`。
- 主线程卡顿：看 `DETAIL_REBUILD_MS`；相关推荐应分批渲染。
- 空间接口 `-1/-352`：匿名限流；UI 显示可点击重试，勿无限重试。
