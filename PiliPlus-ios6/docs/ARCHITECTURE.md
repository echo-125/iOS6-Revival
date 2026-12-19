# ARCHITECTURE — 架构与协议设计

> 适用版本：PiliPlus-ios6 **v1.3.2**（armv7 / iOS 6.1.3；已从 `perf/v1.3.0` 合回 `main`）。
> 依赖基线：`LegacyNetworkKit` 保持 `eb85009`（v1.3.0/v1.3.1/v1.3.2 零改动；共享 CA 实验无收益已回退）。

## 1. 目录与模块职责
| 目录 | 职责 |
|---|---|
| `Sources/App/` | `main.m`、`PPAppDelegate`：启动、URL Scheme、内存警告、自测触发、启动时应用缓存上限（读 `PPPreferences` 默认 256 MB / 128 MB）。 |
| `Sources/Core/` | `PPNetworkClient`（LNK 封装）、`PPCookieStore`、`PPWbiSigner`、`PPAppSigner`、`PPRiskInit`、`PPQueryCodec`、`PPProcessMetrics`、`PPPreferences`（按频道排版 + 新默认值）、`PPProgressStore`、`PPHeartbeatManager`、`PPQRCodeGenerator`。 |
| `Sources/API/` | `PPAPIConstants`、`PPFeedAPI`（v1.2.1：热搜榜单/搜索发现/默认词真实关键词/空间排序 + 自测请求记录）、`PPReplyAPI`（`PPCleanCommentMessage` 表情码清理）、`PPAuthAPI`、`PPDynamicAPI`、`PPProfileAPI`、`PPPersonalAPI`（v1.2.1：稍后再看 WBI 参数与分页/错误码回传）、`PPVideoAPI`（`dimension`）。 |
| `Sources/Media/` | `PPVideoProxyServer`（完整 206 + 缓存前缀无缝续流）、`PPVideoAccelCache`（256 MB 磁盘 + 24 MB RAM LRU + 2 MB 首部预取）、`PPPlayerController`（固定 1.0x，seek/后台看门狗收敛）。 |
| `Sources/Image/` | `PPImageCache`（场景化 JPG 75q、48 MB 内存池/真实位图字节 O(1) 记账、ImageIO 后台解码、磁盘 128 MB、JSON/滚动前瞻预取与 in-flight 去重）、`PPImageView`（10 并发下载队列 + 3 并发解码队列、复用取消、URL+generation 防过期、零 layer 圆角头像）。 |
| `Sources/UI/` | 4-Tab 根控制器与页面；`PPSearchViewController`（v1.3.2 卡片化搜索初始页：48 pt 搜索栏、流式历史胶囊、2 列发现网格、热搜前 10 + 完整榜单入口；结果态保持 v1.2.1）；`PPHotSearchRankViewController`（v1.3.2 `PPHotWordCell` 统一排名配色/微标/轻箭头 + 51 条榜单页）；`PPQualityMenuView`（v1.2.1 回调生命周期修复）；`PPStateFooterView`（空 Idle 隐藏）；`PPSpaceViewController`（投稿排序栏）；`PPUserVideoListViewController`（稍后再看分页/刷新/重试）；`PPTheme`（已移除 emojiText 映射）。 |
| `Sources/Debug/` | 仅 `ENABLE_AUTOTEST=1` 编译：Runner、Phase1A/1B/2/3、Bugfix（`p1`/`switch5`/`hotstart`/`failover`/`qn80`/`screens`/`v120`/`v121`/`v132`）。`v132` 为 v1.3.2 搜索页 + 图标专项（15 项专项 + 5 项基础）。 |
| `scripts/` | 构建、门禁、部署、自测、打包、资源生成（`make_assets.py`：4× 超采样 iOS 6 玻璃图标、12 组搜索可拉伸 PNG、全屏图标像素校验、`verify_app_icons()`）。 |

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

