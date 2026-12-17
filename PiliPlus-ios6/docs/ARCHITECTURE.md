# ARCHITECTURE — 架构与协议设计

> 适用版本：PiliPlus-ios6 **v1.2.0**（armv7 / iOS 6.1.3）。
> 依赖基线：`LegacyNetworkKit` 冻结在 `eb85009`（本轮零改动）。

## 1. 目录与模块职责
| 目录 | 职责 |
|---|---|
| `Sources/App/` | `main.m`、`PPAppDelegate`：启动、URL Scheme、内存警告、自测触发、启动时应用缓存上限（读 `PPPreferences` 新默认 256 MB / 128 MB）。 |
| `Sources/Core/` | `PPNetworkClient`（LNK 封装、控制面/媒体面）、`PPCookieStore`、`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPProcessMetrics`、`PPPreferences`（按频道排版 + 新默认值）、`PPProgressStore`、`PPHeartbeatManager`、`PPQRCodeGenerator`。 |
| `Sources/API/` | `PPAPIConstants`、`PPFeedAPI`、`PPReplyAPI`、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`（已移除未读通知）、`PPVideoAPI`：纯数据模型 + 业务接口；`PPVideoPageInfo/PPVideoViewInfo` 解析 `dimension`。 |
| `Sources/Media/` | `PPVideoProxyServer`（本地 Range 代理）、`PPVideoAccelCache`（有界 LRU 分块缓存，默认 256 MB，无锁磁盘 I/O）、`PPPlayerController`（全局单例 AVPlayer，固定 1.0x，seek/后台态看门狗收敛）。 |
| `Sources/Image/` | `PPImageCache`（JPG 裁剪、内存 10MB/磁盘有界 LRU 默认 128 MB、后台圆形头像预裁剪）、`PPImageView`（异步图片视图，列表零转圈；`setAvatarURLString:diameter:` 零 layer 圆角）。 |
| `Sources/UI/` | 4-Tab 根控制器与全部页面、`PPTheme`（表情回退保留方括号）、`PPVideoCell`、`PPQualityMenuView`（可内嵌 overlay）、`PPLoadingOverlayView`、`PPStateFooterView`、`PPPlayerStatusHUD`（半透明深色胶囊）。 |
| `Sources/Debug/` | 仅 `ENABLE_AUTOTEST=1` 编译：Runner、Phase1A/1B/2/3、Bugfix（含 `p1`/`switch5`/`hotstart`/`failover`/`qn80`/`screens`/`v120`）。 |
| `scripts/` | 构建、门禁、部署、自测、热替换、打包、资源生成（含全屏图标像素校验）。 |

## 2. 核心数据流

### 2.1 网络层
`UI/API` → `PPNetworkClient` → `LegacyNetworkKit`（`LNKClient`）。
- `PPNetworkClient` 创建两个独立 `LNKClient`：`_controlClient`（API JSON / 图片数据）与 `_mediaClient`（视频流、预热、头部预取、CDN 测速）。
- `LegacyNetworkKit`（`eb85009`）：单网络线程 + `curl_multi`；**递归锁 `CURLSH`** 共享 `CURL_LOCK_DATA_DNS`；`CURL_LOCK_DATA_SSL_SESSION` 不共享；`CURLMOPT_MAXCONNECTS=8`；`LNKMediaStream` 完成/取消后清空全部回调 block。
- 请求头：API 固定 `Accept-Encoding: gzip`（禁 `br`）；媒体流固定 `identity` + `Referer` + 桌面 Safari UA；图片域不注入 Cookie。

### 2.2 视频播放链路
`PPVideoDetailViewController` → `PPVideoAPI.viewInfoForBVID:`（解析 `data.dimension` 与 `pages[i].dimension`）→ `probePlayUrlsWithAid:`（Route C 与 A 并发，B 仅兜底）→ 选定路线 → `PPVideoProxyServer.registerURLs:` → `PPPlayerController -prepareWithURL:` → AVPlayer。
- 路线顺序：默认 C（TV）→ A（Web）→ B；设置可切 Web 优先。
- 代理：解析 `Range`；仅当缓存**完整覆盖**请求范围时本地回 206；否则走上游流式；单候选 `connectTimeout=2.5s`，启动预算 6.5s；路线看门狗 8s。`writeHeadersForResponse:noBody:` 对 416/204 写 `Content-Length: 0`（HEAD 保留资源长度；416 回填 `Content-Range: bytes */total`）；看门狗在 `@synchronized(self)` 内快照 `_attemptStart/_windowStart/_upstreamBytesReceived/_windowBytes`。
- 加速缓存：`Library/Caches/PPVideoAccelCache`，分块 256 KB，LRU，默认上限 256 MB。见 2.4。
- 播放器：全局单例，固定 1.0x（`setPlaybackRateValue:` 仅为兼容保留，恒钳制 1.0x）；`_wantsPlayback` + 2 Hz 看门狗；`seekToTime:` 期间 `_seeking=YES` 使看门狗跳过补 `play`；收到 `UIApplicationDidEnterBackgroundNotification` 主动 pause、清 `_wantsPlayback` 并停看门狗；失败/换线 `resetPlayerInstance`；`_routeGeneration` 隔离迟到回调。
- 竖屏视频：`PPVideoViewInfo.isPagePortraitAtIndex:` 按当前分 P 判定（`rotate==1` 宽高互换，有效 `height>width` 即竖屏）；`handlePlayerReady:` 中 `playerTrackIndicatesPortrait:` 读取视频轨 `AVPlayerItemTrack.assetTrack` 的 `naturalSize`+`preferredTransform` 作二次校验兜底；`applyPortraitState:` 统一重算 `_playerContainer/_segment/_infoContainer/_commentsContainer/_commentsTable` 与 HUD frame。横屏详情 320×180 / 全屏 480×320 旋转 overlay；竖屏详情 320×250 / 全屏正向 320×480 不旋转、清晰度菜单内嵌 `_fullscreenOverlay` 正向居中。

### 2.3 起播优化（v1.1.0 起保留）
- 起播只等 `/x/web-interface/wbi/view`；`related` 与云端进度后台并行、ready 后回填/续播。
- 路线选定即 `warmConnectionForURL:` + `PPVideoAccelCache` 头部预取（media 通道）。
- 相关推荐视图**分批渲染**（每批 2、上限 20、generation 防过期），避免主线程长阻塞（`DETAIL_REBUILD_MS` 实测 16.5 ms）。

### 2.4 加速缓存并发模型（v1.2.0，审计 P1-1/P1-2）
- **记账**：`.part` 每次成功落盘立即按实际增长量计入 `_cachedBytes`；`.part` 封为 `.chunk` 只加“封块后大小 − 已记账的 part 大小”的差值；`_bytesStored` 仅封块成功时累计。冷启动（首次 store/setMaxDiskBytes/`reconcileDiskUsage`）对目录做一次磁盘对账；`clearAllCache` 递增 `_generation`、内存清零并异步删目录；旧代次回填被 generation 校验丢弃。
- **锁与 I/O 解耦**：所有磁盘读写、mtime 更新、目录扫描、淘汰、孤立文件清扫都在私有串行队列 `com.piliplus.ios6.videoaccelcache.io`；全局 `NSLock` 只保护内存计数/`_totals`/`_knownFileSizes`/`_prefetchKeys`，持有期间不做任何磁盘 I/O。`cachedDataForMediaKey:` 在 I/O 队列读盘后回锁更新命中统计；`setMaxDiskBytes:` 同步派发到 I/O 队列执行淘汰后再返回（调用方立即可见新上限）。
- **淘汰**：`evictIfNeededOnIO:` 单次 `contentsOfDirectoryAtPath:` + mtime 排序，按最旧优先删除 chunk/part，同时清理无对应数据的 `.meta`，最后按实际剩余量回填 `_cachedBytes`；`sweepOrphansOnIO` 每 8 次 store 运行，清理超过 10 分钟或缺少 `.meta` 的孤立 `.part` 与无数据的 `.meta`。
- **在途积压上限**：`storeUpstreamData:` 在锁内检查 `_queuedStoreBytes < 1 MB`，并用 `_knownFileSizes` 预过滤已封块与乱序（`within > partSize`）数据，超限直接丢弃（缓存为 best-effort，不影响播放正确性），避免代理高速下行时排队 `NSData` 滞留导致 RSS 抬升。
- **Range 红线**：仅当缓存完整覆盖请求 Range 且 `servedLength == requested`、`cacheEnd < totalLength` 时由代理回 206；否则走上游。

## 3. 协议与媒体红线
- API：`Accept-Encoding: gzip`，禁止 `br`。
- 视频：仅单文件 H.264(`codecid=7`) + AAC 的 `.mp4`；`durl.count==1`；拒绝 FLV / DASH / HEVC / AV1 / 多段 durl。
- 画质：登录态 `qn=80` 实测服务端降级为 `quality=64`；单文件 MP4 仅 **720P/360P**，禁止虚标 1080P/480P；默认请求 360P（qn=16），可切 720P。
- 图片：强制 HTTPS + JPG 裁剪（列表 `@320w_200h_1c`、头像 `@96w_96h_1c`/`@160w_160h_1c`、查看器 `@640w.jpg`）；`hdslb.com`/`biliimg.com` 不注入 Cookie。
- 二维码：纯 C 位图编码，禁止 `CIQRCodeGenerator`。
- CDN：手动偏好只改写 `upos-*`；Akamai / mcdn Host 永不改写。
- 未读通知：v1.2.0 起不再调用 `/x/msgfeed/unread`。
