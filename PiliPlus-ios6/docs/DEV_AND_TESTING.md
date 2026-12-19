# DEV_AND_TESTING — 构建、部署、自测与 URL Scheme 手册

## 1. 构建与门禁（WSL2）
```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
python scripts/make_assets.py                                        # Windows Python + Pillow 生成图标/搜索位图并自检
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
```
- 通过标准：`VERIFY PASSED: five gates green`；正式版 `build_mode=0 PPAutotestRunner=0 trigger=0`；自测版 `build_mode=1 PPAutotestRunner=2 trigger=1`；`control Version=1.4.3  Info.plist CFBundleShortVersionString=1.4.3`、`CFBundleVersion=12`。
- 构建日志：`.theos/build-autotest-0.log` / `-1.log`（每次构建重建）。
- 资源：`python scripts/make_assets.py`（Windows Python + Pillow）生成新 iOS 6 玻璃图标（4× 超采样 + LANCZOS，57/114/29/58 + 512 预览）、12 组搜索位图（@1x/@2x）、tab/播放器图形，并自动执行 `verify_fullscreen_glyphs()` 与 `verify_app_icons()`。
- 图标额外门禁（v1.3.2 引入，v1.4.3 当前值）：`.app` 内图标 IHDR 像素 = `57x57 / 114x114 / 29x29 / 58x58`；`UIPrerenderedIcon=true` 与 `CFBundleIcons` 计数均为 0；4 个 `CFBundleIconFiles`；`CFBundleVersion=12`；12 组搜索资源 `@1x + @2x` 齐全；deb 内真实 App 必须位于 `/var/mobile/LegacyApps/PiliPlusIOS6.app`，且 `postinst` 创建 `/Applications/PiliPlusIOS6.app` 软链（详见 `verify.sh` 输出）。
- 注意：`grep -E ... | head` 管道会让失败退出码被 `head` 吞掉；脚本串接时用 `set -o pipefail` 或先直接跑 `build.sh` 再判断输出。
- 清理后 `.theos/obj/_` 等构建中间目录已删除；再次构建会重新生成，收尾时可按 `HANDOFF.md` §5 清单再次清理（保留 `evidence/v1.3.2` 与两份历史性能报告）。

## 2. 部署
```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW="<设备 root 密码>"
bash scripts/deploy.sh
```
- SSH 旧算法：`KexAlgorithms=+diffie-hellman-group1-sha1`、`HostKeyAlgorithms=+ssh-rsa`、`PubkeyAcceptedAlgorithms=+ssh-rsa`、`ConnectTimeout=25`；`sshpass`。
- 部署后 `su mobile -c /usr/bin/uicache`，`/usr/bin/uiopen 'piliplus://'` 拉起。
- 设备日志 `/var/mobile/PiliPlusIOS6.log`；崩溃 `/var/mobile/Library/Logs/CrashReporter/PiliPlusIOS6_*.plist`；trigger `/var/mobile/piliplus_autotest.trigger`；结果 `/var/mobile/PiliPlusIOS6.autotest.result`；账号 `/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`（**只允许核对元数据/哈希，禁止读取内容或覆盖**）。
- 设备 BusyBox `sh` 没有 `tail/head/ps/strings/md5sum/wc/pgrep`：查看日志先 `cat` 回本地再筛；前台确认用 `launchctl list | grep -i piliplus`（输出 `UIKitApplication:com.piliplus.ios6[...]`）与日志 `=== launch ===`/`becameActive`；哈希用 `openssl md5`。
- 所有产物写入 `.theos/evidence/<version>/`（gitignored）。