### 2.5 搜索（v1.3.2）
- **状态机**：`PPSearchStateIdle / Suggestions / Results`；`updateLayoutForState` 在结果态恢复原生白/分组列表背景与分隔线，在 Idle/Suggestions 用 `[PPTheme groupBackground]`（`#F4F4F4`）画布并关闭系统分隔线；Results 才挂 `_stateFooter`，Idle/Suggestions 保持 `tableFooterView=nil`。
- **顶部 48 pt 搜索栏**：`_searchBackdrop` 纯白 48 pt（y=0）+ 底部 `PPSearchHairline()`（@2x 0.5 pt = 1 物理像素）`#E5E5E5`；`_searchBar` 保持 `UISearchBar` 实例（frame `(0,2,width-58,44)`），`backgroundImage = resizable(search_bar_bg)`、`searchFieldBackgroundImage(Normal/Highlighted) = resizable(search_field_bg, caps 14)`（`#F2F3F5` 全圆角 30 pt）、`setImage:forSearchBarIcon:UISearchBarIconSearch` 用 `search_icon.png`；`_searchButton` 58×44 pt（`(width-58,2)`）粉色 14.5 pt 粗体；placeholder 仍由 `loadDiscoveryWords` 设为 `大家都在搜：<show_name>`；内部 `UITextField.enablesReturnKeyAutomatically=NO` 由递归查找设置。`_controls` y=48（结果态表 y=90），表 y=48（Idle/Suggestions）。
- **卡片骨架**：`PPSearchSectionHeaderHeight=54`（`PPSearchCardGap=10` 透明顶条 + 44 pt 白卡标题行）；`landingHeaderForKind:width:` 返回每块 header：白卡内缩 `PPSearchCardInset=12`、1 物理像素 `#E5E5E5` 上/下/左/右线与标题行底分隔、粉色 3×14 pt 竖条、14.5 pt 粗体标题与右侧 44 pt 高操作按钮。**不实现 section footer（高度恒 0）**：iOS 6 plain table 的 footer 会吸底/错位成灰条并遮住内容；10 pt 间距由 header 顶条形成。所有行 cell 白色 `_cardView` 内缩 12 pt，自身画左右（及末行底）边线。
- **搜索历史** `PPSearchHistoryTagsCell`：只有 `_history` 非空才有该 section，`numberOfRows=1`；`PPSearchHistoryLayout(words, contentWidth, frames, maxCount=10, &rows)` 用 `sizeWithFont:constrainedToSize:lineBreakMode:` 计算每枚胶囊宽（`max(44, textW+24)`，上限 = 内容宽 `320-24-24=272`），纯 C 流式换行，最多 3 行；VC 行高 = 实际行数 × 44；cell 内每枚胶囊是一个 44 pt 高 `UIButton`（tag=i，`onSelectWord` 回调），可视胶囊 `search_tag_bg.png`（resizable caps 16）为 30 pt 高、垂直居中；`#333333` 13 pt、`NSLineBreakByTruncatingTail`。`清空` 72×44 pt 调 `clearHistoryTapped` 清 NSUserDefaults 并刷新；因多标签同行，`canEditRowAtIndexPath:` 返回 `NO`（不使用整行 swipe-delete）。
- **搜索发现** `PPSearchDiscoverCell`：`numberOfRows = ceil(discoverCount/2)`，行高 44；`_leftButton/_rightButton` 直接是 `contentView` 子视图（v121 测试直接遍历取第一个可见 UIButton）；frame 在 `layoutSubviews` 用 `(cardW - 16 - 10)/2 = 135 pt`，x=20 与 165；`backgroundImage` 为 `search_discover_bg`/`search_discover_bg_hl`（resizable caps 12，`#F7F8FA`），文字 `#333333` 13 pt、左对齐、`contentEdgeInsets(0,12,0,8)`、尾部省略；`换一换` 92×44 pt（title+`search_refresh.png`），`refreshDiscover` 重新请求并在顺序相同时半轮转。
- **热搜前 10 + 入口**：`numberOfRows = hotCount + 1`（固定 11，v121 用 rows==11 找 hot section）。`PPHotWordCell` 的 `configureWithHotWord:displayRank:style:topEdge:bottomEdge:`：`PPHotWordStyleLanding` 行高 40、无箭头、`cardX=12`、rank 列 x=17 宽 34 居中、word x=53、右侧 badge 28×18 位于 x=270；`PPHotWordStyleRankCard` 行高 44、有 `›`（x=288）与 badge（x=256）、首末行上下边线、非末行细分隔线。统一词表 `PPHotRankTint` 1=#FB7299、2=#FF6B00、3=#F5A623、默认 #999999；`PPHotBadgeGlyph` 把 API `tagText` 归一为 新/热（含“新”→新，否则非空→热）；置顶行 `_rankBadgeView`（`search_badge_top` 34×18）+ `_rankLabel` 白色“置顶”；普通 top3 粗体/较大。`PPSearchHotEntryCell` 内含 `_entryButton`（tag 7788，`onTap`→`openHotRank`），296×44 pt，标题 `查看完整榜单 ›`，底图 `search_entry_bg(_hl)`。`热搜` 标题行右侧 `完整榜单 ›` 亦调 `openHotRankTapped:`。
- **完整热搜榜单** `PPHotSearchRankViewController`：`_tableView.rowHeight=44`、无系统分隔线、背景 `#F4F4F4`、`contentInset(10,0,10,0)`、`alwaysBounceVertical=YES`；`cellForRow` 用 `PPHotWordStyleRankCard` 并按首/末行传边线；`reloadHotRank` 拉 `hotSearchWordsWithLimit:50 includeTop:YES` 合并 `top_list`（共 51 条）→`_items`；`_refreshControl`、`_loadingOverlay`、`_footerView`（失败可点重试）不变；`didSelectRow` 先 `onSelectKeyword(keyword)` 再 `popViewControllerAnimated:`。
- **数据接口（只读、带类型防御，沿用 v1.2.1）**：默认词 `GET /x/web-interface/wbi/search/default`（WBI 空参）`data.name`（真实关键词）/`show_name`（展示）；热搜 `GET https://api.bilibili.com/x/v2/search/trending/ranking?limit=N`（`data.list` + `includeTop` 时 `data.top_list`，首页失败回退 `s.search.bilibili.com/main/hotword`）；发现 `GET https://app.bilibili.com/x/v2/search/recommend?...android params` → `data.list[]`。`submitSearchFromBar` 空输入回退顺序：`_defaultQueryKeyword`（name）→ `_defaultKeyword`（show_name）→ 首条热搜 → 首条发现词。

