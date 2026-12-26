# iOS 6 原生风格网络收音机（RetroRadio）开发流程与验收规范

> **状态标注**：本文档为初始 `M0–M4`（`v1.0.0`）开发规范，**已全部完成并演进至 `v1.2.1` 封版**（最新架构与验收数据请见 [README.md](README.md) 与 [evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md](evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md)）。

> **适用对象**：本规范面向本地自动化开发代理（DSH）执行，同时定义每个里程碑提交给验收方的标准化证据包。DSH 必须严格按 **M0 → M1 → M2 → M3 → M4** 顺序推进，**上一阶段未通过验收前不得跳过或直接进入下一阶段**。

---

## 1. 目标环境与不可违背的硬约束

目标硬件为已越狱 **iPhone 4s（`iPhone4,1`，iOS 6.1.3，32 位 `armv7`，A5 芯片，512 MB RAM，`320×480 pt` / `@2x` 屏幕）**，开发语言仅限 **Objective-C / C / C++**（ARC 开启），通过 Theos 交叉编译打包 `.deb` 并经 SSH 部署至 `/Applications/`。

### 1.1 项目基础标识（可按需统一替换）

| 字段 | 约定值 | 说明 |
| --- | --- | --- |
| `APPLICATION_NAME` | `RetroRadio` | 纯 ASCII，必须与 `CFBundleExecutable` 一致

 |
| `CFBundleIdentifier` | `com.example.retroradio` | 全局唯一，也是 `.deb` 的 `Package` 名

 |
| `CFBundleURLSchemes` | `retroradio` | 用于 SSH 远程 `uiopen 'retroradio://'` 拉起与自测驱动

 |
| 数据落盘目录 | `/var/mobile/Library/Application Support/RetroRadio/` | 收藏、最近播放、自定义 M3U、设置 plist |
| 缓存与日志路径 | `/var/mobile/Library/Caches/RetroRadio/`、`/var/mobile/retroradio.log` | 台标缓存与自测/运行日志，带应用前缀防互踩

 |

### 1.2 构建与 API 铁律

* **四条构建门禁**：`TARGET := iphone:clang:6.1:6.0`、`ARCHS := armv7`、`TARGET_CODESIGN_FLAGS := -Hsha1 -S`、`THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip`，在 WSL `/mnt/*` 下必须保留 `_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh`；所有 `.sh` 与 `postinst` 必须为 LF 换行。
* **编译零容忍**：保留 Theos 默认 `-Werror`，不得用 `-w` 压制警告；唯一允许的警告是 `ld: warning: building for iOS 6.0.0 is deprecated`。
* **框架链接**：使用 `AVFoundation` 时必须同时链接 `CoreMedia`（否则缺 `_CMTimeGetSeconds`）；后台播放必须配置 `Info.plist` 的 `UIBackgroundModes = (audio)` 并设置 `AVAudioSessionCategoryPlayback`。
* **禁用 API 红线（`verify.sh` 静态扫描必须全 `0`）**：严禁使用 `NSURLSession`、`MPRemoteCommandCenter`、`NSLayoutConstraint`（Auto Layout）、`UIVisualEffectView`、`UIAlertController`、`CIQRCodeGenerator`、`WKWebView`、`preferredStatusBarStyle`、`UIViewPropertyAnimator`；统一使用 `NSURLConnection` / `CFNetwork`、纯 `frame + autoresizingMask`、`UIAlertView` / `UIActionSheet`、`beginReceivingRemoteControlEvents` + `remoteControlReceivedWithEvent:`、`MPNowPlayingInfoCenter`（`MPMediaItemArtwork` 仅用 `initWithImage:`）。
* **设备侧命令现实**：手机上无 `ps`/`top`/`tail`/`head`/`awk`/`sort`/`screencapture`，禁止在设备侧做管道过滤，一律 `cat` 回宿主机处理；测音频前先 `killall -9 'Music~iphone'`，且测试前不要 `killall -9 SpringBoard`。



---

## 2. 开源项目参考与核心架构选型

### 2.1 可借鉴的成熟开源项目