## 3. 自测模式
```bash
bash scripts/autotest.sh <mode>
```
| 模式 | 内容 |
|---|---|
| `proto` / `poc` | 离线协议冒烟 / 在线播放 PoC。 |
| `phase1a` / `phase1b` / `phase2` / `phase3` | 旧阶段回归（部分依赖早期口径，非当前验收主矩阵）。 |
| `bugfix` | 登录态 19 项回归（起播、按钮、无倍速校验、全屏、20s 监控、崩溃差量）。 |
| `switch5` | 原地复用连切 5 视频：RSS 曲线、栈深、active、dealloc。 |
| `hotstart` | 同视频二次打开热起播。 |
| `failover` | 注入首路线失败，验证 ≤8s 切备用路线。 |
| `qn80` | 登录态 Route C `qn=80` 只读探针。 |
| `p1` | P1/P2 逐项：设置/缓存淘汰/meta/日期/评论头栏/竖横屏清晰度/CDN 测速/44pt 热区。 |
| `v120` | v1.2.0 专项 41 项：维度解析、竖屏详情/全屏/菜单、HUD clear、全屏图标像素、看门狗、我的页、按频道排版、默认 360P/256MB/128MB、缓存记账/无锁 I/O（emoji 断言在 v1.2.1 更新为去表情码口径）。 |
| `v121` | **v1.2.1 专项 34 项**：①清晰度三态真实点击切换（竖屏详情 360→720 / 横屏全屏 720→360 / 竖屏全屏 360→720，hitTest+selectedQN+HUD+进度保持）；②评论表情码剔除（emote 字典/兜底/纯表情/普通方括号保留/真实主评论与楼中楼）；③播放按钮 clearColor 且 ≥44pt/无 pill；④稍后再看 API 真实条数 + 列表渲染 + 下拉刷新真实请求 + 失败重试 + 点条目播放；⑤UP 空间排序（pubdate/click 请求记录、32pt 条、44pt 按钮、清空+overlay+防抖）；⑥空输入默认词搜索（按钮 + 键盘回调、enablesReturnKeyAutomatically=NO）；⑦热搜前10 + 完整榜单按钮（无 footer）+ 二级页 51 条 + 粉色导航栏 + 点词返回搜索；⑧搜索发现 2 列渲染 + 换一换 + 点词搜索。 |
| `v132` | **v1.3.2 专项 15 项 + 5 项基础 = 20 项**：①落地页加载（hot=10, discover=12）；②48 pt 白色搜索栏/胶囊底图/放大镜/58×44 搜索按钮/中心对齐/粉色粗体/占位符/表 y=48；③`#F4F4F4` 画布 + 3 个 54 pt 卡片头（白卡/边线/无系统分隔线）；④历史流式胶囊（3 行 7 枚、44 pt 可点、`#333` 13 pt、PNG 胶囊、长词尾部省略、无圆角 layer、清空 44 pt、行高=行数×44）；⑤点历史胶囊搜索；⑥发现 2 列等宽 135×44、列距 10、`换一换` 92×44 + 图标可命中；⑦点发现词搜索；⑧热搜 1–10 配色/粗体/微标/右对齐（badgeX=270）、40 pt 行高、词条不重叠；⑨入口 `查看完整榜单 ›` 296×44 可命中；⑩推入榜单页 51 条；⑪榜单行配色/置顶微标/箭头对齐（badgeX=256, arrowX=288）/行高 44；⑫下拉刷新重载；⑬零离屏圆角审计（459 视图 = 0）；⑭包内 4 尺寸图标像素 57/114/29/58；⑮plist 版本/构建号/`UIPrerenderedIcon=0`（该键在 iOS 6 上会禁用 SpringBoard 圆角遮罩）/4 图标声明。截图：`20_v132_search_landing_history`、`20b_v132_search_landing_discover`、`20c_v132_search_landing_hot_top`、`20d_v132_search_landing_hot_bottom`、`21_v132_search_results`、`22_v132_hot_rank`。 |
| `perf` | 性能基准：30 张真实图片冷/磁盘热、双列首页首屏 6 张体感与滚动回顶；360P/720P 冷/热起播、Seek、原生切集、观看 4 秒后预测切集、内存警告释放断言（图片 RAM/视频 RAM 归零与 RSS）。 |
| `netprobe` | 强制 `Connection: close` 的 API/图片域新 TLS 握手微基准（仅实验诊断）。 |
| `hostprobe` | 10 个真实封面路径 × i0/i1/i2 可用性和内容一致性探测（仅实验诊断）。 |
| `screens` | 证据抓取（24 张，`/var/mobile/piliplus_shots/`）：在 v1.2.0 的 18 张基础上追加 `04c_video_720p_nopill`、`15_watch_later`、`16_search_home_landing_top`、`16b_search_home_hot_top10`、`17_hot_rank`、`18_space_sort_click`；抓取前清空本地搜索历史以使搜索发现区块在首屏完整可见。 |

