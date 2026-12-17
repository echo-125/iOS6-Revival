# BENCHMARKS_AND_RELEASE — 版本演进与真机实测基线

> 设备：iPhone 4s / iOS 6.1.3 / armv7 / 512MB / 320×480@2x。以下数据均为真机实测，**不含任何账号隐私信息**。

## 1. 版本里程碑
| 版本 | 里程碑 |
|---|---|
| v0.2.0 | Phase 0 PoC：720P MP4 硬解 / 协议冒烟。 |
| v0.3.x | 播放内核、详情、评论、空间；首页/搜索/设置。 |
| v0.4.0 | 多账号、TV 扫码、动态、我的、云端心跳。 |
| v1.0.0 | 封版闭环；登录后修复播放卡顿/动态崩溃/按钮手势。 |
| **v1.1.0** | CURLSH DNS 共享、P0 起播提速、原地复用、图标、清晰度浮层、紧凑评论头栏、上传日期、9 类设置+CDN 测速、9/9 页统一 Loading。 |
| **v1.1.1** | 稳定性止血：代理/测速 stream 强引用环、测速主线程回调、切号数据隔离、日志串行化+轮转、verify 门禁加固。 |
| v1.2.0 Stage 1（`04a12ae`） | 无顶栏高屏效重构：4 Tab 根页与详情页隐藏导航栏；浅色卡片直角 1px 边线、预渲染 scrim、pink 开关、紧凑评论头栏、44pt 热区、半透明 Loading 等；依赖 `LegacyNetworkKit` 升至 `eb85009`。 |
| **v1.2.0（正式封版）** | Stage 2：竖屏视频详情/正向全屏、HUD 白块与全屏图标修复、彻底移除倍速与未读通知、按频道独立单/双列与新默认值（360P / 256 MB / 128 MB）、加速缓存记账修正+无锁 I/O、RSS 峰值压回、看门狗 seek/后台收敛、代理 noBody/锁内快照、表情回退保留方括号、头像后台预裁剪圆形零离屏。 |

## 2. 包与门禁（v1.2.0）
- **正式包**：`packages/com.piliplus.ios6_1.2.0_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`），**2,239,112 B**，SHA-256 `e9a87d44881daf7a5d44eba40077ed37f47c16e2dff78d020355c061e3324146`。归档：`.theos/evidence/v1.2.0/PiliPlusIOS6_1.2.0_release.deb`。
- 自测包：`.theos/evidence/v1.2.0/PiliPlusIOS6_1.2.0_autotest.deb`（`ENABLE_AUTOTEST=1`），2,370,486 B，SHA-256 `8c443edb657426013d356391a0f91caac48e89ba92c79565145a7451811c2ed5`。
- 双模式 verify：`ENABLE_AUTOTEST=1` → `build_mode=1 PPAutotestRunner=2 trigger=1` PASS；`ENABLE_AUTOTEST=0` → `build_mode=0 PPAutotestRunner=0 trigger=0` PASS；均 `VERIFY PASSED: five gates green`。
- 五项门禁全绿；8 类禁用符号 `NSURLSession/MPRemoteCommandCenter/UIVisualEffectView/NSLayoutConstraint/CIQRCodeGenerator/UIAlertController/WKWebView/NSProgress` 的 otool/strings/nm 计数全 0；player icons + scrims + placeholder/broken + tab selection + ca-bundle 打包；`control Version=1.2.0` 与 `Info.plist CFBundleShortVersionString=1.2.0` 一致。
- 全屏图标像素校验（生成脚本）：`player_fullscreen_white.png` 22px arm/side=0.256、中点缺口 40.9%；`@2x` 44px arm/side=0.259、缺口 40.3%；粉/白 4 文件四边中点整行/整列 `alpha==0` 全部通过。真机 `v120` 读取包内 `player_fullscreen_white` 与 `@2x` 中点 alpha 非零计数 0。

