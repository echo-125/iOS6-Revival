# ARCHITECTURE — 架构与协议设计

> 适用版本：PiliPlus-ios6 **v1.3.1**（armv7 / iOS 6.1.3）。
> 依赖基线：`LegacyNetworkKit` 保持 `eb85009`（v1.3.0/v1.3.1 零改动；共享 CA 实验无收益已回退）。

## 1. 目录与模块职责
| 目录 | 职责 |
|---|---|
| `Sources/App/` | `main.m`、`PPAppDelegate`：启动、URL Scheme、内存警告、自测触发、启动时应用缓存上限（读 `PPPreferences` 默认 256 MB / 128 MB）。 |
| `Sources/Core/` | `PPNetworkClient`（LNK 封装）、`PPCookieStore`、`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPProcessMetrics`、`PPPreferences`（按频道排版 + 新默认值）、`PPProgressStore`、`PPHeartbeatManager`、`PPQRCodeGenerator`。 |
| `Sources/API/` | `PPAPIConstants`、`PPFeedAPI`（v1.2.1：热搜榜单/搜索发现/默认词真实关键词/空间排序 + 自测请求记录）、`PPReplyAPI`（`PPCleanCommentMessage` 表情码清理）、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`（v1.2.1：稍后再看 WBI 参数与分页/错误码回传）、`PPVideoAPI`（`dimension`）。 |
| `Sources/Media/` | `PPVideoProxyServer`（完整 206 + 缓存前缀无缝续流）、`PPVideoAccelCache`（256 MB 磁盘 + 24 MB RAM LRU + 2 MB 首部预取）、`PPPlayerController`（固定 1.0x，seek/后台看门狗收敛）。 |
| `Sources/Image/` | `PPImageCache`（场景化 JPG 75q、48 MB 内存池/真实位图字节 O(1) 记账、ImageIO 后台解码、磁盘 128 MB、JSON/滚动前瞻预取与 in-flight 去重）、`PPImageView`（10 并发下载队列 + 3 并发解码队列、复用取消、URL+generation 防过期、零 layer 圆角头像）。 |
| `Sources/UI/` | 4-Tab 根控制器与页面；`PPSearchViewController`（v1.2.1 三段式搜索首页 + 搜索按钮/默认词）；`PPHotSearchRankViewController`（完整热搜榜单二级页）；`PPQualityMenuView`（v1.2.1 回调生命周期修复）；`PPStateFooterView`（空 Idle 隐藏）；`PPSpaceViewController`（投稿排序栏）；`PPUserVideoListViewController`（稍后再看分页/刷新/重试）；`PPTheme`（已移除 emojiText 映射）。 |
| `Sources/Debug/` | 仅 `ENABLE_AUTOTEST=1` 编译：Runner、Phase1A/1B/2/3、Bugfix（`p1`/`switch5`/`hotstart`/`failover`/`qn80`/`screens`/`v120`/`v121`）。 |
| `scripts/` | 构建、门禁、部署、自测、打包、资源生成（全屏图标像素校验）。 |

## 2. 核心数据流

### 2.1 网络层
`UI/API` → `PPNetworkClient` → `LegacyNetworkKit`（`LNKClient`）。
- `_controlClient`（API JSON / 图片）与 `_mediaClient`（视频流、预热、预取、CDN 测速）双客户端。
- `LegacyNetworkKit`（`eb85009`）：单网络线程 + `curl_multi`；**递归锁 `CURLSH`** 仅共享 `CURL_LOCK_DATA_DNS`；`LNKMediaStream` 完成/取消后清空回调 block。
- 请求头：API `Accept-Encoding: gzip`（禁 br）；媒体流 `identity` + `Referer` + 桌面 Safari UA；图片域不注入 Cookie；Cookie 仅针对匹配域自动携带。

### 2.2 视频播放链路
`PPVideoDetailViewController`：列表已有 `aid + cid` 时在 t=0 并发 `viewInfoForBVID:` 与 `probePlayUrlsWithAid:`（C、A 并发，B 兜底）；无 cid 入口保留 `/view → playurl` 串行回退。`playurl` 结果按 `bvid + cid + qn + activeAccountKey` 内存缓存 10 分钟，播放失败立即失效。随后 `PPVideoProxyServer.registerURLs:` → `PPPlayerController prepareWithURL:` → AVPlayer。
- 代理：Range 解析；仅缓存**完整覆盖**请求 Range 时本地 206；否则走上游；416/204/HEAD 由 `writeHeadersForResponse:noBody:` 写 `Content-Length: 0`（HEAD 保留长度；416 回填 `Content-Range: bytes */total`）；看门狗读取计数在 `@synchronized(self)` 内快照。
- 加速缓存：`Library/Caches/PPVideoAccelCache`，256 KB 分块，磁盘默认 256 MB；`_cachedBytes` 增量记账；所有磁盘 I/O 在私有串行队列，全局 `NSLock` 只保护内存状态；在途 `_queuedStoreBytes` 上限 2 MB。v1.3.1 增加 24 MB RAM LRU（256 KB 对齐，每 key 顺序接收上限 4 MB）和 2 MB 头部预取；`clearRAMCache` 只清内存保留磁盘。
- 代理续流：当 AVPlayer 请求完整声明的 Range 且本地已有缓存前缀（完整覆盖或 >=128 KB/过半）时，先回完整 206 头并立即发送前缀，再从 `start+served` 发起 Range 上游无缝续传；409/错误/超时仍沿用多候选切换。
- 播放器：全局单例，固定 1.0x；`_seeking` 期间看门狗跳过补 play；进入后台 `applicationDidEnterBackground:` 主动 pause 并清 `_wantsPlayback`；失败/换线 `resetPlayerInstance`。
- 竖屏/横屏：`PPVideoViewInfo.isPagePortraitAtIndex:` 按分 P 判定；`handlePlayerReady:` 读取 `AVPlayerItemTrack.assetTrack` 的 `naturalSize`+`preferredTransform` 二次校验；`applyPortraitState:` 重算 `_playerContainer/_segment/_infoContainer/_commentsContainer/_commentsTable`。横屏详情 320×180 / 全屏 480×320（旋转 overlay）；竖屏详情 320×250 / 全屏正向 320×480（不旋转），清晰度菜单内嵌当前宿主（window 或 `_fullscreenOverlay`）。

### 2.3 播放控制与清晰度切换（v1.2.1）
- 控件：`_backButton`(44×44)、`_qualityButton`(64×44)、`_playButton`(44×44)、`_fullscreenButton`(44×44)，均显式 `clearColor`、无 border/cornerRadius；上方/下方为预渲染 `player_scrim_top/bottom` 渐变。顶栏标题 320 宽时 198pt，紧邻清晰度按钮。
- `selectQuality:` 只列 720P(64)/360P(16)，创建 `PPQualityMenuView` 并以强引用 `_qualityMenu` 持有；`onDismiss` 清空；`menu.onSelect`（weakSelf）回调 `switchQualityToQN:`。
- `switchQualityToQN:` 以 `_currentRoute.quality`（实际画质）作当前值判等；点击其他档位时 `_selectedQN=qn`、保存进度位置为 `_pendingSeekTime`、`_pendingSeekPending=(pos>=1.0)`、`_autoPlayOnReady=wasPlaying`，HUD 显示“正在切换清晰度…”后 `startPlaybackForCurrentPageUsingResume:NO` 重新探测/建代理/起播；`handlePlayerReady:` 执行 pending seek 并恢复播放。
- `PPQualityMenuView -rowTapped:` 先在局部强引用保留 self 与回调 copy，再 `removeFromSuperview`，最后执行回调（修复“点 720P 无反应”的悬空访问根因）。

### 2.4 评论（v1.2.1）
- `PPReplyAPI` 的 `PPReplyItem -initWithDictionary:` 对 `content.message` 调用 `PPCleanCommentMessage(message, content.emote)`：1) 若 `content.emote` 为字典，按 key 长度降序从文本中剔除所有 key；2) 兜底正则扫描剩余 `[...]`，仅当为“明确的 B 站表情码”（含 `_` 或经典表情名集合；普通 `[1]`/`[某资料]` 保留）才剔除；3) 折叠连续空白并 trim；4) 原文本非空但清理后为空 → 返回“（仅表情）”。主楼与楼中楼同路径。
- `PPCommentCell` 直接渲染 `reply.message`；`PPTheme` 不再有 `emojiText:`。

### 2.5 搜索（v1.2.1）
- 搜索首页（`PPSearchStateIdle`）：`UITableView` 普通样式，三段自定义顺序：
  1. **搜索历史**（`_history` 非空才存在）：44pt 头栏“搜索历史” + 右侧“清空”按钮(44pt)；行高 44。
  2. **搜索发现**（`discoverWordsWithError:`）：44pt 头栏“搜索发现” + 右侧“换一换”；数据行由 `PPSearchDiscoverCell` 提供两个 148×44pt 文本标签按钮（clearColor）。
  3. **B站热搜**（`hotSearchWordsWithLimit:10`）：头栏 30pt“B站热搜”；10 行 `PPHotWordCell`（序号/关键词/可选热标签）+ 末行“完整榜单 ›”按钮（`PPHotRankEntryCell` 内 44pt 按钮）。切换 `PPSearchState` 时 `updateLayoutForState` 仅对 Results 挂 `_stateFooter`，Idle/Suggestions 时 `tableFooterView=nil`。
- `submitSearchFromBar`（右侧“搜索”按钮与键盘搜索键共用）：输入为空/全空白时依次取 `_defaultQueryKeyword`（`/x/web-interface/wbi/search/default` 的 `name`）→ `_defaultKeyword`（`show_name`）→ 首条热搜 → 首条发现词；然后 `searchWithKeyword:`。`UISearchBar` 内部 `UITextField.enablesReturnKeyAutomatically=NO`。
- 接口（只读，均带类型防御）：
  - 默认词：`GET /x/web-interface/wbi/search/default`（WBI 签名空参）→ `data.name`（真实关键词）/`data.show_name`（展示）。
  - 热搜榜：`GET https://api.bilibili.com/x/v2/search/trending/ranking?limit=N` → `data.list[]`（`keyword, show_name, icon, recommend_reason, position...`）与 `data.top_list[]`；`limit=10` 用于首页，`limit=50` + `includeTop=YES` 用于完整榜单（合计 51 条）；解析为 `PPFeedHotWord{rank,keyword,showName,tagText,isTop}`；首页榜单失败时回退 `https://s.search.bilibili.com/main/hotword`。
  - 搜索发现：`GET https://app.bilibili.com/x/v2/search/recommend?build=8430300&channel=master&version=8.43.0&c_locale=zh_CN&mobi_app=android&platform=android&s_locale=zh_CN&from=2` → `data.list[]`（`keyword, show_name, title`）解析为 `PPFeedDiscoverWord{keyword,showName,reasonText}`；与原版 PiliPlus `SearchHttp.searchRecommend` 一致。`换一换` 重新请求，若顺序相同则对半轮转以产生可见变化。
