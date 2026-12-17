# DEV_AND_TESTING — 构建、部署、自测与 URL Scheme 手册

## 1. 构建与门禁（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
```
- 通过标准：`VERIFY PASSED: five gates green`；正式版 `build_mode=0 PPAutotestRunner=0 trigger=0`；自测版 `build_mode=1 PPAutotestRunner=2 trigger=1`；`control Version=1.2.0  Info.plist CFBundleShortVersionString=1.2.0`。
- 构建日志：`.theos/build-autotest-0.log` / `-1.log`（每次构建重建）。
- 资源生成与像素门禁（Windows Python + Pillow）：`python scripts/make_assets.py`，末尾自动执行 `verify_fullscreen_glyphs()`，校验 `player_fullscreen_{white,pink}[@2x].png` 四边中点 `alpha==0`、臂长/边长 25%–28%、缺口 ≥40%；不通过会抛 `AssertionError`。

## 2. 部署
```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW="<设备 root 密码>"
bash scripts/deploy.sh
```
- 脚本使用 `sshpass` + 旧算法：`KexAlgorithms=+diffie-hellman-group1-sha1`、`HostKeyAlgorithms=+ssh-rsa`、`PubkeyAcceptedAlgorithms=+ssh-rsa`、`ConnectTimeout=25`。
- 部署后 `su mobile -c /usr/bin/uicache`，`/usr/bin/uiopen 'piliplus://'` 拉起。
- 设备日志 `/var/mobile/PiliPlusIOS6.log`；崩溃 `/var/mobile/Library/Logs/CrashReporter/PiliPlusIOS6_*.plist`；trigger `/var/mobile/piliplus_autotest.trigger`；账号 `/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`（**只允许核对元数据/哈希，禁止读取内容或覆盖**）。
- 设备 BusyBox `sh` 无 `tail/head/ps/strings/md5sum/wc`：查看日志先 `cat` 到本地再筛选；进程/前台确认用 `launchctl list | grep -i piliplus` 与日志 `=== launch ===/becameActive`；文件哈希用 `openssl md5`。

## 3. 自测模式
```bash
bash scripts/autotest.sh <mode>
```
| 模式 | 内容 |
|---|---|
| `proto` / `poc` | 离线协议冒烟 / 在线播放 PoC。 |
| `phase1a` | 播放内核、详情、评论、空间、全屏/固定 1.0x/Seek。 |
| `phase1b` | 首页 4 频道、搜索、按频道布局、设置、缓存。 |
| `phase2` | 多账号、TV QR、动态、个人只读、心跳（未读通知已移除，不再调用 `/x/msgfeed/unread`）。 |
| `phase3` | URL Scheme、压力/路线回归。 |
| `bugfix` | 登录态 19 项回归（起播、按钮、无倍速校验、全屏、20s 监控、崩溃差量）。 |
| `switch5` | 原地复用连切 5 视频：RSS 曲线、栈深、active、dealloc。 |
| `hotstart` | 同视频二次打开热起播 + `bytes=0-1`。 |
| `failover` | 注入首路线失败，验证 ≤8s 切备用路线。 |
| `qn80` | 登录态 Route C `qn=80` 只读探针（两 BV）。 |
| `p1` | P1/P2 逐项：设置/缓存淘汰/meta/日期/评论头栏/竖横屏清晰度/CDN 测速/44pt 热区。 |
| `v120` | v1.2.0 Stage 2 专项 41 项：维度解析与 `rotate`、竖屏详情/正向全屏/清晰度菜单/退出/原地连播、HUD 标签 clear 与不重叠、全屏图标中点像素、看门狗 seek/后台、我的页清理、5 开关独立持久化/旧键迁移/首页即时渲染、默认 360P/256 MB/128 MB、表情回退、圆形头像位图与零 layer 圆角、缓存 7 项记账/无锁 I/O。 |
| `screens` | 抓取登录态 18 屏（`/var/mobile/piliplus_shots/`），含 `04b_video_loading_hud`、`10b_settings_channel_layout`、`11_portrait_video_detail`、`12_portrait_fullscreen_upright`、`12b_portrait_fullscreen_quality_menu`、`13_channel_recommend_double`、`14_channel_ranking_single`。 |

- 宿主辅助：`.theos/runmode.sh <mode>` 运行并把 `autotest.log/result/host.txt` 归档到 `.theos/evidence/v1.2.0/mode_<mode>/`；`.theos/run.sh <cmd...>` 加载设备密钥后执行命令。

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
- 主线程卡顿：看 `DETAIL_REBUILD_MS`；相关推荐应分批渲染；缓存锁内不得有磁盘 I/O。
- 竖屏视频被当横屏：确认 `viewInfoForBVID:` 返回的 `dimension` 字段；`AVPlayerItem.tracks` 在 iOS 6 是 `AVPlayerItemTrack`，必须取 `.assetTrack`。
- 加载白块：检查是否有 `UILabel` 未显式 `clearColor`（iOS 6 默认白底）；全部走 `PPPlayerStatusHUD`。
- 空间接口 `-1/-352`：匿名限流；UI 显示可点击重试，勿无限重试。
- `switch5` Δ 超标：先看 `SWITCH5_STEP` 的 `vcache` 列，若在途缓存积压抬升 RSS 检查 `_queuedStoreBytes` 上限与乱序过滤是否生效。
