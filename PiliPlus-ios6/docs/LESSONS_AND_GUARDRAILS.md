# LESSONS_AND_GUARDRAILS — iOS 6 门禁与防回归踩坑库

## 1. 五项硬门禁
| # | 门禁 | 要求 |
|---|---|---|
| 1 | Mach-O | 全部架构段均为 `ARM V7 EXECUTE PIE`（仅 armv7） |
| 2 | 最低系统/SDK | `LC_VERSION_MIN_IPHONEOS = 6.0`，`sdk 6.1` |
| 3 | 签名 | `ldid` 输出 `Hash choices=sha1` |
| 4 | 禁用符号 | `NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`NSProgress` 计数全 0 |
| 5 | 包格式 | `.deb` 的 `data.tar.gz` 为 gzip；`ca-bundle.crt` 随包；`LegacyNetworkKit` 静态链接 |
- 额外（v1.3.2）：`ENABLE_AUTOTEST=0` 时无测试符号（`PPAutotestRunner=0`、`trigger=0`）；`player_*` 图标/scrims/占位图/tab_selection 随包；`control` 与 `Info.plist` 版本一致（**v1.3.2**）；`Info.plist CFBundleVersion=8`。
- **图标门禁（v1.3.2 新增）**：`.app` 内 `Icon.png`=57×57、`Icon@2x.png`=114×114、`Icon-Small.png`=29×29、`Icon-Small@2x.png`=58×58（`verify.sh` 直接读 PNG IHDR 宽高，含 PNG 类型与存在性断言）；`UIPrerenderedIcon=true` 与 `CFBundleIcons` 计数均为 0，真实 App 位于 `/var/mobile/LegacyApps` 并由 `postinst` 在 `/Applications` 建软链（iOS 6 上 `UIPrerenderedIcon=true` 或真实 bundle 直接放 `/Applications` 都会让 SpringBoard 跳过圆角遮罩，图标显示为正方形）；4 个 `CFBundleIconFiles` 齐全；`make_assets.py - verify_app_icons()` 另外断言 Resources 四尺寸为不透明 RGB。**图标生成器不引用 `logo.png`**（该源资产在合并时保留，但不得切回 logo 方案）。
- **搜索资源门禁（v1.3.2 新增）**：`verify.sh` 断言 `.app` 包含 12 组搜索位图 @1x+@2x（`search_bar_bg/search_field_bg/search_tag_bg/search_discover_bg/search_discover_bg_hl/search_badge_hot/search_badge_new/search_badge_top/search_entry_bg/search_entry_bg_hl/search_refresh/search_icon`）；缺一即失败。
- 资源生成：`python scripts/make_assets.py` 自动 `verify_fullscreen_glyphs()`（四边中点 alpha==0、臂长 25–28%、缺口 ≥40%）+ `verify_app_icons()`；`v120` 真机再读包内图标校验中点像素。

## 2. 防回归铁律（现象 → 根因 → 现行防护）

### 2.1 CURLSH 锁与 SSL 会话
启用 CURLSH 后 HTTPS 请求卡死 → DNS 锁非递归自死锁 + `SSL_SESSION` 不复用于独立 `SSL_CTX`。防护：递归 `pthread_mutex_t`、只共享 DNS、`CURLMOPT_MAXCONNECTS=8`（`LegacyNetworkKit` 冻结 `eb85009`）。

### 2.2 短 206 缓存响应 → `-12935`
只缓存了部分数据仍回 206。防护：仅完整覆盖请求 Range 且 `servedLength==requested && cacheEnd<total` 才本地 206，否则走上游；只写从块首连续的字节。

### 2.3 换线状态粘连 → `-11819`
旧 AVPlayer/item 失败状态残留。防护：失败/重试前 `resetPlayerInstance` + 重建 layer；`_routeGeneration` 隔离迟到回调。

### 2.4 缓存逐块扫目录拖垮闪存
旧 `evictLocked` 每块都全目录枚举。防护（v1.2.0 起）：`_cachedBytes` 增量记账、仅超限才淘汰、淘汰单次扫描 mtime 排序、所有磁盘 I/O 移到私有串行队列、`NSLock` 内零磁盘 I/O；入队积压上限 1 MB。

### 2.5 AVPlayer stall 与迟到 end
`_wantsPlayback` + 2 Hz 看门狗；`_seeking` 期间跳过补 play；进后台 `applicationDidEnterBackground:` 主动 pause 并清 `_wantsPlayback`；`handlePlayerEnd` 比较 current/duration。

### 2.6 动态 Opus `major.draw == NSNull` → SIGABRT
`modules/author/dynamic/stat/major/archive/draw/opus/desc/items/pics` 全部类型校验 + 单条 `@try/@catch`。

### 2.7 手势吞点击 / HUD 拦截
`gestureRecognizer:shouldReceiveTouch:` 遇 `UIControl` 返回 NO；HUD 非错误态穿透；v1.2.0 起无长按手势。

### 2.8 相关推荐回填阻塞主线程
每批 2 条、逐 runloop、上限 20、`_infoBuildGeneration` 防过期；评论行高后台预算。v1.2.1 复测主线程播放监控最大等待 2 ms。

### 2.9 画质真相与原地复用内存
只开放 720P/360P；自动连播 `-loadVideoWithBVID:` 原地复用并重排方向；`switch5` Δ2→5 ≤15 MB。

## 3. v1.1.1 新增防回归
- 代理 `LNKMediaStream` 回调用 `__weak self`，`finishOnce` 清 `_stream`；`LNKMediaStream` 完成清回调。`v111` 断言 created==dealloc。
- 测速回调统一回主线程；退页取消。
- `PPAccountChangedNotification` + `activeAccountKey`（匿名 `@anonymous`）切号隔离。
- 日志单串行队列 + 512KB 轮转 + 独立 `autotest.result` 标记。
- verify：版本一致性、GATE1 全架构、禁用符号含 `WKWebView`/`NSProgress`。

## 4. v1.2.0 新增防回归
- **iOS 6 `UILabel` 默认白底**：`PPPlayerStatusHUD`/`PPLoadingOverlayView`/`PPStateFooterView` label 全部显式 `clearColor`；删除旧 `_statusOverlayLabel`；`v120` 断言无白块、spinner 与 label 不重叠。
- **全屏图标闭合方块**：四角外折线臂长 26% 边长、距边 4%、线宽 8.5%、BOX 降采样；脚本 + 真机双重像素校验。
- **`AVPlayerItem.tracks` 在 iOS 6 元素是 `AVPlayerItemTrack`**：必须取 `assetTrack`；`playerTrackIndicatesPortrait:` 加 `@try`。
- **缓存 I/O 队列无界积压抬升 RSS（159.5 MB）**：`_queuedStoreBytes` 1 MB 上限 + `_knownFileSizes` 过滤已封/乱序块。
- **按频道排版迁移**：新键 `PPLayoutDoubleColumn.<0..4>`，旧键 `PPLayoutDoubleColumn` 只读回退，显式新值优先。
- **头像零离屏**：`PPImageView -setAvatarURLString:diameter:` 后台预裁剪圆形位图，clear/非不透明、无 layer 圆角；矩形封面保留 `masksToBounds=YES, cornerRadius=0`。
- **倍速/未读清理防回潮**：`v120`/`p1`/`bugfix` 断言相关按钮/selector/配置键/标题/接口不存在。

## 5. v1.2.1 新增防回归
- **弹层菜单的“回调前自毁”（清晰度点击无反应根因）**：`PPQualityMenuView` 只被 window/overlay 强持有；原 `rowTapped:` 先 `[self dismiss]`（`removeFromSuperview`）再读 `self.onSelect`，对象已释放 → 回调丢失。铁律：任何“先移除自己、后调回调”的视图，必须在方法入口 `keepAlive = self`、`copy` 回调到强局部变量；宿主用强属性持有弹层并在 `onDismiss` 清理。测试必须走 UIButton `sendActionsForControlEvents:` 的真实 target/action 并验证菜单项 hitTest（窗口坐标经 transform 转换），不能像旧 phase1a 只调用 `selectQuality:` 或假定切换自动发生。
- **“无数据”不等于“无错误”**：`getJSONPath` 旧逻辑把非 0 业务码变为 nil 且不设 error → UI 只能显示“暂无内容”且无重试。业务接口必须把 `code/message` 转成 NSError 并暴露最近业务码（`toViewLastAPICode`）。WBI 接口传 `params:nil` 不可签名（`signedParametersForParameters:nil` 返回 nil），必须提供真实参数表（参照原版：toview 用 `pn/ps/viewed/key/asc/need_split/web_location=333.881`）。
- **空列表下拉刷新死路**：`UIScrollView` 内容不足一屏不能拉出 `UIRefreshControl`；列表页必须 `alwaysBounceVertical = YES`。`reloadList` 在 `_loading` 时 return 会吞掉刷新并让 spinner 常驻 → 用 `_pendingReload` 排队并在完成后 `endRefreshing`。
- **空态 footer 误显示重试**：`PPStateFooterView` 旧 `Idle + 空文本` 落入 `clickable` 显示“加载失败，点击重试”。现规则：`Failed` 显示重试；`Idle` 且文本非空显示可点文本；`NoMore` 且文本非空显示文本；其余 `hidden=YES`。搜索 Idle/Suggestions 时 `tableFooterView=nil`。
- **评论表情码统一在解析层剥除**：`PPCleanCommentMessage(message, emote)`；禁止在 UI 层用 Unicode 映射或 `[动作]` 重写；普通方括号文本不能被误删（只删 `emote` key、含 `_` 的系列名、已知经典表情名；不要按纯 ASCII 一概删）。全表情评论用中性占位“（仅表情）”，高度保底 18pt。
- **按钮底块对照**：播放页所有 UIButton `backgroundColor == clearColor`；`v121` 的检查会遍历 `_playerContainer` 内全部 UIButton（清除背景 + ≥44pt），并检查 `_qualityButton` 无残留 pill 子视图/边框/圆角。修复回归时保持该断言。
- **默认词的真实关键词是 `name`**：`/x/web-interface/wbi/search/default` 的 `show_name` 可能含装饰/后缀（如“xxx·3天前更新”），只能用于占位展示；提交搜索必须用 `name`。`UISearchBar` 没有 `enablesReturnKeyAutomatically` 属性，需遍历内部 `UITextField` 设置。
- **热搜接口**：原版 PiliPlus `SearchHttp.searchTrending` 用 `https://api.bilibili.com/x/v2/search/trending/ranking?limit=N`（`data.list`/`data.top_list`）；完整榜单页 `needsTop` 会把 `top_list` 插到最前。`s.search.bilibili.com/main/hotword` 仅用作首页降级。
- **搜索发现接口**：原版 `SearchHttp.searchRecommend` 用 `https://app.bilibili.com/x/v2/search/recommend` + android 参数；返回 `data.list[]`（`keyword/show_name/title`）。`换一换` 后若服务器顺序相同必须本地轮转保证可见变化。
- **空间排序**：`order=pubdate|click` 必须进入 WBI 签名参数；请求记录在 `#ifdef ENABLE_AUTOTEST` 的 `ppAutotestSpaceOrderLog`（`order:page:code:count`）与 `SPACE_REQUEST` 日志便于验收。
- **模块接入**：新增源文件须加入 `Makefile PP_SOURCES`（`PPHotSearchRankViewController.m`）。