- 宿主辅助脚本：清理前位于 `.theos/`（gitignored），v1.3.2 收尾已按清单删除临时脚本；需要时按同样模式重写（加载 `MorningHubIOS6/.mh_secrets` 后 `export DEVICE_IP DEVICE_PW`，调用 `scripts/autotest.sh <mode>`，将 `evidence/{autotest.log,autotest.result,crash-*.txt}` 归档到 `.theos/evidence/v1.3.2/mode_<mode>/`）。`AUTOTEST_MAX_WAIT` 默认 600。
- 模式执行串（v1.3.2）：`for m in v132 v121 bugfix switch5 v120 screens; do bash scripts/autotest.sh $m; done`（或逐个用上面的归档脚本）。v132 约 10 s，v121 约 40 s，bugfix 约 45 s，switch5 约 40 s，v120/screens 各 20–60 s（受真机网络波动影响）。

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
- `-12935`：缓存短 206；确认只完整覆盖才回 206。
- `-11819`：旧 AVPlayer 状态粘连；失败时 `resetPlayerInstance` + generation。
- 请求 60s 超时：CURLSH 锁是否递归、是否误共享 `SSL_SESSION`。
- 清晰度点了没反应：先确认 `PPQualityMenuView -rowTapped:` 是否在 `removeFromSuperview` 前 retain self/复制回调；然后看 `DETAIL_START qn=64` 是否出现（出现即回调已触发）。日志关键字：`DETAIL_START qn=…`、`DETAIL_ROUTES`、`DETAIL_READY label=…`。
- 竖屏视频被当横屏：看 `viewInfoForBVID:` 的 `dimension`；`AVPlayerItem.tracks` 在 iOS 6 是 `AVPlayerItemTrack`，必须取 `.assetTrack`。
- 稍后再看空：看 `V121_WATCH_LATER api count=… code=…`；`code=-101` 为未登录；`code=-400` 通常为参数缺失（必须带 `pn/ps/viewed/key/asc/need_split/web_location=333.881` 且 WBI 签名）；确认 `toViewLastAPICode`。
- 下拉刷新没反应：列表是否 `alwaysBounceVertical=YES`；`_loading` 是否卡在 YES（v1.2.1 有 `_pendingReload` 机制）；`UIRefreshControl` 是否 `endRefreshing`。
- 搜索发现/热搜为空：这两种接口都可能受匿名风控，UI 有回退/重试：首页热搜回退到 `s.search.bilibili.com/main/hotword`；发现 `换一换` 可重新请求。
- 主线程卡顿：看 `DETAIL_REBUILD_MS`；缓存锁内不得有磁盘 I/O。
- `switch5` Δ 超标：看 `SWITCH5_STEP` 的 `vcache` 列与 `_queuedStoreBytes` 上限。

## 6. v1.3.0 / v1.3.1 性能证据（清理后仅保留文字报告）
- `.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`（原始 3 轮 A/B 日志、负收益实验日志等大目录已按 v1.3.2 收尾清理删除；报告中保留口径、数据表与取舍清单）。
- `.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`（同上；3 轮中位数、回退实验、回归结果与封版包元数据保留在报告内）。

## 7. v1.3.2 证据（保留，`.theos/evidence/v1.3.2/`）
- `PiliPlusIOS6_v1.3.2_contact_sheet.png`（2788×2396，8 格）、`icon_preview_512.png`、`icon_preview_512_square.png`。
- `screens/`：30 张单屏原图（`20*`、`21*`、`22*` 为 v132 专项 6 张；`01…18` 为 screens 回归 24 张）。
- `mode_{v132,v121,bugfix,switch5,v120,screens}/`：各模式 `autotest.log/autotest.result/host.txt/crash-before.txt/crash-after.txt`。
- `verify_release.txt`、`verify_autotest.txt`、`release.sha256`、`autotest.sha256`、`V1_3_2_REPORT.md`。
- `PiliPlusIOS6_1.3.2_release.deb`（与 `packages/` 正式包同哈希 2,312,716 B）。
- `device_release.log`、`device_after_release.txt`、`device_accounts_before_release.txt`、`device_accounts_after_release.txt`、`device_crash_before_release.txt`、`device_crash_after_release.txt`、`device_app_log.txt`、`device_app/`（从设备拉回的 4 个图标 + `Info.plist`，主机侧校验尺寸/哈希/预渲染标记）。