以下开源项目涵盖电台数据源、产品交互契约与经典流媒体底层协议，DSH 在设计模块时应参考其协议与状态机设计（注意：现代 SwiftUI 项目仅借鉴接口契约与功能边界，**不要**照搬其 UI 框架）：

| 开源项目 / 数据源 | 地址 / 定位 | 借鉴重点 |
| --- | --- | --- |
| **Radio Browser API** | `[https://api.radio-browser.info/](https://api.radio-browser.info/)`（公共领域社区库，45,000+ 全球电台，免 Key） | 核心在线电台目录源：DNS 发现 `all.api.radio-browser.info`、多节点故障转移（`de1`/`nl1`/`at1`）、按国家/语言/标签/编码（`mp3`/`aac`）筛选、`hidebroken=true`、`lastcheckok=1`、播放点击上报 `/json/url/{stationuuid}` |
| **LibreRadio** | `[https://github.com/sanbor/libreradio](https://github.com/sanbor/libreradio)`（GPL-3.0，基于 Radio Browser 的 iOS 电台） | 参考其 `SPEC.md` 与 `PLAN.md` 的信息架构（发现 / 收藏 / 最近 / 搜索）、电台去重逻辑与离线缓存兜底边界 |
| **GZYZhy/stream-radio** | `[https://github.com/GZYZhy/stream-radio](https://github.com/GZYZhy/stream-radio)` | 参考其 M3U 列表导入与去重、播放质量指示（编码/码率/起播延迟）、标星收藏与定时停播（Sleep Timer）交互 |
| **FRadioPlayer** | `[https://github.com/fethica/FRadioPlayer](https://github.com/fethica/FRadioPlayer)` | 参考其围绕 `AVPlayer` 的双维度有限状态机（资源加载状态 × 播放控制状态）与音频打断恢复逻辑 |
| **FreeStreamer / StreamingKit** | `[github.com/muhku/FreeStreamer](https://github.com/muhku/FreeStreamer)`、`[github.com/tumtumtum/StreamingKit](https://github.com/tumtumtum/StreamingKit)` | 参考经典 iOS 6 时代的 Shoutcast（`ICY 200 OK`）与 Icecast（`HTTP 200 OK`）协议头差异及 `Icy-MetaData: 1` / `icy-metaint` 分帧剥离算法 |

### 2.2 解决 iOS 6 网络收音机两大痛点的核心架构

iOS 6.1.3 做现代网络收音机有两个绕不开的技术瓶颈：

1. **TLS 断代问题**：iOS 6 系统自带的 `NSURLConnection` 与 `AVPlayer` 仅支持 TLS 1.0 且根证书过期，无法直连绝大多数现代 HTTPS 电台流（TLS 1.2/1.3 + Let's Encrypt）和 Radio Browser HTTPS API。
2. **歌名元数据（ICY Metadata）缺失**：iOS 6 的 `AVPlayerItem.timedMetadata` 对 HLS 有效，但对大量直连 MP3/AAC 的 Shoutcast/Icecast 流无法可靠提取当前播放曲目（`StreamTitle='Artist - Song'`）。

**推荐方案：进程内本地回环中继（`RRStreamRelay`）+ 静态链接现代 TLS 层**

```text
[Radio Browser API / M3U / 台标] ──► RRHTTPClient (静态 OpenSSL/libcurl 或 mbedTLS，支持 TLS 1.2/1.3)
                                            │
[上游电台流 HTTP / HTTPS / HLS] ──► RRStreamRelay (127.0.0.1:<随机空闲端口>)
                                       ├─ 1. 终结现代 TLS 1.2/1.3（纯 HTTP 直连复用）
                                       ├─ 2. 解析 .m3u / .pls 重定向，提取真实流地址
                                       ├─ 3. 发送 Icy-MetaData: 1，按 icy-metaint 剥离 StreamTitle 并实时回调 UI
                                       ├─ 4. 若为 HTTPS HLS (.m3u8)，将分片 URL 改写为 http://127.0.0.1:<port>/hls?...
                                       └─ 5. 输出干净的 HTTP/1.1 音频流 ──► AVPlayer (A5 硬件解码 MP3/AAC/HLS)

```