## 6. v1.3.0 性能优化防回归
- **并行入口必须保留回退**：仅列表已提供有效 `aid + cid` 时并发 `/view` 与 `playurl`；URL Scheme、缺 cid 搜索结果等继续串行。并行结果只在 cid/qn 与当前分 P 匹配时消费，防止迟到的首 P 结果污染用户选择。
- **`playurl` 缓存隔离与失效**：键必须含 `bvid + cid + 请求 qn + activeAccountKey`，TTL 600s，只缓存至少一条可播放单文件 MP4 的结果；任何播放失败立即删除对应项，禁止把 403/410 的签名 URL 复用到其他账号或画质。缓存最多 32 项并修剪到 24 项。
- **图片主线程零惰性解码**：JPEG 在后台经 ImageIO 创建图像，再绘制到后台位图上下文；不得只调用 `UIImage imageWithData:` 就假定已解码。`kCGImageSourceShouldCache` 单独使用仍有约 4.5ms/张主线程成本，禁止替代已验收的位图展开路径。
- **内存按真实位图记账**：内存缓存成本使用 `CGImageGetWidth × CGImageGetHeight × 4`，不能用 JPEG 压缩字节数冒充解码 RSS。头像仍在后台预裁剪圆形，禁止新增 layer 离屏圆角。
- **过期任务必须有代际保护**：`PPImageView` 6 并发 operation，复用先 cancel；主线程回调同时核对 URL、avatarDiameter 与 `_requestGeneration`，防止同 URL 快速复用时旧 operation 误清新任务。
- **Range 与缓存铁律不变**：仍仅完整覆盖请求 Range 才本地 206；`_cachedBytes` 增量记账、私有串行 I/O、1MB 在途上限均未改变。回环保活实验会改变 AVPlayer Range 序列且负收益，响应继续使用 `Connection: close`。
- **实验回退证据**：共享 CA 微基准无收益；libcurl `CURL_VERSION_HTTP2=0`；Host 归一 30/30 为 200 但总耗时无显著变化；4/6 全局下载信号量均恶化总耗时；上述改动均不得仅凭理论优势重新引入。

