# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-18 · 版本 **v1.2.0（正式封版）** · 本地 `main` HEAD 见 `git log -1`。

## 1. 当前状态
- 版本：**1.2.0**（`control` / `Resources/Info.plist` 已同步，CFBundleVersion=4）。
- 依赖：`LegacyNetworkKit` 冻结在 **`eb85009`**（递归锁 CURLSH DNS 共享 + `LNKMediaStream` 完成清回调），v1.2.0 零改动。
- 正式包：`packages/com.piliplus.ios6_1.2.0_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`），**2,239,112 B**，SHA-256 `e9a87d44881daf7a5d44eba40077ed37f47c16e2dff78d020355c061e3324146`。
- 自测包归档：`.theos/evidence/v1.2.0/PiliPlusIOS6_1.2.0_autotest.deb`（`ENABLE_AUTOTEST=1`），2,370,486 B，SHA-256 `8c443edb657426013d356391a0f91caac48e89ba92c79565145a7451811c2ed5`。
- 真机 `192.168.1.101`：已装正式版 1.2.0，`uicache` 已执行，trigger 已清，`uiopen 'piliplus://'` 拉起前台（`launchctl` 见 `UIKitApplication:com.piliplus.ios6`）；`PPAccounts.plist`（`/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`）MD5 装机前后一致、完好未动（**禁止读取内容/覆盖/删除/外泄**）。
- 双模式 verify 全绿；最终验收全部模式 CrashReporter 新增 0。

### 1.1 v1.2.0 变更摘要（Stage 2）
**任务 A（用户实测 Bug 与功能调整）**
- **竖屏视频**：`PPVideoPageInfo/PPVideoViewInfo` 解析 `dimension`（`rotate==1` 宽高互换，`height>width` 即竖屏，支持分 P 独立判定）；`AVPlayerItem` 就绪时读取 `AVPlayerItemTrack.assetTrack` 的 `naturalSize`+`preferredTransform` 二次校验兜底（iOS 6 无 `AVPlayerItem.tracks` 直接为 `AVAssetTrack`）。详情页：横屏 320×180；竖屏 320×250，`_segment/_infoContainer/_commentsContainer/_commentsTable` 随高度重排；全屏：横屏保持 480×320 旋转 overlay，竖屏正向 320×480 不旋转、隐藏状态栏、控制条按 320 宽排布、`PPQualityMenuView` 内嵌 overlay 正向居中；退出全屏还原容器高度与状态栏；分P切换/原地连播 `-loadVideoWithBVID:` 重算布局。
- **加载 HUD 白块**：根因是 `_statusOverlayLabel`（iOS 6 `UILabel` 默认白色背景）与 `PPPlayerStatusHUD` 文案重叠；已删除 `_statusOverlayLabel`，全部加载/错误文案走 HUD；`PPPlayerStatusHUD`/`PPLoadingOverlayView`/`PPStateFooterView` 所有 `UILabel` 显式 `clearColor`；HUD 胶囊 `rgba(0,0,0,0.72)`、圆角 10、spinner 20pt 与文案垂直间距 8pt，自动测量胶囊宽高并居中。
- **全屏图标**：`scripts/make_assets.py` 重画 `fullscreen` 四角外折线（距边 4%、臂长 26% 边长、线宽 8.5% 边长，BOX 面积平均降采样消除 LANCZOS 振铃鬼影），四边中点留 ≥40% 透明缺口；生成后自动 `verify_fullscreen_glyphs()` 像素校验四边中点 `alpha==0` 与臂长比例。
- **彻底移除倍速**：删除 `_speedButton`/`cycleSpeed:`/长按 2.0x 手势/`PPPreferences.defaultSpeed`/设置“默认倍速”行；顶栏标题获得释放宽度（320 宽时 198pt），清晰度按钮 64×44 贴右；`PPPlayerController` 固定 1.0x（`setPlaybackRateValue:` 仅兼容保留，恒钳制 1.0x）。
- **精简“我的”**：删除未读通知卡片与 `/x/msgfeed/unread` 请求，`PPUnreadSummary`/`-unreadSummaryWithError:` 一并清理；删除“个人内容（只读）”分组标题，观看历史/稍后再看/我的收藏夹直接成组。
- **按频道独立排版 + 新默认值**：`PPPreferences` 新增 `PPLayoutChannel{Recommend,Hot,Ranking,Weekly,Search}` 与 `isDoubleColumnForChannel:`/`setDoubleColumn:forChannel:`，读取时回退旧键 `PPLayoutDoubleColumn`（迁移不崩）；`PPHomeViewController` 切换频道/从设置返回立即按当前频道渲染；`PPSearchViewController` 读取 Search 通道；设置页 5 个独立粉色 `UISwitch`。出厂默认：默认分辨率 360P（qn=16）、视频加速缓存 256 MB、图片磁盘缓存 128 MB。

