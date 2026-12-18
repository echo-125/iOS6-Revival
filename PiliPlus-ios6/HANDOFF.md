# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-18 · 版本 **v1.2.1（点播交互与搜索体验精修，正式封版）** · 本地 `main` HEAD 见 `git log -1`（上一轮 v1.2.0 为 `1bed92c`）。

## 1. 当前状态
- 版本：**1.2.1**（`control` / `Resources/Info.plist` 已同步，CFBundleVersion=5）。
- 依赖：`LegacyNetworkKit` 冻结在 **`eb85009`**（递归锁 CURLSH DNS 共享 + `LNKMediaStream` 完成清回调），v1.2.0/v1.2.1 均零改动。
- 正式包：`packages/com.piliplus.ios6_1.2.1_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`），**2,257,818 B**，SHA-256 `97e9561fcda7a13e95ed5fef0b5a1ffea14758d47095d67101a942f6e82daae1`。归档：`.theos/evidence/v1.2.1/PiliPlusIOS6_1.2.1_release.deb`。
- 自测包归档：`.theos/evidence/v1.2.1/PiliPlusIOS6_1.2.1_autotest.deb`（`ENABLE_AUTOTEST=1`），2,429,412 B，SHA-256 `4886488221a6955d244c160449e699b8a00d83d6adccb1b824cdb7460cc18e7d`。
- 真机 `192.168.1.101`：已装正式版 1.2.1，`uicache` 已执行，trigger 已清，`uiopen 'piliplus://'` 拉起前台（`launchctl` 见 `UIKitApplication:com.piliplus.ios6[0xa77a]`）；`PPAccounts.plist`（`/var/mobile/Library/Application Support/PiliPlusIOS6/PPAccounts.plist`）MD5 全程一致 `220a53f23b0e1efe0c1cb17f1a925745`、1392 B（**禁止读取内容/覆盖/删除/外泄**）。
- 双模式 verify 全绿；最终验收 v121/bugfix/switch5/v120/p1/v111/hotstart/failover/screens CrashReporter 新增 0。

### 1.1 v1.2.1 变更摘要
**Bug 修复**
1. **清晰度 360P→720P 点击无反应（根因）**：`PPQualityMenuView -rowTapped:` 先调 `-dismiss`（`removeFromSuperview`），此时菜单唯一强引用来自 window/overlay，菜单随即释放；随后再读 `self.onSelect` 已是悬空访问（或 nil），`switchQualityToQN:` 根本没被调用。此前没有任何自动化用例真实点过菜单行，所以一直未暴露。修复：`rowTapped:`/`dismiss` 进入时用局部强引用保住 `self`，并把 `onSelect`/`onDismiss` 复制到局部变量再移除视图；`PPVideoDetailViewController` 新增强引用 `_qualityMenu` 并在 `onDismiss` 清零（同一时间只允许一个菜单）。已真机验证三种状态：竖屏详情 360→720、横屏全屏 720→360、竖屏全屏 360→720，均 `hitTest=1`、`selectedQN` 立即更新、HUD 出现、切到目标画质并保持进度。
2. **播放页按钮半透明底块**：移除 `_qualityButton` 内 `qualityPill`; `_qualityButton/_playButton/_fullscreenButton/_backButton` 全部显式 `clearColor`，无边框/圆角；热区保持 64×44 / 44×44。三种状态下 `V121_BUTTONS` 4 个按钮均 clear 且 ≥44pt，`qualityPillViews=0`。
3. **评论区不再渲染 `[...]` 表情**：`PPTheme +emojiText:` 映射表与 `[动作]` 策略整体删除；`PPReplyAPI` 新增 `PPCleanCommentMessage(message, emote)`：优先剔除 `content.emote` 字典全部 key（长 key 优先），再对“明确的 B 站表情码”兜底（含 `_` 的系列名或经典表情名集合；`[1]`、`[某资料]` 等普通方括号保留），合并连续空格并 trim；全表情评论返回“（仅表情）”，label 高 ≥18、行高 ≥66。主楼与楼中楼都经 `PPReplyItem -initWithDictionary:` 同一清理路径。实测 21 条主评论 + 10 条楼中楼，残留 0。
4. **稍后再看空/无反应（根因）**：`PPPersonalAPI -toViewItemsWithError:` 调 `getJSONPath:@"/x/v2/history/toview/web" params:nil wbi:YES`，`PPWbiSigner` 对 `nil` 参数无法签名直接返回 nil → 页面永远空；同时 `getJSONPath` 把非 0 业务码吞成“无数据无错误” → 显示“暂无内容”且 footer 无重试；列表 0 行时 `UIScrollView` 不可滚动、`UIRefreshControl` 拉不下来（缺 `alwaysBounceVertical`）；`reloadList` 在 `_loading` 时直接 return 也会让刚拉起的刷新圈不结束。修复：按原版 PiliPlus `UserHttp.seeYouLater` 发送 WBI 签名参数 `{pn, ps:20, viewed:0, key:"", asc:"false", need_split:"true", web_location:333.881}`（保留自动 Cookie）；新增 `toViewItemsWithPage:hasMore:error:`（错误码回传为 NSError，`toViewLastAPICode` 可查，`stat.view` 兼容），列表强制 `alwaysBounceVertical=YES`、支持稍后再看分页、`_pendingReload` 排队刷新、`PPStateFooterView` 在 Idle 空文本时彻底隐藏（不再误显示“加载失败，点击重试”）。真机：账号稍后再看 20 条、hasMore=1、apiCode=0；下拉刷新请求 2→3 并正常收尾；注入一次失败后重试按钮可见可点、请求 4→5、恢复 20 条；点击首条 → 详情 `BV1dVkXzaEk7` 起播 360P。