## 7. v1.3.1 空间换时间防回归
- **内存安全阀必做**：48 MB 图片池 + 24 MB 视频 RAM LRU + 预取队列必须在 `applicationDidReceiveMemoryWarning:` 与所有控制器 `didReceiveMemoryWarning` 中立即清空/取消；perf 断言图片 `currentMemoryUsageBytes==0`、视频 `currentRAMUsageBytes==0`（实测 RSS 62.9→55.9MB）。
- **代理续流不得截断 206**：缓存前缀续流必须声明完整请求 Range 的 `Content-Length` 与 `Content-Range: bytes start-end/total`，先发前缀，再以 `bytes=(start+served)-end` 上游续传；前缀太小（<128KB 且未过半）必须直接走上游，避免额外 Range。
- **RAM 前缀可被完整预取替换**：`bytes=0-1` 代理先写入 2 字节时，后续 2 MB 预取必须可重置该 key 的顺序前缀，否则会出现 `served=2` 的伪命中。
- **预取时机**：禁止在当前视频 Ready 前并发拉 2 MB 头部（实测抢占媒体线程使 720P 冷启退化到 3.2s）；必须 Ready 后触发、详情退出/Seek/失败取消；关闭自动连播只解析 playurl。
- **4 MB 预取已证伪**：完成过慢且拖慢切换（watch4 3507ms），保持 2 MB 窗口；图片 mapped I/O 对小 JPEG 变慢，保持普通读取。
- **图片 in-flight 去重**：预取与可见 Cell 共用 `_inFlightKeys`，避免重复下载；取消预取必须同时清空 in-flight 标记，防止等待者死锁（超时 5s 兜底）。
- **禁止重走已淘汰路线**：共享 X509_STORE、回环 Keep-Alive、Host 归一、HTTP/2、全局 4/6 下载限流在 v1.3.0 已证伪，不得仅凭理论再次引入。