- `PPHotSearchRankViewController`：二级页，标题“热搜榜单”，`UITableView` 行高 44 + `UIRefreshControl` + `PPLoadingOverlayView` + `PPStateFooterView`（失败可重试）；行由 `PPHotWordCell` 显示序号/置顶、`showName`、标签文本（`recommend_reason` 优先，`icon` 非空显示“热”）；点击行调用 `onSelectKeyword(keyword)`（搜索页立即 `searchWithKeyword:`）后 pop。

### 2.6 稍后再看 / UP 空间（v1.2.1）
- `PPPersonalAPI -toViewItemsWithPage:hasMore:error:`：`GET /x/v2/history/toview/web`，WBI 签名参数 `{pn, ps:20, viewed:0, key:"", asc:"false", need_split:"true", web_location:333.881}`（与原版 `UserHttp.seeYouLater` 一致），自动带登录 Cookie；`getJSONPath:...outCode:error:` 将业务码回传并生成 NSError；解析 `data.list[]`（`stat.view`、`owner.name`、`progress` 等兼容），`hasMore = items>=20 || data.count > pn*20`。`PPUserVideoListViewController`：`_tableView.alwaysBounceVertical=YES`；ToView/Fav 均支持 `loadNextPageIfNeeded`；`refreshTriggered:` 在 `_loading` 时排队 `_pendingReload` 并立即 `endRefreshing`；失败时 `_emptyLabel` 显示网络提示、`_stateFooter` Failed 可点重试。
- `PPFeedAPI -spaceVideosWithMid:page:order:error:`：`/x/space/wbi/arc/search` WBI 参数 `order=pubdate|click`（另有 `mid,ps:30,tid:0,pn,keyword:"",platform:"web",order_avoided:"true",web_location:333.1387` 与随机 dm 参数）。`PPSpaceViewController`：`_sortBar` 高 32pt（白底、底部 0.5pt 分隔），`_countLabel` 左“投稿 N”；`_newestButton/_clickButton` 为加在 `self.view` 的 88×44 按钮（center 与 32pt 条对齐，可超出条体捕获触摸）；`selectSortOrder:` 清空 `_items`、`_page=1`、`_hasMore=YES`、`_loadToken++`、显示 `PPLoadingOverlayView`，0.35s `NSTimer` 后 `loadCardAndFirstPage`；`loadCardAndFirstPage`/`loadMore` 均带 token 校验与 `@sortOrder` 捕获；`_stateFooter` 失败态可重试。

## 3. 协议与媒体红线
- API：`Accept-Encoding: gzip`，禁止 `br`。
- 视频：仅单文件 H.264(`codecid=7`) + AAC 的 `.mp4`；`durl.count==1`；拒绝 FLV/DASH/HEVC/AV1/多段 durl。
- 画质：只开放 720P/360P；默认请求 360P（qn=16），可切 720P。
- 图片：强制 HTTPS + JPG 裁剪（单列 `@240w_150h_1c_75q`、双列 `@300w_188h_1c_75q`、动态 `@320w_180h_1c_75q`、头像 `@96w_96h_1c_75q`/`@160w_160h_1c_75q`、查看器 `@640w.jpg`）；ImageIO 后台解码 + 位图展开，48 MB 内存池与 in-flight URL 去重，内存警告立即清空；`hdslb.com`/`biliimg.com` 不注入 Cookie。
- 二维码：纯 C 位图，禁止 `CIQRCodeGenerator`。
- CDN：手动偏好只改写 `upos-*`；Akamai/mcdn Host 永不改写。
- 未读通知：不调用 `/x/msgfeed/unread`；倍速：不提供。