* **为何优于纯自写 AudioQueue 解码器**：交给 `AVPlayer` 可以直接复用 A5 芯片对 MP3、AAC/HE-AAC、HLS（`.m3u8`）的成熟硬件解码与缓冲机制，CPU 占用低、省电、且天然兼容后台播放与锁屏控制。
* **分步落地策略**：M1 先让 `RRStreamRelay` 跑通纯 HTTP 电台流 + ICY 元数据剥离 + 播放状态机；M2 再接入交叉编译好的 `armv7` 静态 TLS 库（优先 `OpenSSL 3.x + libcurl`，或更轻量的 `mbedTLS`），一步打通 HTTPS API 与 HTTPS 音频流。

---

## 3. 产品功能范围与 iOS 6 原生视觉规范

### 3.1 信息架构（4 Tab + 悬浮迷你播放条 + 全屏拟物播放页）

1. **Tab 1：发现（Discover）**
* 顶部经典分段控件（`UISegmentedControl`，`UISegmentedControlStyleBar`）：**精选 / 华语 / 全球热门 / 分类标签**。
* 支持 `UIRefreshControl`（iOS 6.0 原生）下拉刷新；内置一套精选兜底电台列表（中英文、音乐/新闻/古典/爵士/白噪音，含经实测可用的 HTTP 与 HTTPS 源），确保冷启动或 API 波动时立即可听。


2. **Tab 2：收藏（Favorites）**
* 分段切换：**星标电台 / 最近收听**。
* 支持左滑删除、右上角编辑排序，以及 `+` 手动添加电台 URL 或导入本地/远程 `.m3u` 列表（按 URL 去重）。


3. **Tab 3：搜索（Search）**
* 顶部经典 `UISearchBar`，支持按台名、标签（Jazz/News/Classical/Lo-Fi）、国家代码（CN/JP/US/UK）实时防抖检索（500ms），默认过滤 `hidebroken=true` 与 `codec` 兼容项（MP3/AAC/HLS），结果页分页加载（`limit=30&offset=N`）。


4. **Tab 4：设置（Settings）**
* 原生 `UITableViewStyleGrouped`（经典浅蓝灰竖条纹底纹 + 圆角白卡片）：
* **定时停播**：关闭 / 15 / 30 / 45 / 60 分钟（倒计时状态同步显示在播放页）。
* **数据源与网络**：当前 Radio Browser 活跃节点显示与手动测速切换、仅显示已验证可用电台开关、HTTPS 中继状态显示、自定义 M3U 订阅 URL。
* **缓存与诊断**：清理台标缓存（显示当前磁盘占用）、查看当前内存 RSS 与版本号。




5. **常驻 46pt 迷你播放条（Mini Player Bar）**
* 停靠于 `UITabBar`（49pt）上方，有播放记录时自动出现；各列表页 `tableView.contentInset.bottom` 必须动态避让（至少 46pt），防止最后一行被遮挡。
* 展示：36×36 烘焙圆角台标 + 电台名/当前曲目（`StreamTitle`）+ 播放/暂停按钮 + 加载菊花；点击整条推入/弹出全屏播放页。


6. **全屏拟物播放页（Now Playing Deck）**
* **视觉灵魂**：致敬经典 iOS 6 Music / Podcasts / 复古收音机质感。
* **顶部栏**：`UIBarStyleBlack` 高光黑导航栏，双行标题（主标题电台名，副标题 `国家 · 编码 码率`，如 `LIVE · AAC 128kbps`）。
* **视觉中心（电台唱片/调谐卡）**：居中 196×196 方形台标（离线烘焙 6pt 圆角 + 顶部 1px 高光 + 玻璃反光/黑胶或复古频段缺省封面），下方放置 **信号/缓冲状态灯**（绿=直播中、黄=缓冲中、红=重连/失败，含起播耗时 ms）与实时更新的 **当前曲目（ICY `StreamTitle`）**。
* **底部拉丝金属/暗色高光控制甲板**：
* 上一行：收藏星标、定时停播倒计时按钮、电台详情/流信息弹窗（`UIAlertView`）。
* 核心控键：上一台、大号拟物播放/暂停/停止按钮、下一台。
* 最底行：原生 **`MPVolumeView`**（免费获得正宗 iOS 6 金属旋钮音量条与 AirPlay 图标）。