## 8. v1.3.2 搜索页 / iOS 6 图标防回归
- **保留 `UISearchBar` 实例，不用 `UITextField` 替换**：v121 通过 KVC 取 `_searchBar`、递归找内部 `UITextField` 断言 `enablesReturnKeyAutomatically=NO`，并检查 `_searchButton` 标题/尺寸/命中；本轮只做外观定制：`setBackgroundImage:`（`search_bar_bg.png` 白色可拉伸）、`setSearchFieldBackgroundImage:forState:`（`search_field_bg.png`，`#F2F3F5` 胶囊，caps `14,14,14,14`）、`setImage:forSearchBarIcon:UISearchBarIconSearch state:`（`search_icon.png`）。搜索栏 48 pt、y=0；`_searchButton` 58×44 pt 与 `_searchBar` 中心对齐；`_tableView.frame.origin.y` Idle 为 48（结果态 90）。任何改动都要重跑 v121 与 v132。
- **iOS 6 plain `UITableView` 不要返回 section footer 高度（关键坑）**：本轮曾用 `heightForFooterInSection=10` + 灰色 footer 视图做卡片间距，真机截图发现 footer 会吸底/错位，形成横贯屏幕、盖住发现/热搜文字的灰条（像素级复现于 20/20b/20c/20d 截图）。修复：footer 高度恒 0，10 pt 间距放进下一块 header 顶部透明条（header 总高 54 = 10 + 44）。若未来调间距，只改 header，不加 footer。
- **历史行高必须等于实际可用行数 × 44**：`PPSearchHistoryLayout` 在换行时 `row += 1`，若随后因 `row >= 3` 直接 break，返回的 `outRows` 不能写 `row+1`（会多算一行 → cell 底部空白 44 pt，v132 首次失败 `cellH=176 lines=3`）。用 `usedRows = row + 1` 只在成功放置标签时更新；VC `heightForRowAtIndexPath` 与 cell `layoutSubviews` 必须调用同一函数、同一宽度（`cardW - 2*12`）和同一 `maxCount=10`。
- **胶囊触控区不得缩水**：视觉胶囊 30 pt，但按钮 frame 高度必须 44 pt（`pill` 的背景 `UIImageView` 在按钮内 y=7、高 30）；宽度 ≥44 pt、x 在 `24…296` 内容区内、不越卡；长标签 `NSLineBreakByTruncatingTail` 且上限 272 pt。每颗胶囊 `addTarget:…TouchUpInside`；`firstPill` 顺序靠 `addSubview`（不要 `insertSubview:aboveSubview:`，会反序）。`onSelectWord` 用 weakSelf 回调 `searchWithKeyword:`。
- **按钮/胶囊/微标的圆角只能来自 PNG**：不得在滚动列表/标签/微标上用 `layer.cornerRadius + masksToBounds`；底图全部 `make_assets.py` 生成 @1x+@2x；`search_badge_hot/new/top` 为 28×18 / 34×18 pt 预渲染纯色圆角底 + UILabel 白字（置顶白字 9.5 pt、热/新 10.5 pt）。`v132` 审计 459 个自绘视图 = 0；旧筛选按钮仅 `layer.cornerRadius` 无 `masksToBounds`，不算离屏，保持 v1.2.1 结果态外观。
- **保留 v121 的视图/KVC 契约**：`_history` 仍是 `NSMutableArray`；`_searchButton`、`_searchBar`、`_tableView`、`_stateFooter` 命名不变；`hot section` 必须 `numberOfRows==11`（10 热词 + 1 入口）且 `tableFooterView==nil`；入口 cell 里必须有标题含“完整榜单”的 UIButton（高≥44、可命中；实际标题 `查看完整榜单 ›`）；`PPHotWordCell` 仍暴露 `_rankLabel`、`_wordLabel`（UILabel 指针，v121 KVC 读取）；`_rankLabel` 对置顶行仍文本 `置顶`、普通行数字；`完整热搜榜单` 的 `_items` 必须先 `top_list` 后 `list`（v121 期望 row0 置顶、row2 排名 3）；发现 cell 的 `contentView.subviews` 中必须直接含左/右两个 44 pt UIButton（第一个可见的即左词），`onSelectWord` 回调 `keyword`；`viewForHeaderInSection:` 返回高≥44 且含文本 `搜索发现` 的 header，`换一换` 按钮标题含“换一换”、高≥44、可命中；`heightForHeaderInSection` 全部 54（≥44）。
- **发现/榜单配色与微标归一**：`PPHotRankTint` 1=#FB7299、2=#FF6B00、3=#F5A623、其余 #999999；首页 1–10 用 `displayRank` 或 `hot.rank`（>0 时），榜单用 `hot.rank`（API 含 top_list 时 list 首项可能从 2 开始，不强行改号）。`PPHotBadgeGlyph`：trim 后为空→无微标；含“新”→`新`（橙 `search_badge_new`）；否则→`热`（粉 `search_badge_hot`）。首页微标右边界 x=270，榜单 badge x=256、箭头 x=288；不要改变导致重叠（`wordLabel.maxX ≤ badge.minX`）。
- **不要把首页热词改回两列**：任务书要求优先评估 320 pt 可读性；实测单列 40 pt（10 条）+ 44 pt 入口可读性/信息密度最佳，且 v121 依赖 11 行；保持单列。
- **合并 `main` 的实际基线偏差**：`main` 当时已多出 `1e01b99`（logo.png 作为图标），与任务书的 `a9edea9` 不同。必须 `--no-ff` 合并，保留 `logo.png`；4 个 `Resources/Icon*.png` 与 `make_assets.py` 的冲突采用 v1.3.2 新设计（`git checkout --theirs` → `git add`），再 `git branch -d perf/v1.3.0`。不要 reset/强推/丢弃他人提交；合并后 `main` 相对 `perf/v1.3.0` 只允许 `logo.png` 差异，`LegacyNetworkKit` 对 `eb85009` 零差异。
- **清理不要误删交付物**：`.theos/evidence/v1.3.2/` 全部证据（合成图、30 张单屏原图、报告、release deb 副本、verify 日志、mode 日志、device_app 图标/plist、图标预览）与 `packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb` 必留；v1.3.0/v1.3.1 只留两份 `V1_3_x_PERF_REPORT.md`；任何 `autotest.deb`、旧版本 evidence、obj/_/_tmp/swift/LegacyNetworkKit/fakeroot、临时脚本/日志、根残留 `.theos` 与项目 `evidence/` 临时目录全部删除；`git worktree prune`。
- **v132 自测模式**：编译仅在 `ENABLE_AUTOTEST=1`；Runner 分支 `v132` → `PPBugfixTester runV132WithRunner:`；20 项 = 5 基础 + 15 专项；截图 `20/20b/20c/20d/21/22` 写入 `/var/mobile/piliplus_shots/`；测试会临时覆盖 `PPSearchHistory` 并在 `@finally` 恢复（`screens` 模式本来就会清历史）；重启/重跑前后用 `scripts/autotest.sh v132`。v132 的 `_searchBar` 背景/胶囊断言依赖新增的 12 组 PNG 在 .app 内。