### 2.6 稍后再看 / UP 空间（v1.2.1）
- `PPPersonalAPI -toViewItemsWithPage:hasMore:error:`：`GET /x/v2/history/toview/web`，WBI 签名参数 `{pn, ps:20, viewed:0, key:"", asc:"false", need_split:"true", web_location:333.881}`（与原版 `UserHttp.seeYouLater` 一致），自动带登录 Cookie；`getJSONPath:...outCode:error:` 将业务码回传并生成 NSError；解析 `data.list[]`（`stat.view`、`owner.name`、`progress` 等兼容），`hasMore = items>=20 || data.count > pn*20`。`PPUserVideoListViewController`：`_tableView.alwaysBounceVertical=YES`；ToView/Fav 均支持 `loadNextPageIfNeeded`；`refreshTriggered:` 在 `_loading` 时排队 `_pendingReload` 并立即 `endRefreshing`；失败时 `_emptyLabel` 显示网络提示、`_stateFooter` Failed 可点重试。
- `PPFeedAPI -spaceVideosWithMid:page:order:error:`：`/x/space/wbi/arc/search` WBI 参数 `order=pubdate|click`（另有 `mid,ps:30,tid:0,pn,keyword:"",platform:"web",order_avoided:"true",web_location:333.1387` 与随机 dm 参数）。`PPSpaceViewController`：`_sortBar` 高 32pt（白底、底部 0.5pt 分隔），`_countLabel` 左“投稿 N”；`_newestButton/_clickButton` 为加在 `self.view` 的 88×44 按钮（center 与 32pt 条对齐，可超出条体捕获触摸）；`selectSortOrder:` 清空 `_items`、`_page=1`、`_hasMore=YES`、`_loadToken++`、显示 `PPLoadingOverlayView`，0.35s `NSTimer` 后 `loadCardAndFirstPage`；`loadCardAndFirstPage`/`loadMore` 均带 token 校验与 `@sortOrder` 捕获；`_stateFooter` 失败态可重试。