## 3. 性能基线（v1.2.0 最终自测包真机实测）
| 指标 | v1.1.1 基线 | Stage 1 基线 | **v1.2.0 实测** | 目标 |
|---|---|---|---|---|
| `bugfix` 峰值 RSS | 110.7 MB | **159.5 MB** | **74.1 MB** | ≤125 MB |
| `bugfix` 20s 监控 drops / unrecovered | 0 / 0 | 0 / 0 | **0 / 0** | 0 |
| `bugfix` 主线程最大等待 | 2 ms | 11 ms | **2 ms** | ≤16 ms |
| `DETAIL_REBUILD_MS`（相关回填） | — | **86.5 ms** | **16.5 ms** | 不阻塞主线程 |
| 冷起播（hotstart 首次 ready） | 4402 ms | — | **1824 ms** | ≤5 s |
| 热起播（hotstart 二次 ready） | 1695 ms | — | **1080 ms** | ≤2 s |
| 故障注入容灾（首路线失败→备用） | 2879 ms | — | **5142 ms**（attempts=2，Route A） | ≤8 s |
| `switch5` RSS 曲线 | 37.6→66.7 MB | — | **32.3→42.4→47.2→48.7→50.5 MB** | 峰值 ≤100 MB |
| `switch5` 第2→5 视频 RSS 增量 | 9.8 MB | — | **3.4 MB** | ≤15 MB |
| `switch5` 导航栈 / pop 后 active | 2→1 / 0 | — | **2→1 / 0** | 2→1 / 0 |
| `v111` proxy created/dealloc/live | 1/1/0 | — | **1/1/0** | live=0 |
| `v111` 测速 stream 释放 | 已释放 | — | **已释放（released=1）** | 已释放 |
| CrashReporter 新增（最终验收全部模式） | 0 | — | **0** | 0 |

### 3.1 Stage 1 `159.5 MB` 峰值与 `723 ms` 偶发尖峰定位
- **RSS 159.5 MB 根因**：v1.1.1 为 110.7 MB，Stage 1 把 `PPVideoAccelCache` 的落盘移到私有串行 I/O 队列（`dispatch_async`）后，代理连接线程对 AVPlayer 启动阶段每条 256 KB 下行 chunk 都无界入队。AVPlayer 会并发发出多个乱序大 Range（实测 `bytes=1376256-…`、`bytes=2825925-…` 等），按“只写从块首连续”规则这些数据大多无法落盘，却被复制进 `NSData` 在队列里长期等待，导致播放 20s 监控期 RSS 冲高；同一次运行 `switch5` 第 2→5 增量也恶化到 22.6 MB（第 5 个视频 ready 耗时 6.4 s）。
- **修复**：入队前在锁内用 `_knownFileSizes` 过滤已封块与乱序块，并设置 `_queuedStoreBytes` 在途积压上限 1 MB，超限丢弃（best-effort 缓存不影响播放）。修复后 `bugfix` 峰值 74.1 MB（较 Stage 1 −85.4 MB）、`switch5` 峰值 50.5 MB、Δ2→5 3.4 MB。
- **主线程尖峰**：`DETAIL_REBUILD_MS` 在 Stage 1 `bugfix` 日志中记录到一次 86.5 ms（相关推荐 40 条回填批次），v1.2.0 最终实测为 16.5 ms；锁内不再有任何磁盘读写（`setMaxDiskBytes:` 淘汰在 I/O 队列完成），200 次 `maxDiskBytes` 读 0.15 ms；`bugfix` 20s 监控主线程最大等待 2 ms。注：`723 ms` 偶发尖峰未在本次自测日志中复现为独立采样项，本报告按 `DETAIL_REBUILD_MS` 与主线程等待采样归因，不虚构未采集到的数据。

### 3.2 加速缓存记账与无锁 I/O 实测（`v120` 7 项）
- 出厂默认 256 MB（`max=268435456`）。
- `.part` 100,000 B 落盘即记账：accounted=100000、disk=100000。
- 同块补齐到 262,144 B 封为 `.chunk`：accounted=262144（增量 162,144，不重复计 part）、disk=262144。
- 冷启动对账：`reconcileDiskUsage`=262,144 == 磁盘实际。
- 再写第二块 `.part` 70,000 B（累计 332,144）后把上限降到 200,000：淘汰最旧文件后 accounted=70,000 ≤ 上限且 == disk。
- `clearAllCache` 后 accounted=0、disk=0。
- 锁/I/O 解耦：连续 12×256 KB 写入排队期间 200 次 `maxDiskBytes` 读 0.15 ms，flush 后 accounted=disk=1,048,576（在途上限 1 MB 生效）。

