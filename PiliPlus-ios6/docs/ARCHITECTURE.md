# ARCHITECTURE — 架构与协议设计

> 适用版本：PiliPlus-ios6 **v1.1.0**（armv7 / iOS 6.1.3）。
> 依赖基线：`LegacyNetworkKit` 冻结在 `b88ca7d`。

## 1. 目录与模块职责
| 目录 | 职责 |
|---|---|
| `Sources/App/` | `main.m`、`PPAppDelegate`：启动、URL Scheme、内存警告、自测触发、启动时应用缓存上限。 |
| `Sources/Core/` | `PPNetworkClient`（LNK 封装、控制面/媒体面）、`PPCookieStore`、`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPProcessMetrics`、`PPPreferences`、`PPProgressStore`、`PPHeartbeatManager`、`PPQRCodeGenerator`。 |
| `Sources/API/` | `PPAPIConstants`、`PPFeedAPI`、`PPReplyAPI`、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`、`PPVideoAPI`：纯数据模型 + 业务接口。 |
| `Sources/Media/` | `PPVideoProxyServer`（本地 Range 代理）、`PPVideoAccelCache`（有界 LRU 分块缓存）、`PPPlayerController`（全局单例 AVPlayer）。 |
| `Sources/Image/` | `PPImageCache`（JPG 裁剪、内存 10MB/磁盘有界 LRU）、`PPImageView`（异步图片视图，列表零转圈）。 |
| `Sources/UI/` | 4-Tab 根控制器与全部页面、`PPTheme`、`PPVideoCell`、`PPQualityMenuView`、`PPLoadingOverlayView`、`PPStateFooterView`、`PPPlayerStatusHUD`。 |
| `Sources/Debug/` | 仅 `ENABLE_AUTOTEST=1` 编译：Runner、Phase1A/1B/2/3、Bugfix（含 `p1`/`switch5`/`hotstart`/`failover`/`qn80`/`screens`）。 |
| `scripts/` | 构建、门禁、部署、自测、热替换、打包、资源生成。 |

## 2. 核心数据流

### 2.1 网络层
`UI/API` → `PPNetworkClient` → `LegacyNetworkKit`（`LNKClient`）。
- `PPNetworkClient` 创建两个独立 `LNKClient`：`_controlClient`（API JSON / 图片数据）与 `_mediaClient`（视频流、预热、头部预取、CDN 测速）。
- `LegacyNetworkKit`：单网络线程 + `curl_multi`；`b88ca7d` 引入**递归锁 `CURLSH`**，共享 `CURL_LOCK_DATA_DNS`；`CURL_LOCK_DATA_SSL_SESSION` **不共享**（与每 handle 独立 `SSL_CTX` 不兼容）；`CURLMOPT_MAXCONNECTS=8`。
- 请求头：API 固定 `Accept-Encoding: gzip`（禁 `br`）；媒体流固定 `identity` + `Referer` + 桌面 Safari UA；图片域不注入 Cookie。

### 2.2 视频播放链路
`PPVideoDetailViewController` → `PPVideoAPI.probePlayUrlsWithAid:`（**Route C 与 A 并发**，B 仅兜底）→ 选定路线 → `PPVideoProxyServer.registerURLs:` → `PPPlayerController -prepareWithURL:` → AVPlayer。
- 路线顺序：默认 **C（TV）→ A（Web）→ B**；设置可切 Web 优先（A→C→B）。
- 代理：解析 `Range`；仅当缓存**完整覆盖**请求范围时本地回 `206`；否则走上游流式；单候选 `connectTimeout=2.5s`，启动预算 6.5s；路线看门狗 8s。
- 加速缓存：`Library/Caches/PPVideoAccelCache`，分块 256KB，LRU；`_cachedBytes` 增量维护，热路径不扫描目录；支持头部预取（media 通道、单并发）。
- 播放器：全局单例；`_wantsPlayback` + 2Hz 看门狗；失败/换线 `resetPlayerInstance`；`_routeGeneration` 隔离迟到回调。

### 2.3 起播优化（v1.1.0）
- 起播只等 `/x/web-interface/wbi/view`；`related` 与云端进度后台并行、ready 后回填/续播。
- 路线选定即 `warmConnectionForURL:` + `PPVideoAccelCache` 头部预取（media 通道）。
- 相关推荐视图**分批渲染**（每批 2、上限 20、generation 防过期），避免主线程长阻塞。

## 3. 协议与媒体红线
- API：`Accept-Encoding: gzip`，禁止 `br`。
- 视频：仅单文件 H.264(`codecid=7`) + AAC 的 `.mp4`；`durl.count==1`；拒绝 FLV / DASH / HEVC / AV1 / 多段 durl。
- 画质：登录态 `qn=80` 实测服务端降级为 `quality=64`；单文件 MP4 仅 **720P/360P**，禁止虚标 1080P/480P。
- 图片：强制 HTTPS + JPG 裁剪（列表 `@320w_200h_1c`、头像 `@96w_96h_1c`、查看器 `@640w.jpg`）；`hdslb.com`/`biliimg.com` 不注入 Cookie。
- 二维码：纯 C 位图编码，禁止 `CIQRCodeGenerator`。
- CDN：手动偏好只改写 `upos-*`；Akamai / mcdn Host 永不改写。