**新增功能**
5. **UP 空间投稿排序**：`PPFeedAPI -spaceVideosWithMid:page:order:error:`（`order=pubdate|click`，传给 `/x/space/wbi/arc/search` 的 WBI 参数）。`PPSpaceViewController` 在 UP 名片区与列表之间新增 32pt 单行头栏：左“投稿 N”（来自 card `archive_count`），右侧 `最新发布` / `最多播放` 两个 44×88pt 按钮直接加在 `self.view` 上（可超出 32pt 条并保持可点）；切换时清空旧列表、重置 `_page/_hasMore/_loadToken`、显示 `PPLoadingOverlayView`，0.35s 防抖后重新拉 card+page1；保留 `-1/-352` 可点重试。真机 `mid=3066511`：`SPACE_REQUEST` 日志 `pubdate:1:0:30, click:1:0:30, pubdate:1:0:30`，切换后列表 30 条刷新。
6. **搜索默认词一键搜索**：`_searchBar` 宽 `width-58`，右侧粉色文字“搜索”按钮 56×44；遍历 UISearchBar 内部 `UITextField` 设 `enablesReturnKeyAutomatically=NO`。`PPFeedAPI -defaultSearchQueryKeywordWithError:` 优先 `name`（真实关键词），`defaultSearchKeywordWithError:` 保留 `show_name` 用于占位“大家都在搜：…”；`submitSearchFromBar` 在空/全空白输入时自动取真实默认词（再回退 show_name→首条热搜/首条发现词）。真机：`defaultQuery=铁锈`，点按钮与调键盘搜索回调均 `active=铁锈`、结果 20 条且输入框自动填入。
7. **完整热搜榜单二级页**：新增 `PPHotSearchRankViewController`（+ `PPHotWordCell`），`Makefile` 加入 `Sources/UI/PPHotSearchRankViewController.m`。接口：`https://api.bilibili.com/x/v2/search/trending/ranking?limit=50`，合并 `data.top_list` 到最前（共 51 条：置顶 1 + 列表 50）；行高 44，显示序号（前 3 粉色；置顶行显示“置顶”）、`show_name||keyword`、可选标签文本（`recommend_reason`，否则有 `icon` 显示“热”）。二级页自动恢复粉色导航栏（标题“热搜榜单”），支持下拉刷新、统一 Loading、失败可点重试；点行回调 `onSelectKeyword` 让搜索页立即搜索并 pop。搜索首页的热搜区块保持前 10（`trending/ranking?limit=10`，失败回退 `s.search.bilibili.com/main/hotword`），下方一行“完整榜单 ›”按钮（44pt）；初始页不再挂分页 footer（`updateLayoutForState` 中 idle 时 `tableFooterView=nil`，且 `PPStateFooterView` 空 Idle 不显示）。真机：top10=10、hotRows=11、footer=nil、entry hit=1、rank 页 51 条、navBarShown=1、点击第 3 行词条返回并搜索出 20 条结果。
8. **搜索发现**：`PPFeedAPI -discoverWordsWithError:` 调 `https://app.bilibili.com/x/v2/search/recommend?build=8430300&channel=master&version=8.43.0&c_locale=zh_CN&mobi_app=android&platform=android&s_locale=zh_CN&from=2`（App UA、gzip，全量 NSNull/类型防御），解析 `data.list[].keyword/show_name/title`。搜索首页三段式：搜索历史（仅有历史时；44pt 头栏右侧“清空”）→ 搜索发现（44pt 头栏：左“搜索发现”、右“换一换”；2 列文本标签行，每格 44pt 高 UIButton、clear 背景无离屏）→ B站热搜前 10 + 完整榜单按钮；`tableView.contentInset.bottom=49`。`换一换` 再次请求，若服务端返回相同顺序则对半轮转保证内容变化。真机：12 个发现词两列渲染、`换一换` 后首词 喵仙人OVO→白银之城（请求 1→2、refresh 0→1）、点首词搜索出 20 条结果。