## 11. v1.4.0 直播自测模式

| 模式 | 断言数 | 覆盖 |
|---|---:|---|
| `live_home` | 30 | 默认标签条（21 项/39 pt）、双列默认、设置单/双列开关、标签切换房间归属、**左卡/右卡/单列点击 roomID+标题一致性**、标签 A→B 快切防串台、全部分类 14 大类/502 子分类、子分类列表、播放页无底栏/无 PoC 文案/零离屏圆角、`avplayer_layers=1`、`seed_hits=1`、`seq_regress=0`、默认最低画质、清晰度浮层竖/横屏、退出回收 |
| `live_poc` | 16 | 起播分段耗时、60 s 稳态、连切 3 房、退出与 VOD 缓存零写入、seed 一次性（=尝试次数）、序列单调、`active=0 live=0 map=0` |
| `live_ui` | 16 | 旧 UI 流程（列表→播放→清晰度浮层→全屏→后台/前台→返回回收→深链） |
| `live_settings` | 8 | 设置页「直播默认画质」行与 `UIActionSheet`（最低/超清/蓝光/原画）可视化与持久化 |

运行方式：`bash .theos/live_runmode.sh <mode>`（归档日志）或 `bash .theos/live_runmode2.sh <mode>`（额外抓取设备日志）。截图写入 `/var/mobile/piliplus_shots/`，用 `.theos/live_pull_shots.sh` 拉回。

**验收注意**：`live_home` 会临时把 `PPLiveDoubleColumn` 设为 YES/NO 再复位；`live_ui` 会用单列路径并恢复出厂默认；`live_poc` 每轮会真实切换 3–4 个在线直播间，网络抖动导致的单房失败会计入 `ready`，请以 `stalls / 回收 / VOD 零写入` 三项为硬指标。

## 12. v1.4.1/v1.4.3 新增自测与运维流程

- **v1.4.3 图标圆角修复**：删除 `Info.plist` 的 `UIPrerenderedIcon` 与 `CFBundleIcons`，并将真实 App 装到 `/var/mobile/LegacyApps/PiliPlusIOS6.app`，由 `postinst` 在 `/Applications/PiliPlusIOS6.app` 建软链。iOS 6 SpringBoard 对直接位于 `/Applications` 的真实 bundle 视为系统 App、不套圆角遮罩；数据分区 + 软链后缓存 alpha 通道为标准圆角。`verify.sh` 断言 `UIPrerenderedIcon=true`/`CFBundleIcons` 计数为 0、deb 内无 `/Applications` 实体 App、`postinst` 含软链；`v132` 自测版本/构建号为 `1.4.3/12`。

- `live_home` 增至 **32 项**：新增 `live_home_detail_bottom_not_overlapped`、`live_home_area_bottom_not_overlapped`，并在冻结分页后滚动到底截图（`45b_live_area_detail_bottom`、`43b_live_area_grid_bottom`）。
- **直播客户端 A/B**：`touch /var/mobile/piliplus_liveclient.off` 走共享 media client（基线），删除该文件走独立 live client（实验）；原始日志见 `.theos/evidence/v1.4.1/logs/ab_*.log`。
- **桌面图标验证**：`scripts/deploy.sh` 会自动清 `com.apple.IconsCache/com.piliplus.ios6*` + `uicache` + `sbreload`；如需截图取证，可用 SpringBoard 上下文的 `sbshot` 工具（`UIGetScreenImage`）配合临时 `IconState.plist`（务必先备份、用完还原）。