## v1.4.0 直播踩坑与护栏

- **cell 复用把 `indexPath` 捕获进点击闭包 = 点标签进错房**：`PPLiveRoomGridCell` 的 `onSelect` 曾在 cell 创建时绑定行号，复用后仍指向旧行。护栏：任何列表 cell 的点击闭包必须在 `cellForRow` 每次配置时用**当前**行号重绑；`live_home` 固化左卡/右卡/单列三条 `roomID + 标题` 断言。
- **seed playlist 只能消费一次**：第二次把同一份 `index.m3u8` 回给 AVPlayer 会让 iOS 6 重播已播音频帧（用户反馈的轻微延音/回声）。护栏：`takeSeededPlaylistForToken:` 原子取走并置空；自测断言 `seed_hits == 1`。
- **iOS 6 的 `AVPlayer` 没有 `volume`/`muted` 属性**（iOS 7+ 才有），静音/销毁必须靠 `pause + rate=0 + replaceCurrentItemWithPlayerItem:nil`；写了 `player.volume` 会编译失败。
- **`second/getList` 对请求头敏感**：缺 `buvid/fp_local/fp_remote/session_id` 时返回 `-352`，必须用完整 App 头（Cookie 里的 buvid3 也要带上）。
- **CDN 单节点会卡 27 s**：`url_info` 多节点必须按 3 s 预算快速轮换，并保留一次 12 s 宽限，否则偶发一房卡死会被误判成 App 缺陷。
- **`area_entrance_v3` 条目可能 id 全 0**：必须按名称回查 `getAreaList` 补 `area_v2_id/parent_id`，否则会退化成「全网混合列表」。
- **`verify.sh` 的版本/CFBundleVersion 门禁要随版本走**：升 1.4.0 时必须同步 `control`、`Info.plist`、`verify.sh` 的 `CFBundleVersion=9` 和 `v132` 回归里的版本断言，否则门禁会误报。
- **清理边界**：保留 `packages/com.piliplus.ios6_1.4.0_iphoneos-arm.deb`、`.theos/evidence/v1.4.0/` 与历史 `v1.3.0/v1.3.1/v1.3.2` 报告；删除 `obj/_/artifacts/live-poc/live-v140-preview`、autotest deb、旧 1.3.2 deb 与散落临时脚本。