### 3.2 iOS 6 视觉与性能硬规范

* **布局方式**：全工程仅使用 `frame + autoresizingMask`，针对 `320×480 pt` 严格排版（状态栏 20pt + 导航栏 44pt + 内容区 367pt + TabBar 49pt；有迷你播放条时列表可视高度 321pt），所有文字超长必须正确省略或跑马灯，严禁元素截断、重叠或越界。


* **零离屏渲染**：列表 Cell 内严禁同时设置 `cornerRadius` + `masksToBounds` + `shadowOpacity`；所有圆角台标、高光遮罩、导航栏/按钮拟物渐变背景均在后台线程通过 `CGContext` 烘焙成 `UIImage` 并缓存，列表 Cell 默认 `opaque = YES`。


* **固定行高**：所有 `UITableView` 必须使用固定的 `tableView.rowHeight`（电台行 `56.0f`，设置/分类行 `44.0f`），禁止实现 `heightForRowAtIndexPath:`。


* **内存红线**：单台设备内存仅 512 MB。图片内存缓存（`NSCache`）上限设为 `countLimit = 64`、`totalCostLimit = 6 * 1024 * 1024`（6 MB），收到 `didReceiveMemoryWarning` 时立即清空内存缓存；App 稳态常驻内存（`MACH_TASK_BASIC_INFO` RSS）目标 **≤ 55 MB**，连续切台 20 次无单调增长。



---

## 4. 推荐工程结构与核心模块契约

```text
RetroRadio/
├── Makefile                        # 严格遵循 4 条构建门禁，显式列出全部 .m/.c 文件与静态库
├── control                         # com.example.retroradio，iphoneos-arm
├── Resources/
│   ├── Info.plist                  # CFBundleURLTypes=retroradio, UIBackgroundModes=(audio)
│   ├── Icon.png / Icon@2x.png      # 57x57 & 114x114
│   └── seed_stations.json          # 内置精选兜底电台（HTTP + HTTPS，含国内外稳定源）
├── layout/DEBIAN/postinst          # LF 换行，执行 uicache
├── scripts/
│   ├── deb_pack.sh                 # DrvFS 权限归一化（LF 换行）
│   ├── verify.sh                   # 5 项静态门禁检查
│   ├── dev.sh                      # 增量编译 + 二进制热替换脚本
│   ├── build_tls_armv7.sh          # （M2）交叉编译或校验预置 armv7 静态 TLS 库
│   └── run_autotest.sh             # 宿主机驱动真机 trigger、轮询日志并归档 evidence/
├── vendor/                         # （M2）armv7 静态 OpenSSL/libcurl 或 mbedTLS（头文件 + .a）
└── src/
    ├── main.m / AppDelegate.{h,m}
    ├── Core/
    │   ├── RRLogger.{h,m}          # 写入 /var/mobile/retroradio.log + RSS 采集
    │   ├── RRAutotestRunner.{h,m}  # 解析 /var/mobile/retroradio_autotest.trigger 并跑分模块断言
    │   └── RRPreferences.{h,m}     # 设置、定时停播配置、节点记录
    ├── Model/
    │   ├── RRStation.{h,m}         # stationUUID/name/streamURL/faviconURL/country/codec/bitrate/tags
    │   └── RRStationStore.{h,m}    # 收藏、最近播放、自定义 M3U 持久化与 URL 去重
    ├── Network/
    │   ├── RRHTTPClient.{h,m}      # 抽象层：M1 NSURLConnection -> M2 静态 TLS 1.2+，带超时与重试
    │   ├── RRRadioBrowserAPI.{h,m} # 节点发现/故障转移、搜索、热门、标签、click 上报
    │   ├── RRM3UParser.{h,m}       # 解析 .m3u / .m3u8 / .pls 播放列表
    │   └── RRImageCache.{h,m}      # 异步下载 + CGContext 烘焙圆角台标 + 内存/磁盘二级缓存
    ├── Audio/
    │   ├── RRStreamRelay.{h,m}     # 127.0.0.1 本地代理：HTTP/HTTPS 转发、HLS 改写、ICY 元数据剥离
    │   └── RRAudioEngine.{h,m}     # AVPlayer 状态机、自动重连、音频打断、锁屏信息与线控
    └── UI/
        ├── RRTheme.{h,m}           # iOS 6 拟物配色、烘焙渐变图/按钮图、字体常量
        ├── RRMainTabBarController.{h,m} # 管理 4 个 Tab + 46pt 悬浮 MiniPlayerBar
        ├── RRMiniPlayerBar.{h,m}
        ├── RRDiscoverViewController.{h,m}
        ├── RRFavoritesViewController.{h,m}
        ├── RRSearchViewController.{h,m}
        ├── RRSettingsViewController.{h,m}
        ├── RRNowPlayingViewController.{h,m}
        └── RRStationCell.{h,m}     # 固定 56pt 行高，opaque=YES，无离屏渲染

```