### 2.7 v1.3.2 搜索/图标资源生成（`scripts/make_assets.py`）
- **应用图标** `render_app_icon(size)`：4× 超采样绘制 → `Image.LANCZOS` 降采样；返回值 `convert('RGB')`（不透明满幅，由 iOS 6 遮罩圆角）。层序：三停渐变底 → 顶柔光（alpha 0→46）/底暗边（alpha 0→42）→ 圆角内高光镶边（模糊 0.0018S）→ 悬浮/接触投影（模糊 0.020S/0.005S）→ 圆头天线（宽 0.052S）+ 微支脚 → 白机身渐变（#FFFFFF→#E2E9F2）→ 顶部内高光/底部内暗边 → 深粉屏幕（外凹边 #B22854、内屏 #F680A4→#D13E70、顶部投射阴影、玻璃 sheen）→ 白色 `^ ^` 眼睛（带投影）+ 腮红 → 上半 40% 椭圆玻璃高光（alpha ≤60）+ 细弧边（alpha ≤120）。`generate_app_icons()` 输出 4 尺寸 + `icon_preview_512.png`（圆角遮罩）/`_square.png`；`verify_app_icons()` 断言 Resources 四尺寸为 RGB 且像素精确。
- **搜索位图** `generate_search_assets()`：`_rounded_asset(name, w, h, radius, fill)` 以 4× 超采样生成 @1x/@2x 两套 PNG；`_generate_search_refresh_icon()` 8× 采样粉色圆弧箭头（14×14 pt）；`_generate_search_magnifier_icon()` 8× 采样 `#848A93` 放大镜（15×15 pt）。全部资源随 `.app` 打包，由 `verify.sh` 检查 12 组齐全。
- **门禁** `verify.sh`：五项硬门禁之外，新增搜索位图资源存在性、4 尺寸图标 IHDR 宽高断言、`UIPrerenderedIcon=true` 与 `CFBundleIcons` 计数为 0、真实 App 位于 `/var/mobile/LegacyApps` 且 `postinst` 建 `/Applications` 软链（SpringBoard 负责圆角遮罩）、`CFBundleIconFiles` 4 项声明、`CFBundleVersion=12`（v1.4.3）、LNK 静态链接、`ca-bundle.crt` 与播放器资源检查。

### 2.8 v1.3.x 性能架构速查
| 层 | 落地机制 | 真机 3 轮中位数（摘自 v1.3.0 / v1.3.1 报告） |
|---|---|---|
| 视频入口 | 列表 `aid+cid` 透传；`/view` 与 `playurl` 并行；无 cid 串行回退；结果校验 cid/qn；`playurl` 600 s 缓存（bvid+cid+qn+accountKey，最多 32 项） | 360P 冷 `playurl` 540.0→315.5 ms（-41.5%）；热 `playurl` 331.1→28.2 ms（-91.5%）；360P 热起播 1253.6→834.3 ms（-33.4%，v1.3.0） |
| 视频缓存/预取 | 24 MB RAM LRU（256 KB 分块，256 KB 对齐，每 key 顺序接收≤4 MB）+ 磁盘 256 MB；代理完整声明 206，缓存前缀直接用 `bytes=(start+served)-end` 续流；Ready 后预测下一 P/相关推荐 2 MB 前缀预取；退出/Seek/失败/内存警告取消 | 观看 4 s 后预测切集 3975.6→1825.2 ms（-54.1%）；续流前缀约 3 ms 回响应头；原生立即切集 3650.6→4743.8 ms（CDN 波动，未提升） |
| 图片尺寸/解码 | 单列 `@240w_150h_1c_75q`、双列 `@300w_188h_1c_75q`、动态 320×180、头像 96/160、查看器 640；ImageIO 后台 `CGImageSourceCreateImageAtIndex` + 位图上下文展开 | 平均字节 -12.2%（v1.3.0）；主线程单张约 0.8 ms；冷/热主线程累计 -84.3%/-85.2%；主线程零惰性解码 |
| 图片池/调度 | 48 MB/300 项内存池（`CGImageGetWidth×Height×4` 记账）；10 并发下载队列 + 3 并发 ImageIO 解码队列；复用 cancel；URL+diameter+generation 防过期；in-flight URL 去重；JSON 返回与滚动前瞻低优先级预取 | 冷前 6 张 1539.9→1160.3 ms（v1.3.0，-24.6%）→745.2 ms（v1.3.1，相对 1032.2 ms 的 v1.3.0 基线 -27.8%）；双列首屏 1685.8→1459.3 ms（-13.4%） |
| 内存安全阀 | `applicationDidReceiveMemoryWarning:` 与所有控制器 `didReceiveMemoryWarning` 清空图片池、视频 RAM、取消预取并 `malloc_zone_pressure_relief` | 图片 RAM 8.60→0 MB，视频 RAM 6.29→0 MB，RSS 62.9→55.9 MB（-7.0 MB） |