## 4. v1.2.0 真机验收摘要（`.theos/evidence/v1.2.0/mode_*/autotest.log`）
- `v120` **41/41 PASS**：维度解析（竖屏 `BV1XGmmzxEFX` 2160×3840 vs 横屏 `BV16EmUz3EH1` 2538×1080、`rotate==1` 宽高互换、分 P 独立判定）；横屏详情 320×180、横屏全屏旋转 480×320；HUD 容器内 9 个 label 非 clear 数 0、spinner.maxY=32 ≤ label.minY=40、胶囊 alpha=0.72；包内全屏图标中点 alpha 非零 0；看门狗 seek 期间 `seeking=1` 且完成后清除、后台通知后 rate=0.00/playing=0；竖屏详情 320×250、segY=253、infoY/commentsY=286、infoH=174；竖屏全屏 overlay/container 320×480、transform identity、状态栏隐藏、top/bottom 宽 320、bottomY=436、titleW=198；竖屏全屏清晰度菜单在 overlay 内、menu/overlay identity、面板中心 (160,240)、仅 720P/360P；退出全屏容器还原 320×250、infoY=286、状态栏恢复；原地连播切到横屏后容器 320×180、infoY=216；我的页“未读/个人内容（只读）/回复”命中 0、有观看历史与设置；设置 5 个独立粉色开关、无倍速行；按频道独立读写与旧键迁移；首页推荐双列 rows=10/20、排行单列 rows=20/20、热门双列即时生效；默认 qn=16/视频 256 MB/图片 128 MB、无 defaultSpeed 选择器；表情回退 `[星瞳-表情包_好欸好欸]`→`[好欸好欸]`、`[未知名表情]`→`[未知名表情]`、`[笑哭]`→😂；圆形头像位图 112×112 四角透明/中心不透明，头像视图 layer 圆角与 masksToBounds 全 0；缓存 7 项。
- `bugfix` **19/19 PASS**：`BUGFIX_MONITOR samples=50 drops=0 unrecovered=0 max_main_wait_ms=2 peak_rss_mb=74.1`；`BUGFIX_SPEED_REMOVED button=1 selector=0 longPress=0 titles=360P actual_rate=1.00`；4 个控件 hitTest 全 1。
- `switch5` **9/9 PASS**：`SWITCH5_FINAL first=32.3 second=47.2 last=50.6 peak=50.5 delta2to5=3.4 depth_last=2 depth_after=1 active=0`。
- `hotstart` **7/7 PASS**：冷 1824 ms / 热 1080 ms。
- `failover` **6/6 PASS**：5142 ms，Route A，attempts=2。
- `v111` **12/12 PASS**：created=1/dealloc=1/live=0；speed stream released；notifs=4、anon=@anonymous、uid=1001。
- `p1` **21/21 PASS**：设置持久化（含默认值切换与 `defaultSpeed` 已移除）、缓存淘汰、卡片 meta、Tab/详情无顶栏、日期行、评论头栏+防抖、竖/横屏仅 720P/360P、全屏清晰度菜单、当前画质不重载、44pt 热区、CDN 测速、二级页导航栏恢复。
- `screens` **7/7 PASS**：18 张截图（01/02/03/04/04b/05/06/06b/07/08/09/10/10b/11/12/12b/13/14）。
- CrashReporter 新增 **0**（每个模式运行前后对比 `CrashReporter` 列表）。

## 5. 证据索引（gitignored）
- `.theos/evidence/v1.2.0/PiliPlusIOS6_v1.2.0_contact_sheet.png`（4004×1054，12 格：推荐双列/排行单列、5 开关设置、无白块 HUD、横屏详情/全屏、竖屏详情/正向全屏/清晰度菜单、精简我的、设置顶部、评论页）
- `.theos/evidence/v1.2.0/screens/`（18 张真机原图）
- `.theos/evidence/v1.2.0/mode_{bugfix,switch5,hotstart,failover,v111,p1,v120,screens}/autotest.log` + `host.txt`
- `.theos/evidence/v1.2.0/verify_release.txt`、`verify_autotest.txt`、`release.sha256`、`autotest.sha256`
- `.theos/evidence/v1.2.0/device_accounts_before.txt`、`device_after_release.txt`、`device_after_launch.txt`、`device_release_launch.log`
- `.theos/evidence/v1.2.0/V1_2_0_REPORT.md`
- `.theos/evidence/v1.2.0/PiliPlusIOS6_1.2.0_release.deb`、`PiliPlusIOS6_1.2.0_autotest.deb`