## v1.4.1 新增护栏

- **iOS 6 图标缓存不会因重装失效**：SpringBoard 以「bundle id + 图标文件名列表」缓存位图。升级图标后必须删 `com.apple.IconsCache/com.piliplus.ios6*` 并 `sbreload`；只 `uicache` 不够。改 `CFBundleIconFiles` 列表或新增 `CFBundleIcons` 也会生成新缓存 key，可作为第二道保险。
- **不要用 `usleep` 轮询做并发去重**：`PPImageCache` 已改为 `NSCondition`；任何新增等待都必须可被取消/内存警告广播唤醒。
- **单网络线程是隐形瓶颈**：`LNKClient` 每个实例一条 curl_multi 线程；直播与点播必须分实例，否则 playlist 会排在大分片后面（实测冷起播差 27%）。
- **failover 的索引必须传递**：只在错误回调里改 `_cdnIndex`、而起播流程又从 0 开始探测，等于容灾失效；必须显式传入 `preferredCDNIndex` 并从该索引起环绕。
- **iOS 6 图标圆角有两个独立坑**：① `UIPrerenderedIcon=true` 会让 SpringBoard 认为图标已预渲染（含形状），跳过圆角遮罩；② 即使移除该键，**真实 App 包直接位于 `/Applications` 时仍会被当作系统 App，不套圆角遮罩**（v1.4.2 真机截图与缓存 alpha 仅 2px 顶边留白可证）。v1.4.3 最终修复：`Info.plist` 只保留 `CFBundleIconFiles` + `CFBundleIconFile`（无 `UIPrerenderedIcon`、无 `CFBundleIcons`）；`Makefile` 设 `PiliPlusIOS6_INSTALL_PATH = /var/mobile/LegacyApps`，`postinst` 建 `/Applications/PiliPlusIOS6.app` 软链；`verify.sh` 断言上述布局与键计数，`v132` 自测版本/构建号为 1.4.3/12。