> 已证伪并回退：共享 X509_STORE、SSL_SESSION 跨 CTX、HTTP/2（未编入）、i0/i1/i2 Host 归一、回环 Keep-Alive、全局 4/6 并发限流、4 MB/起播前预取、图片 mapped I/O、ShouldCache 直接解码/位图复制。完整 A/B 数据与口径见 `BENCHMARKS_AND_RELEASE.md` 与两份历史性能报告。

## 3. 协议与媒体红线
- API：`Accept-Encoding: gzip`，禁止 `br`。
- 视频：仅单文件 H.264(`codecid=7`) + AAC 的 `.mp4`；`durl.count==1`；拒绝 FLV/DASH/HEVC/AV1/多段 durl。
- 画质：只开放 720P/360P；默认请求 360P（qn=16），可切 720P。
- 图片：强制 HTTPS + JPG 裁剪（单列 `@240w_150h_1c_75q`、双列 `@300w_188h_1c_75q`、动态 `@320w_180h_1c_75q`、头像 `@96w_96h_1c_75q`/`@160w_160h_1c_75q`、查看器 `@640w.jpg`）；ImageIO 后台解码 + 位图展开，48 MB 内存池与 in-flight URL 去重，内存警告立即清空；`hdslb.com`/`biliimg.com` 不注入 Cookie。
- 二维码：纯 C 位图，禁止 `CIQRCodeGenerator`。
- CDN：手动偏好只改写 `upos-*`；Akamai/mcdn Host 永不改写。
- 未读通知：不调用 `/x/msgfeed/unread`；倍速：不提供。

## 13. 只读直播模块（v1.4.0）

### 13.1 文件与职责
| 文件 | 职责 |
|---|---|
| `Sources/API/PPLiveAPI.{h,m}` | 只读 API 封装：`liveFeedPage:` / `defaultTagsWithError:` / `resolvedDefaultTagsWithError:` / `areaGroupsWithError:` / `tagsForParentArea:` / `secondPageForParentArea:area:sortType:page:` / `playInfoForRoom:platform:qn:` / `roomMetadataForRoomId:`。App 签名接口统一携带 `buvid / fp_local / fp_remote / session_id / env / app-key / x-bili-trace-id` 头，缺失时 `second/getList` 会返回 `-352`。 |
| `Sources/Media/PPLiveProxyServer.{h,m}` | 回环 HLS 代理：`127.0.0.1:<port>/live/<token>/…`；media playlist 实时重写、分片直通、映射窗口 64、token TTL 1 h、只读计数（连接/播放列表/分片/字节/序列回退）。 |
| `Sources/UI/PPLiveTagBar.{h,m}` | 直播频道 39 pt 默认标签条（横向胶囊 + 右侧「全部」按钮），预渲染 PNG 胶囊。 |
| `Sources/UI/PPLiveRoomCell.{h,m}` / `PPLiveRoomGridCell.{h,m}` | 单列 100 pt 行卡 / 双列 168 pt 两卡。 |
| `Sources/UI/PPLiveAreaListViewController.{h,m}` | 全部直播分类（左 84 pt 大类 + 右两列子分类胶囊）。 |
| `Sources/UI/PPLiveAreaDetailViewController.{h,m}` | 子分类直播列表（`new_tags` 排序 + 刷新 + 分页 + 单/双列）。 |
| `Sources/UI/PPLivePlayerViewController.{h,m}` | 只读直播播放页（16:9 + HUD + 清晰度浮层 + 房间信息，无弹幕/聊天/礼物）。 |