### 4.1 播放器有限状态机契约（`RRAudioEngine`）

```text
Idle ──(playStation:)──► Resolving (.m3u/.pls 展开) ──► Buffering (relay + AVPlayer 起播)
  ▲                                                          │
  │ (stop / sleepTimerExpired)                               ├──(timeControl / ready + 缓冲推进)──► Playing
  │                                                          │                                        │
  └───────────────────── Failed ◄──(重试耗尽 3 次)── Reconnecting ◄──(stall/error/网络抖动)──────────┘

```

* **锁屏与后台**：每次状态变更或收到新的 ICY `StreamTitle` 时，刷新 `MPNowPlayingInfoCenter`（标题为 `StreamTitle ?: station.name`，艺术家为 `station.name`，封面为烘焙后的 `MPMediaItemArtwork`）；响应 `UIEventSubtypeRemoteControlPlay / Pause / TogglePlayPause / Stop / NextTrack / PreviousTrack`。
* **音频打断**：监听 `AVAudioSessionInterruptionNotification`（来电/闹钟打断时暂停，打断结束且 `AVAudioSessionInterruptionOptionShouldResume` 时恢复）与 `AVAudioSessionRouteChangeNotification`（拔出耳机 `OldDeviceUnavailable` 时自动暂停）。

---

## 5. 分阶段开发流程（DSH 执行清单）

DSH 必须按以下 5 个里程碑推进，**每个里程碑完成后停止并打包对应证据目录 `evidence/M<n>/`，等待人工/验收方签字放行**。

### M0：工具链、工程骨架与真机跑通（烟雾门禁）

* **执行内容**：
1. 校验宿主环境（`clang`、`iPhoneOS6.1.sdk`、`sshpass`、`dpkg-deb`、`fakeroot`、`xmllint`）及设备 SSH 连通性（`uname -a` 确认 `iPhone4,1`）。


2. 建立 `RetroRadio` 骨架工程（含 `Makefile`、`control`、`Info.plist`、`postinst`、`scripts/deb_pack.sh`、`scripts/verify.sh`、`scripts/dev.sh`、`scripts/run_autotest.sh`）以及 `RRLogger`、`RRAutotestRunner` 框架。


3. 仅实现最小可启动界面与 `smoke` 自测模式（校验 BundleID、画布 `320×480`、初始 RSS）。


* **完成标准（DoD）**：
* `make clean package FINALPACKAGE=1` 零错误（除允许的 `deprecated` 链接警告）。


* `scripts/verify.sh` 五项全绿（`ARM V7 EXECUTE PIE`、`version 6.0 / sdk 6.1`、`Hash choices=sha1`、禁用符号全 `0`、`data compression gz`）。


* `dpkg -i` 安装成功，`uiopen 'retroradio://'` 正常拉起，`/var/mobile/retroradio.log` 输出 `autotest: DONE` 且 `failures=0`，`CrashReporter` 无新增崩溃日志。





### M1：音频引擎、本地 HTTP/ICY 中继与后台播放