**任务 B（审计遗留）**
- **P1-1/P1-2 `PPVideoAccelCache`**：`.part` 落盘即增量计入 `_cachedBytes`，封块只加差值；冷启动一次磁盘对账 `reconcileDiskUsage`；每 8 次 store 或超 10 分钟的孤立 `.part`/无主 `.meta` 定期清扫；磁盘读写/淘汰/清扫全部在私有串行队列 `com.piliplus.ios6.videoaccelcache.io`，全局 `NSLock` 只保护内存计数与索引；`evictIfNeededOnIO:` 单次目录扫描按 mtime 排序 LRU；入队积压上限 1 MB，丢弃无法连续追加/已封块/超积压的分块（防代理高速下行时排队 NSData 滞留 RSS）；完整覆盖 Range 才回 206 的红线不变。
- **Stage 1 RSS 159.5 MB 定位**：v1.1.1 为 110.7 MB；Stage 1 引入 `PPVideoAccelCache` 独立 I/O 队列后，代理线程对每条 256 KB 下行 chunk 都 `dispatch_async` 排队，AVPlayer 启动阶段大量乱序 Range 数据无法按连续前缀落盘却被长期保留在队列里，RSS 升至 159.5 MB（`switch5` 第 2→5 增量同步恶化到 22.6 MB）。加 1 MB 在途积压上限 + 入队前用内存索引过滤后：`bugfix` 峰值 74.1 MB（≤125）、`switch5` 峰值 50.5 MB（≤100）、Δ2→5 = 3.4 MB（≤15）。主线程等待：`DETAIL_REBUILD_MS` 由 86.5 ms 降至 16.5 ms（相关推荐分批渲染），`bugfix` 20s 监控主线程最大等待 2 ms（≤16）；锁内无磁盘 I/O 后 200 次 `maxDiskBytes` 读 0.15 ms。
- **P1-9 看门狗**：`PPPlayerController` 增加 `_seeking`（`seekToTime:` 置 YES、completion 仅清除本次 seek 的代次标记），看门狗在 seek 中跳过补 `play`；监听 `UIApplicationDidEnterBackgroundNotification` 主动 pause 并清 `_wantsPlayback`、停看门狗。
- **P2-5/P2-6 代理**：`writeHeadersForResponse:noBody:` 对 416/204 写 `Content-Length: 0`（HEAD 保留原长度；416 回填 `Content-Range: bytes */total`）；看门狗对 `_attemptStart/_windowStart/_upstreamBytesReceived/_windowBytes` 全部在 `@synchronized(self)` 内快照。
- **表情回退**：`PPTheme +emojiText:` 未命中表情码不再剥方括号；含下划线精简为最后一个 `_` 之后的 `[动作]`，否则原样保留 `[名称]`。
- **P2-4 头像零离屏**：`PPImageCache` 新增 `circularAvatarFromImage:diameter:`/`avatarImageForURLString:diameter:` 后台 CPU 裁剪圆形位图并按 `avatar|直径|URL` 记忆化；`PPImageView -setAvatarURLString:diameter:` 设为 clear/非不透明/无 layer 圆角；动态、搜索用户、我的、空间、评论、详情头像全部迁移。

## 2. 已验证基线（v1.2.0 真机实测，证据 `.theos/evidence/v1.2.0/`）
- `v120` 41/41 PASS：竖屏详情 320×250 与下方重排、竖屏全屏正向 320×480 不旋转、竖屏全屏清晰度菜单正向居中 (160,240)、退出还原、原地连播切回横屏 320×180、HUD 标签全 clear 无重叠、全屏图标中点 alpha 非零计数 0、看门狗 seek/后台、我的页清理、5 个粉色开关独立持久化与旧键迁移、推荐双列/排行单列即时生效、默认 360P/256 MB/128 MB、表情回退、头像圆形位图与零 layer 圆角、缓存 7 项记账/无锁 I/O。
- `bugfix` 19/19 PASS：drops=0、max_main_wait=2 ms、peak_rss=74.1 MB、4 控件全部可点、无倍速按钮/ivar/selector/长按。
- `switch5` 9/9 PASS：RSS 32.3→42.4→47.2→48.7→50.5 MB，峰值 50.5 MB，Δ2→5=3.4 MB，栈深 2→1，active=0。
- `hotstart` 7/7 PASS：冷 1824 ms / 热 1080 ms（≤2 s）。
- `failover` 6/6 PASS：注入首路线失败后 5142 ms 切到 Route A（≤8 s，attempts=2）。
- `v111` 12/12 PASS：proxy created=1/dealloc=1/live=0；测速 stream 已释放；账号通知 4 次、`@anonymous`/`1001` 哨兵正确。
- `p1` 21/21 PASS；`screens` 7/7 PASS（18 张截图，含 `04b` HUD、`10b` 按频道开关、`11/12/12b` 竖屏详情/全屏/清晰度菜单、`13/14` 推荐双列与排行单列）。
- CrashReporter：最终验收全部模式新增 0。开发迭代第 1 次运行曾出现 1 条 SIGABRT（`AVPlayerItem.tracks` 在 iOS 6 实为 `AVPlayerItemTrack`，已改为 `assetTrack` 并加 `@try` 防护），修复后未再复现。

## 3. 下一轮待展开
- 直播 PoC（暂缓，需先改 `docs/FEATURE_SCOPE.md` 并经用户同意）。
- 人工手测：物理手势、完整播完自动连播、弱网/断网恢复、TV 扫码过期路径、横竖屏混合分P真实切换（当前分 P 判定已由单元式构造字典验证，真实多分 P 样本待补）。
- 可选：长稳 60 分钟压测；`switch5` 多轮均值统计（单次 RSS 受系统页缓存波动影响）。

## 4. 红线
- 不改 `LegacyNetworkKit`、其他子项目、`/mnt/d/workspace/flutter/`；不打印凭据；不 `git push --force`；不关机（除用户明确要求）。
- 代码改动前先 `git status --short`；`.theos/`、`packages/`、截图、日志、`.deb` 严禁入 Git。

## 5. 文档索引
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md)
- [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md)
- [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md)
- [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md)
- [`README.md`](README.md)