### 13.2 播放链路
1. 进入播放页 `t=0` 同时发起 `getRoomPlayInfo(qn=prefs.liveDefaultQuality)` 与 `getH5InfoByRoom`；
2. 按 `accept_qn` 解析实际 `qn`（最低档 / 指定档 / 向下降级），必要时用该档位再取一次 playurl；
3. 依次探测最多 3 个 `url_info` 节点，每个 **3 s** 预算（全失败再给首个 12 s 宽限），取回上游 media playlist；
4. `registerUpstreamPlaylistURL` 建会话 → `seedPlaylistCache`（一次性）→ `prepareWithURL:` 指向本地 `index.m3u8`；
5. AVPlayer 请求本地 playlist → 代理用种子回放并重写为本地 `sN.ts`；请求分片 → `LNKMediaStream` 直通上游，`Content-Length` 原样透传，`TCP_NODELAY=1`；
6. 退出/切后台：先 `PPPlayerController stop`（pause + rate 0 + item nil），再 `invalidateToken`，连接与映射表在 100 ms 级归零；点播代理连接数恒为 0。

### 13.3 播放器单实例约束
`PPPlayerController` 是全进程唯一 `AVPlayer` 持有者；直播的每次起播/重连/切清晰度/容灾换节点都先 `stop` 再 `prepare`，`_startGeneration` 拦截迟到的异步回调（避免旧回调拉起第二个播放器造成叠音）。iOS 6 SDK 的 `AVPlayer` 没有 `volume/muted` 属性，因此静音兜底依赖 `pause + rate=0 + replaceCurrentItem(nil)`，不要写 `player.volume`。

### 13.4 音频连续性
`PPLiveProxyServer` 只允许种子 playlist 被消费一次（`takeSeededPlaylistForToken:` 原子取走并置空），并解析 `#EXT-X-MEDIA-SEQUENCE:` 做单调性统计；回退会累加 `playlistSequenceRegressionCount` 并在自测中断言为 0，避免 AVPlayer 重播已播窗口造成回声。

## 14. v1.4.1 变更（图标部署链路与直播网络隔离）

- **图标部署链路**：`Info.plist` 同时提供 `CFBundleIconFiles`（兼容）与 `CFBundleIcons → CFBundlePrimaryIcon`（iOS 5+ 首选）以及 `CFBundleIconFile`；SpringBoard 以「bundle id + 图标文件名列表」缓存位图，因此 `scripts/deploy.sh` 在 `dpkg -i` 后必须删除 `com.apple.IconsCache/com.piliplus.ios6*`、执行 `uicache`、再 `sbreload` 并等待 SpringBoard 恢复，部署才"立刻可见"。
- **三条 LNK 通道**：`_controlClient`（API/图片）、`_mediaClient`（点播代理 + 2 MB 预取）、`_liveClient`（直播 playlist + 分片）。直播全部走 `_liveClient`；银弹开关 `/var/mobile/piliplus_liveclient.off` 存在时回落 `_mediaClient`。
- **图片并发模型**：`PPImageCache` 用 `NSCondition` 做 in-flight 等待（`waitForInFlightURL:timeout:cancelled:`），owner 完成/取消时广播；`PPImageView` 不再轮询。
- **直播 CDN 容灾**：`PPLivePlayerViewController` 的 `startPlaybackWithQN:preferredCDNIndex:` 从指定索引环绕探测（每个节点 3 s，全部失败再 12 s 宽限），failover 传递递增索引。