* **执行内容**：
1. 实现 `RRM3UParser`（支持 `.m3u` / `.pls` 提取直链）与内置 `seed_stations.json`（至少包含 5 条已验证可达的纯 HTTP 电台流用于本阶段真机验证）。
2. 实现 `RRStreamRelay`（v1：支持 HTTP 上游、处理 `301/302` 重定向、兼容 `ICY 200 OK` 与 `HTTP 200 OK`、发送 `Icy-MetaData: 1` 并按 `icy-metaint` 准确剥离 `StreamTitle`，避免把元数据字节混入音频产生爆音）。
3. 实现 `RRAudioEngine` 状态机、`AVAudioSessionCategoryPlayback`、锁屏 `MPNowPlayingInfoCenter` 与 `remoteControlReceivedWithEvent:`。
4. 实现自测模式 `audio`：
* 播放 HTTP 测试台，验证 10 秒内进入 `Playing` 状态且 `AVPlayer` 播放时间推进（`CMTimeGetSeconds > 2.0`）。
* 验证 ICY 元数据回调或纯流无解码错误。
* 验证暂停 → 恢复 → 切换下一台 → 停止，全程无卡死、无主线程阻塞（主线程切台耗时 < 50ms），记录起播耗时与 RSS。




* **完成标准（DoD）**：真机运行 `audio` 自测（执行前已 `killall -9 'Music~iphone'`），`failures=0`，无崩溃，人工可听到清晰连续声音且无周期性杂音（证明 `icy-metaint` 剥离字节对齐无误），锁屏界面显示电台名且后台持续发声。



### M2：现代 TLS 1.2/1.3 接入、Radio Browser API 与持久化层

* **执行内容**：
1. 引入 `armv7` 静态 TLS 能力（优先复用工作区已有或通过 `scripts/build_tls_armv7.sh` 静态编译 `OpenSSL 3.x + libcurl` 或 `mbedTLS`，链接进二进制，**禁止依赖系统缺失的动态 `.dylib`**）。
2. 升级 `RRHTTPClient` 支持现代 HTTPS（带合理超时 10s、自定义 `User-Agent: RetroRadio-iOS6/1.0`、302 跳转、CA 证书束内嵌于 `Resources/cacert.pem`）。
3. 升级 `RRStreamRelay`（v2）：支持 HTTPS 上游直链音频流，并支持 **HTTPS HLS (`.m3u8`) 播放列表重写代理**（自动将相对/绝对 HTTPS `.ts`/`.aac` 分片与子 m3u8 地址改写为 `[http://127.0.0.1](http://127.0.0.1):<port>/...` 供 `AVPlayer` 播放）。
4. 实现 `RRRadioBrowserAPI`（支持 `all.api.radio-browser.info` 解析 + `de1`/`nl1`/`at1` 节点故障转移、热门/国家/标签/搜索接口、分页与点击统计）及 `RRStationStore`（收藏、最近播放、自定义 M3U 导入与去重，落盘至 `/var/mobile/Library/Application Support/RetroRadio/`）。
5. 实现自测模式 `network`：
* 真机请求 Radio Browser HTTPS 接口获取热门列表与华语（`countrycode=CN`）搜索结果，断言返回非空且字段解析完整。
* 通过 `RRStreamRelay` 实播至少 1 条 **HTTPS MP3/AAC 流** 与 1 条 **HTTPS HLS (`.m3u8`) 流**，验证均成功进入 `Playing` 且时间推进。
* 验证收藏增删改查、重复 URL 去重及重启恢复持久化。




* **完成标准（DoD）**：`verify.sh` 静态门禁全绿（确认静态链接未引入非法动态依赖或 iOS 7+ 符号）；真机 `network` 自测全绿（`failures=0`）；断网/API 不可达场景下自动回退至 `seed_stations.json` 且不崩溃。

### M3：iOS 6 拟物原生 UI、烘焙缓存与交互打磨

* **执行内容**：
1. 实现 `RRTheme` 与 `RRImageCache`（后台 `CGContext` 烘焙圆角台标与高光质感，严格遵循 `opaque = YES` 与固定 `rowHeight`）。
2. 完成 4 个主 Tab 页面（发现 / 收藏 / 搜索 / 设置）、46pt `RRMiniPlayerBar` 与全屏拟物 `RRNowPlayingViewController`（含 `MPVolumeView`、信号延迟灯、ICY 曲目显示、定时停播倒计时、电台详情弹窗）。
3. 细化边界体验：
* 底部避让：`MiniPlayerBar` 显示/隐藏时平滑更新列表 `contentInset.bottom`。
* 搜索防抖（500ms）与空态/加载态/错误重试提示。
* 手动添加电台与导入 M3U URL 交互（`UIAlertView` `UIAlertViewStylePlainTextInput`）。