## 2. 已验证基线（v1.2.1 真机实测，证据 `.theos/evidence/v1.2.1/`）
- `v121` **34/34 PASS**（详见 `docs/BENCHMARKS_AND_RELEASE.md` §4）。
- `bugfix` **19/19 PASS**：`samples=50 drops=0 unrecovered=0 max_main_wait_ms=2 peak_rss_mb=77.8`（目标 ≤125 MB / ≤16 ms）；`BUGFIX_SPEED_REMOVED button=1 selector=0 longPress=0 titles=360P actual_rate=1.00`；`DETAIL_REBUILD_MS` 最大 37.5 ms（初次 40 条相关回填，发生在起播前，非播放中主线程等待）。
- `switch5` **9/9 PASS**：`first=33.1 second=49.7 last=54.2 peak=54.2 delta2to5=4.6 depth_last=2 depth_after=1 active=0`（峰值 ≤100 MB、Δ2→5 ≤15 MB）。
- `v120` **41/41 PASS**（竖屏/HUD/图标/频道排版/缓存记账等基线回归；其中 emoji 断言更新为 v1.2.1 去表情码口径）。
- `p1` 21/21；`v111` 12/12（created=1/dealloc=1/live=0、speed stream released、通知/哨兵正确）；`hotstart` 7/7（冷 1829 ms / 热 1306 ms）；`failover` 6/6（1830 ms，Route A，attempts=2）；`screens` 7/7（24 张截图）。
- CrashReporter：最终验收全部模式新增 0（`.theos/evidence/v1.2.1/` device 文件中 2026-12-18 仅 `PiliPlusIOS6_2026-12-18-051400_iPhone.plist`，为 v1.2.0 开发迭代遗留的旧记录）。

## 3. 下一轮待展开 / 已知事项
- 直播 PoC（继续延后，需先改 `docs/FEATURE_SCOPE.md` 并经用户同意）。
- 人工手测：物理手势、完整播完自动连播、弱网/断网恢复、TV 扫码过期路径、横竖屏混合分 P 真实切换。
- 搜索接口与空间接口均为 B 站匿名限流敏感接口（偶发 -352/-412），现有 UI 均保留可点击重试；`v121` 选词/空间样本可能随线上热榜变化（测试只断言条数/交互/一致性与 >10 等稳定性质）。
- `screens` 属证据抓取模式，受首页推荐流内容影响每次样本视频不同；04c 截图要求 `SCREENS_QUALITY_SWITCH switched720=1` 且样例已核对。

## 4. 红线
- 不改 `LegacyNetworkKit`、其他子项目、`/mnt/d/workspace/flutter/`；不打印凭据；不 `git push --force`；不关机（除用户明确要求）。
- 代码改动前先 `git status --short`；`.theos/`、`packages/`、截图、日志、`.deb`、`evidence/` 严禁入 Git。
- 不读取/覆盖/删除手机上的 `PPAccounts.plist` 内容；只允许核对元数据/哈希。

## 5. 文档索引
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md)
- [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md)
- [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md)
- [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md)
- [`README.md`](README.md)