4. 实现自测模式 `ui` 与 `soak_switch`：
* 程序化遍历 4 个 Tab、切换分段、触发搜索、收藏/取消收藏、弹出/关闭全屏播放页、设置并取消定时停播。
* 布局几何断言：检查关键子视图 `frame` 在 `320×480` 边界内、无负宽高、导航栏/TabBar/MiniPlayerBar 之间零重叠、最后一行 Cell 可滚出避让区。
* 连续切台 20 次压力测试：记录每次主线程耗时（目标均值 < 25ms）与 RSS 曲线（峰值 ≤ 55 MB，末尾相对第 5 次无单调泄露）。




* **完成标准（DoD）**：`ui` 与 `soak_switch` 全绿（`failures=0`）；拉取真机人工截屏（发现页、搜索页、收藏页、设置页、带迷你播放条列表、全屏播放页共 6 张）供验收方进行 iOS 6 视觉与排版审查。

### M4：发布打包、稳定性验收与封版

* **执行内容**：
1. 补齐 App 图标（`Icon.png` 57×57、`Icon@2x.png` 114×114，`UIPrerenderedIcon = true`），打正式 Release 包（`make clean package FINALPACKAGE=1`），生成 `.deb` 与 `.ipa`。


2. 跑完整回归套件 `suite=all`（串联 `smoke` + `audio` + `network` + `ui` + `soak_switch`）。
3. 执行 10 分钟真机后台/锁屏连续播放稳定性测试，抽样记录首尾 RSS、断流重连表现与崩溃日志状态。
4. 清理临时测试 trigger 文件，整理最终 `evidence/M4/` 交付包与 `CHANGELOG.md`。



---

## 6. 交付证据包与验收协议（供我方验收）

每完成一个里程碑 `M<n>`，DSH 必须将以下产物收集至 `evidence/M<n>/` 目录，由你把对应文字日志与截屏发给我进行验收：

```text
evidence/M<n>/
├── verify.txt              # scripts/verify.sh 完整原始输出
├── install_check.txt       # dpkg -l | grep retroradio 与 ls -l /Applications/RetroRadio.app/
├── autotest.log            # 从 /var/mobile/retroradio.log 拉回的完整日志（含 PASS/FAIL、RSS、summary、DONE）
├── crash_check.txt         # 设备 /var/mobile/Library/Logs/CrashReporter 最新列表（证明无新增）
├── git_diff_stat.txt       # 本里程碑 git log --oneline -n 10 与 git diff --stat
└── screenshots/            # （M3/M4 必填）真机截屏 PNG（从 /var/mobile/Media/DCIM/100APPLE/ 拉回）

```

### 我方（验收方）逐项核查标准

| 验收维度 | 否决项（任一不通过即打回返工） |
| --- | --- |
| **静态与打包门禁** | `verify.txt` 中 5 项任一失败；二进制非 `.deb` 解包产物验证；存在 `-w` 关警告或引入禁用 iOS 7+ 符号

 |
| **真机运行与崩溃** | `autotest.log` 缺少 `autotest: DONE` 或 `failures > 0`；`crash_check.txt` 出现本 App 新增 `.plist`/`.ips` |
| **音频与协议质量** | M1 HTTP/ICY 流出现爆音或无法切台；M2 HTTPS MP3/AAC 或 HTTPS HLS 任一不可播；拔耳机/后台播放行为异常 |
| **内存与性能** | 稳态 RSS > 55 MB；20 次连续切台 RSS 呈单调上涨趋势；列表滚动实现 `heightForRowAtIndexPath:` 或 Cell 含离屏圆角阴影 |
| **iOS 6 视觉还原（M3/M4）** | 截屏出现文字截断、元素重叠、列表末行被 MiniPlayerBar 遮挡、或界面沦为粗糙扁平风格而非经典 iOS 6 拟物层次 |

---
---