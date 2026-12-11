# 01 · Kumone 功能全量清单

> 阶段：Phase 0（只读）
> 审计对象：`kumone-ios6/`（v1.3.1，封版）。
> 方法：逐文件阅读源码（`Sources/**`、`tweak/`、`scripts/`、`layout/`、`Resources/`），不依据 README 或文件名推断。凡「已确认」均给出 `文件:行号`；未读到实现的地方明确标注「仅接口」或「未验证」。
> 覆盖率：见 `09-Phase0审计总结.md`。本清单共 **14 个功能域、68 个可识别功能点**。

---

## 0. 审计口径说明

- 路径以 `kumone-ios6/` 为根；`Sources/…` 省略前缀。
- 「状态」三档：**已实现-真机可用**（有源码且 README/自测记录佐证）、**已实现-仅源码确认**（源码完整但本轮无真机复测）、**部分/受限**。
- 本轮只读，**未重新编译、未上真机**，因此所有「真机可用」均来自既有记录（`README.md`、`Sources/Debug/KMM3Autotest.m` 的用例、`scripts/autotest.sh`），非本轮实测。

---

## 1. App 生命周期与导航

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 进程入口、`UIWindow` 创建、根 `UITabBarController`（歌单/搜索/设置 3 Tab）、每 Tab 包 `UINavigationController`、全局 46pt 迷你播放条、点击迷你条以全屏 modal 打开正在播放、URL Scheme `kumone://` 路由（alarm / autotest / v110–v131 / armrtc25）。 |
| 入口文件 | `Sources/main.m:4-8`（`UIApplicationMain` → `KMAppDelegate`）；`Sources/KMAppDelegate.m:35-94`（`didFinishLaunchingWithOptions`）。 |
| 关键实现 | `KMAppDelegate.m:37-40` 关闭 `NSURLCache`（内存 0/磁盘 0）；`:41-50` 重置日志、恢复队列、拉取喜欢列表；`:52-56` 建窗口与根控制器；`:96-102` scheme 校验；`:103-138` 路由分派；`UI/KMRootTabController.m:109-127` 三 Tab 构建（歌单/搜索/设置），`:121-125` 包导航控制器，`:164-175` 迷你条挂载位置 `height-49-46`，`:210-224` 全屏 modal 播放页。 |
| 依赖关系 | 依赖 `KMPlayerManager`（迷你条状态）、`KMAlarmManager`（启动参数）、`KMM3Autotest`（自测路由）；被所有 UI 依赖。 |
| 重要数据结构 | 无持久化结构；路由表为 `if/else` 字符串匹配（`KMAppDelegate.m:103-138`）。 |
| 外部/系统 API | `UIApplicationMain`、`UIWindow`、`UITabBarController`、`UINavigationController`、`NSURLCache`、`UIApplicationDelegate`、`openURL:`。 |
| 当前状态 | 已实现-真机可用（导航与闹钟路由）。 |
| 已知问题 | ① 路由为硬编码 if/else，新增页面需改 `KMAppDelegate`；② 无统一 Router 抽象；③ 自测路由与生产逻辑同文件（Release 靠 `KM_ENABLE_AUTOTEST` 裁剪，`Makefile:14-18,55-57`）。 |
| 对其他模块影响 | 全局单例窗口层级（mini bar 在 tab 之上、modal 之下）决定了所有页面底部留白（`KMTableViewController.m:36-52` 预留 46+6pt）。 |

---

## 2. 网易云 API、加密、登录与 Session

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 端上直连网易云 `eapi`：AES-128-ECB 加密请求、`NSURLConnection` 发送、Cookie/device_id 持久化、二维码登录、301 登录态过期识别、退出登录清态。 |
| 入口文件 | `Core/KMAPIClient.m:245-417`（`postEAPI:` 传输管线）；`Core/KMDirectCrypto.m:48-99`（加密）；`Core/KMSessionStore.m:40-52`（会话落盘）。 |
| 关键实现 | 请求体注入 `header`（`KMAPIClient.m:271-277`）→ `apiPath=/api+path`（`:279`）→ AES 加密（`:280`）→ form 编码（`:289-290`）→ 组 URL `<scheme>://<interfaceHost>/eapi<path>`（`:291-293`）→ 头（Accept/UA/Referer，`:299-303`）→ 附 Cookie（`:304`）→ 发送（`:305,407-416`）→ 吸收 Set-Cookie（`:344-346`）→ 状态门（`:348-356`）→ JSON 解析（`:358-376`）→ 业务码（200 正常，301 过期，`:377-398`）。加密细节：md5(`nobody{path}use{json}md5forencrypt`) + PKCS#7 + `CCCrypt` AES-128-ECB + 大写 hex（`KMDirectCrypto.m:62-98`）。 |
| 依赖关系 | `KMDirectCrypto`（加密/常量）、`KMSessionStore`（cookie/device）、`KMUnblockService`（补源）、模型类；被全部业务与 UI 间接触达。 |
| 重要数据结构 | `KMAudioEntry{urlString,mime,source,bitrate,isTrial,expiresAt}`（`KMAPIClient.h:23-30`）；会话 JSON `{cookies,device_id,profile}`（`KMSessionStore.m:97-102`）。 |
| 外部/系统 API | `NSURLConnection`+`NSOperationQueue`（max 2）、`NSUserDefaults`、`NSJSONSerialization`、CommonCrypto（`CC_MD5`、`CCCrypt`）、`NSHTTPCookie`。 |
| 当前状态 | 已实现-真机可用（登录、歌单、搜索、推荐均依赖此管线）。 |
| 已知问题 | ① **https→http 降级**：TLS 失败后重试明文（`KMAPIClient.m:324-342`，`scheme:@"http"` 在 `:330`）——安全红线；② **POST 未抑制 `Expect:` 且未显式设 Content-Length**（`:295-305`）；③ 无业务级重试、无 `willPerformHTTPRedirection` 覆写；④ 传输/业务/缓存/音频解析挤在同一 1578 行文件；⑤ `NSUserDefaults` 与 `UIKit` 耦合进 API 层（`KMAPIClient.h:2`，`:18-19`）。 |
| 对其他模块影响 | 所有网络业务都经此单例；其「主队列回调」契约决定了各 UI 无需切线程。 |

---

## 3. 歌曲搜索、歌单、推荐

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 搜索（单曲/歌手/专辑/歌单，分页）、我的歌单分页、歌单曲目、雷达歌单、每日推荐、个人 FM、心动模式（intelligence）、云盘分页、歌手热歌、专辑曲目、喜欢列表。 |
| 入口文件 | `Core/KMAPIClient.m:558-1306`；UI 侧 `UI/KMPlaylistsVC.m`（首页 6 宫格 + 歌单列表）、`UI/KMSearchVC.m`、`UI/KMTrackListVC.m`。 |
| 关键实现 | 搜索 `searchWithKeywords:type:limit:offset:`（`KMAPIClient.m:1230-1306`）；歌单/云盘磁盘缓存（`:558-730`，文件 `playlists_cache.json`/`cloud_cache.json`，`:567,654`）；喜欢集合 `:181-208,1070-1226`；FM `:1195-1226`；歌词 `:1308-1342`。UI：首页 6 快捷块（每日/私人FM/心动/云盘/雷达/本地，`KMPlaylistsVC.m:30-38,187-195`），缓存优先 + `refreshGeneration` 防陈旧（`:40-80`），最后 3 行触发无限滚动；搜索 4 段分类（`KMSearchVC.m:16-17,54-114`），陈旧响应比对关键词+类型（`:315-393`）；通用曲目列表 5 源（`KMTrackListVC.m:5-11`），最后 8 行预取。 |
| 依赖关系 | 依赖 §2 传输层与 `KMTrack/KMPlaylist/KMArtist/KMAlbum` 模型、`KMImageLoader`（封面）。 |
| 重要数据结构 | 缓存 JSON（歌单/云盘）；`KMSearchType` 枚举（1/10/100/1000，`KMAPIClient.h:16-21`）。 |
| 外部/系统 API | `NSCachesDirectory`、`NSJSONSerialization`、`UITableView` 分页。 |
| 当前状态 | 已实现-真机可用。 |
| 已知问题 | ① 缓存按 uid 归属，不匹配时静默忽略（`KMAPIClient.m:585-590`）；② 搜索仅单页追加、无结果去重索引；③ 首页 6 宫格为硬编码功能，非可配置。 |
| 对其他模块影响 | 曲目列表点击统一进入 `KMPlayerManager playQueue:startIndex:`，是播放器的主要驱动入口。 |

---

## 4. pyncmd / 酷我 / 酷狗 音源解锁

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 当官方 `song/url` 拿不到可播资源时，并发查询 pyncmd、酷我、酷狗三个灰色音源，做标题/歌手/时长匹配，拒绝 FLAC/OGG，过滤酷我 11 秒占位片段，返回可播 URL。 |
| 入口文件 | `Core/KMUnblockService.m:262-543`（`resolveTrack:`）；调用点 `KMAPIClient.m:1454-1465`。 |
| 关键实现 | pyncmd `gdstudio.xyz`（`http`→`https` 升级，`KMUnblockService.m:346-376`）；酷我 `search.kuwo.cn`→`antiserver.kuwo.cn/anti.s`（`:378-464`）；酷狗 `mobilecdn.kugou.com`（**http**，`:468`）→ md5 key → `trackercdn.kugou.com`（`:466-542`）；8s 总超时（`:6`）、每请求 7.5s（`:7`）、并发 3（`:89,273`）、`dispatch_source` 截止取消（`:275-279,327-344`）、首个成功即取消兄弟（`:281-313`）；匹配规则：时长 ±5000ms、规范化标题全等、版本标记集合相等、歌手包含（`:152-181`）。 |
| 依赖关系 | `KMDirectCrypto`（md5/percentEscape）、`KMTrack`（name/artist/durationMs）。 |
| 重要数据结构 | `KMUnblockedResult{urlString,source,mime,bitrate}`（`KMUnblockService.h:5-10`）。 |
| 外部/系统 API | `NSURLConnection`、`CFStringNormalize`、`NSJSONSerialization`、`dispatch_source` 定时器。 |
| 当前状态 | 已实现-仅源码确认；**音源存活率未验证**（端点易变，pyncmd 域名可能失效）。 |
| 已知问题 | ① 端点硬编码且脆弱（`:348,381-382,432,468,520`）；② 酷狗搜索走明文 http（`:468`）；③ `kKMKuwoPlaceholderBytes` 常量定义但未用（`:9,456`）；④ 精确标题匹配可能误杀翻唱/版本差异；⑤ 无音源健康检查/熔断。 |
| 对其他模块影响 | 是「灰色歌曲可播」的唯一来源；其超时（8s）直接决定一次播放失败的最长等待。 |

---

## 5. 播放器、双 AVPlayer、队列与恢复

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 主/预载双 `AVPlayer`；后台预热下一首链接、`AVPlayerItem`、400px 封面与歌词；串行拆卸队列避免主线程卡顿；顺序/单曲/随机；FM 模式；失败重试与降级；`last_queue.json` 冷启动恢复；播放进度/时长快照。 |
| 入口文件 | `Core/KMPlayerManager.h:31-56`（公开属性）、`.m:106-128`（初始化）；播放驱动 `UI/*` 调 `playQueue:startIndex:`。 |
| 关键实现 | 双播放器字段 `:36-38,84-92`；预载 `:1382-1417`（第二 `AVPlayer` + 通知观察 `:1400-1405`，有效期 now+540s `:1411-1413`）；预载有效性四判 `:670-685`；转正 `:816-892`（指针交换+重挂观察者，`:816-845`，旧播放器退场 `:852-856`）；拆卸 `:327-345`（重建新 `AVPlayer`，异步清空旧 item）；item 创建 `:943-989`；失败：同曲重试 2 次×0.6s（`:22-24,1002-1012`）→ 3 连败暂停+Toast（`:1014-1022`）→ `advanceAfterFailure` 并把单曲循环降级为顺序（`:1079-1097`）；队列持久化 `:365-428`（防抖 0.8s、代际 token）；恢复 `:432-506`（仅内存队列为空时）。 |
| 依赖关系 | `KMAPIClient`（解析 URL/封面/歌词）、`KMLyricIndex`、`KMImageLoader`、`KMAlarmManager`（闹钟拉起播放）、`MPNowPlayingInfoCenter`。 |
| 重要数据结构 | 播放队列数组、`KMPlaybackMode`（`KMPlayerManager.h:8-12`）、预载槽 `preloadPlayer/preloadItem/preloadKey/preloadEntry/preloadGeneration`。 |
| 外部/系统 API | `AVPlayer`/`AVPlayerItem`、`AVAudioSession`、`MPNowPlayingInfoCenter`、`MPRemoteCommandCenter` 替代（iOS6 用 `UIEvent`/`beginReceivingRemoteControlEvents`）、`NSCachesDirectory`。 |
| 当前状态 | 已实现-真机可用（README 声称切歌 `<12ms`、预载切歌 `~227ms`，`README.md:12-15`）。 |
| 已知问题 | ① 直接 `[AVPlayerItem playerItemWithURL:]` 信任解析 URL（`:949,971-980`），无传输抽象——现代 HTTPS 兼容问题在此暴露；② 预载与转正两条路径需保持一致（`:1382-1417` vs `:816-892`）；③ 失败重试固定 0.6s，无网络类型感知。 |
| 对其他模块影响 | 迷你条、正在播放、队列页、闹钟全部读取其状态与通知；是全局最核心的状态源。 |

---

## 6. 歌词、封面、图片缓存

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | LRC/yrc/tlyric 解析 + O(log N) 当前行索引；封面两级内存缓存（8MB/240 缩略 + 6 张 400px LRU），支持取消、本地 artwork 解码、负缓存。 |
| 入口文件 | `Core/KMLyricParser.m`、`Core/KMLyricIndex.m`、`Core/KMImageLoader.m`；消费 `UI/KMNowPlayingVC.m`（歌词页）、`UI/KMTrackCell.m`（封面）。 |
| 关键实现 | LRC 正则多时间戳+排序（`KMLyricParser.m:18-21,45-71`）；yrc 逐字（`:75-134`）；译文就近 ±1500ms（`:136-152`）；索引二分（`KMLyricIndex.m:93-122`）。图片：缩略 `NSCache` 8MB/240（`KMImageLoader.m:5-8,81-83`）；400px 6 项 LRU（`:7,143-172`）；可取消 token（`:18-43`）；`NSURLConnection` + 45s 超时 + 不查缓存（`:281-294`）；本地 `MPMediaItemArtwork` 重绘（`:324-431`）；内存警告清理（`:105-133`）。 |
| 依赖关系 | `KMAPIClient`（在线歌词接口 `:1308-1342`、封面 URL `:212-235`）；被播放器与列表消费。 |
| 重要数据结构 | `KMLyricLine{timeMs,text,translation}`；`NSCache` + LRU 字典/数组；`KMImageRequest`（取消句柄）。 |
| 外部/系统 API | `NSRegularExpression`、`NSCache`、`NSURLConnection`、`MPMediaItemArtwork`、CoreGraphics 解码。 |
| 当前状态 | 已实现-真机可用。 |
| 已知问题 | ① 封面走 `NSURLConnection` 单请求、无并发上限控制（`:281-294`）；② 歌词逐字仅在 yrc 存在时可用；③ 无磁盘歌词缓存（仅在线结果内存/短缓存）。 |
| 对其他模块影响 | 封面缓存策略是 RSS 预算的关键（README 称 RSS 30–33MB，`README.md:19`）。 |

---

## 7. 本地音乐

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | `MPMediaQuery` 扫描设备 iPod 曲库，生成 `local:<pid>` 曲目；缓存列表；三层歌词（外挂 LRC / 内嵌 / 在线匹配）；不常驻 artwork 位图。 |
| 入口文件 | `Core/KMLocalMusicService.m`；UI `UI/KMTrackListVC.m`（local 源）、`UI/KMPlaylistsVC.m:openLocalMusic`。 |
| 关键实现 | 扫描跳过无 assetURL/pid（`KMLocalMusicService.m:41-55`）；合成 key `local:%llu`、`trackId=0`、`isLocal=YES`（`:77-88`）；缓存 `Caches/local_music_cache.json`（`:95-105,184-191`）；计数 memo（`:111-121`）；歌词三层：`Caches/local_lyrics/<pid>.json`（`:236-255,350-381`）、外挂 `/var/mobile/Media/KumoneLyrics`（`:244-246,396-415`）、内嵌 `MPMediaItemPropertyLyrics`/`AVURLAsset.lyrics`（`:419-447`）、在线搜索匹配（`:487-524,558-606`）；编码 UTF-8 BOM→UTF-8→GB18030→Latin1（`:264-287`）。 |
| 依赖关系 | `MPMediaQuery`、`KMTrack`、`KMImageLoader`（artwork）、`KMAPIClient`（在线歌词）。 |
| 重要数据结构 | 本地曲目数组（`isLocal` 标记）、歌词结果 `KMLocalLyricResult{lines,untimed,sourceLabel,tier}`（`KMLocalMusicService.h:9-14`）。 |
| 外部/系统 API | `MPMediaQuery`、`MPMediaItem`、`MPMediaItemArtwork`、`AVURLAsset`。 |
| 当前状态 | 已实现-真机可用（需设备有本地音乐）。 |
| 已知问题 | ① 本地歌词外挂目录硬编码 `/var/mobile/Media/KumoneLyrics`（`:245`）；② 扫描耗时未在超大曲库下验证；③ 在线歌词匹配依赖网络。 |
| 对其他模块影响 | 本地曲目直连 `localAssetURL`，绕过网络与代理（`KMPlayerManager.m:898-911`），因此不受现代 HTTPS 问题影响。 |

---

## 8. Now Playing、耳机与音频中断

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 写入 `MPNowPlayingInfoCenter`（标题/艺人/专辑/时长/进度/速率/封面）；远程控制事件；耳机拔出暂停；来电中断恢复；后台音频。 |
| 入口文件 | `KMPlayerManager.m:1513-1545`（Now Playing 写）；`:125,1768-1786`（远程控制）；`:251-300`（中断/路由）；`AppDelegate.m:143-167`（生命周期）。 |
| 关键实现 | 专用串行 `nowPlayingQueue` 原子构建字典（`:118,1513-1545`），artwork 惰性附加（`:1547-1549`）；中断 begin/end（`:251-287`）；耳机拔出（`:289-300`）；`Info.plist` `UIBackgroundModes=audio`（`Resources/Info.plist:52-55`）。 |
| 依赖关系 | `AVAudioSession`、`MPNowPlayingInfoCenter`、`KMImageLoader`（artwork）。 |
| 重要数据结构 | Now Playing 字典（7 键，`:1534-1543`）。 |
| 外部/系统 API | `MPNowPlayingInfoCenter`、`AVAudioSession`（category/activation `:207-219`）、`UIEvent` 远程控制。 |
| 当前状态 | 已实现-真机可用。 |
| 已知问题 | ① iOS 6 无 `MPRemoteCommandCenter`，用 `UIEvent` 老接口；② 中断恢复仅恢复播放态，未处理耳机切换设备重定向。 |
| 对其他模块影响 | 锁屏/控制中心信息依赖此模块；闹钟唤醒后也依赖其展示。 |

---

## 9. 睡眠定时

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 两种模式：倒计时 N 分钟到点暂停；播完当前曲停止。可取消。 |
| 入口文件 | `KMPlayerManager.m:1222-1281`；UI `KMNowPlayingVC.m`（`showSleepTimerSheet`）。 |
| 关键实现 | 倒计时 `dispatch_source` 1s 主队列自取消（`:1222-1262`）；播完本曲模式在 `itemDidPlayToEnd:` 消费（`:1264-1272,1743-1749`）；取消重置（`:1274-1281`）；状态经 `kKMPlayerSleepTimerDidChangeNotification` 广播。 |
| 依赖关系 | 播放器状态机、`UIActionSheet`（UI）。 |
| 重要数据结构 | `KMSleepTimerMode`（off/countdown/afterCurrentTrack，`KMPlayerManager.h:14-18`）、`sleepRemainingSeconds`。 |
| 外部/系统 API | `dispatch_source`、`UIActionSheet`。 |
| 当前状态 | 已实现-真机可用。 |
| 已知问题 | 无。功能封闭。 |
| 对其他模块影响 | 与闹钟互斥（闹钟触发会取消夜间残留睡眠定时，见 §10）。 |

---

## 10. 闹钟与 SpringBoard tweak

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | RTC `UILocalNotification` 每日闹钟；到点后 12s 内 4 次 Wi-Fi 重试拉「每日推荐」；失败依次降级：本地音乐随机 → 异步扫描 → 内置 24s `alarm_fallback.caf` 循环；SpringBoard 插件截获通知并亮屏解锁拉起 `kumone://alarm`。 |
| 入口文件 | `Core/KMAlarmManager.m`；`tweak/KumoneAlarmHook.m`；`tweak/KumoneAlarmHook.plist`。 |
| 关键实现 | 通知构建 `repeatInterval=NSDayCalendarUnit`、`soundName=alarm_fallback.caf`、`userInfo[kumone_alarm]`（`KMAlarmManager.m:234-247`）；重排 `:249-260`；一次性闹钟过期自禁 `:262-289`；30s 触发去抖 `:23,351-357`；12s 预算 `:26,390-399`；4 次×3s、`elapsed+3<12.5` 中止（`:24-25,440-451`）；降级链 `:385-388,450,467-555`；铃声在真播放开始即停（`:557-591`）；`debugForceDailyFailure`（NSError −1009，`.h:36`,`.m:454-462`）。Tweak：`MSHookMessageEx` 钩 `SBApplication -_fireNotification:`（`KumoneAlarmHook.m:118-125`），bundle 门 `com.kumone.ios6`（`:7,97-106`），15s 去抖（`:11,107-112`），`SBAwayController undimScreen`（`:69-73`）、`unlockWithSound:`（`:74-78`）、0.35s 后 `SBUserAgent openURL:`（`:79-89`）；plist 仅过滤 `com.apple.springboard`（`KumoneAlarmHook.plist:1-5`）。 |
| 依赖关系 | `KMPlayerManager`（拉起播放）、`KMLocalMusicService`（本地降级）、`KumoneAlarmHook.dylib`（SpringBoard）、`alarm_fallback.caf` 资源。 |
| 重要数据结构 | `KMAlarmPlaybackSource`（none/daily/local/ringtone，`KMAlarmManager.h:11-16`）；defaults 键 `kumone.alarm.*`（`.m:18-21`）。 |
| 外部/系统 API | `UILocalNotification`、`UIApplication scheduleLocalNotification`、私有 `SBApplication/SBAwayController/SBUserAgent`、MobileSubstrate。 |
| 当前状态 | 已实现-真机可用（README 明确「熄屏 RTC 闹钟」，`README.md:24-26`）。 |
| 已知问题 | ① 依赖 SpringBoard 私有 API（iOS6 限定，不可移植）；② 需 Respring 加载插件（`README.md:84`）；③ 降级链最长约 12s + 扫描时间，体验有延迟。 |
| 对其他模块影响 | 唯一跨进程模块；其 dylib 安装路径/标识决定共存（见 07）。 |

---

## 11. 二维码登录

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 本地生成 ISO/IEC 18004 二维码（Byte 模式 v1–10 EC-M），展示后每 2s 轮询登录状态（800 过期/801 待扫/802 已扫/803 成功），成功后拉取用户资料与喜欢列表。 |
| 入口文件 | `Core/KMQRCodeGenerator.m`（编码）、`UI/KMQRLoginVC.m`（界面与轮询）、`KMAPIClient.m:459-535`（unikey/check）。 |
| 关键实现 | 编码：版本规格表 `KMQRCodeGenerator.m:20-31`、GF(256) `:49-63`、RS `:65-88`、掩码/惩罚 `:226-316`、`encode_qr` `:318-451`、RGBA 渲染 `:455-536`；上限 213 UTF-8 字节（`:319`）。UI：`createQR` 生成 `https://<webHost>/login?codekey=`（`KMAPIClient.m:475-476`）→ 本地渲染 200px（`:477`）；轮询 `KMQRLoginVC.m:103-110`，分派 `:126-144`；803 → 资料 + 喜欢（`KMAPIClient.m:515-535`）。 |
| 依赖关系 | `KMAPIClient`、`KMDiagnostics`、`KMToast`、`KMUITheme`。 |
| 重要数据结构 | 编码器内部 `KMQRVersionSpec`、`KMQRGrid`（57×57，`.m:90-94`）；VC `qrView/statusLabel/pollTimer/qrKey/finished`（`.m:12-19`）。 |
| 外部/系统 API | CoreGraphics `CGBitmapContext`、`NSTimer`、`performSelector:afterDelay:`。 |
| 当前状态 | 已实现-真机可用。 |
| 已知问题 | ① 轮询计时器在默认 RunLoop 模式，滚动时暂停（`KMQRLoginVC.m:103-110`）；② 编码器固定栈缓冲仅支持 v≤10（`.m:374-388`）；③ 依赖 API 透传 800–803。 |
| 对其他模块影响 | 登录成功后刷新喜欢集合，影响所有曲目列表的心形状态。 |

---

## 12. 诊断日志

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | 结构化文本日志落盘 `/var/mobile/kumone_m2.log`（256KB 截断），异步追加、可 flush、可 reset；进程内 `MACH_TASK_BASIC_INFO` 采 RSS。 |
| 入口文件 | `Core/KMDiagnostics.m`。 |
| 关键实现 | 路径 `:4,30-32`；串行 `logQueue` 异步追加、文件句柄或原子创建（`:44-72`）；256KB 截断（`:5,55-61`）；flush 屏障（`:40-42`）；RSS（`:74-93`）。 |
| 依赖关系 | 被全模块调用（几乎每个失败路径都 log）。 |
| 重要数据结构 | 无；纯文件。 |
| 外部/系统 API | `NSFileHandle`、`dispatch_queue`、`task_info`。 |
| 当前状态 | 已实现-真机可用（自测依赖其输出）。 |
| 已知问题 | ① 日志路径固定、与 Kumone 共享文件名，共存需改名；② 无级别/模块过滤；③ 256KB 截断会丢早期日志。 |
| 对其他模块影响 | 自测脚本靠日志 `autotest: DONE` 判定（`autotest.sh:32-40`）。 |

---

## 13. 自测与回归测试

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | `KMM3Autotest` 脚本化真机验收驱动，7 种模式：`scroll / coldrestore / ui101 / v110 / v120 / v130 / v131`；通过 `/var/mobile/km_autotest.trigger` 或 `kumone://autotest` 触发；Release 构建剥离。 |
| 入口文件 | `Sources/Debug/KMM3Autotest.m`（约 117KB）；`Sources/Debug/KMM3Autotest.h:10-19`；`KMAppDelegate.m:60-92`（触发判定）；`scripts/autotest.sh`。 |
| 关键实现 | 各 `startXxxPassWithRootController:` 方法（`.h:11-19`）；断言写入日志；脚本轮询 `autotest: DONE`（`autotest.sh:32-40`），PASS = DONE 且 `failures=0`（`:57-66`）。 |
| 依赖关系 | 全部 UI/播放/网络模块（它要驱动它们）。 |
| 重要数据结构 | 内部用例状态；日志文本协议。 |
| 外部/系统 API | `NSTimer`、UI 自动化（`sendActionsForControlEvents` 等）、文件触发。 |
| 当前状态 | 已实现-真机可用（v1.3.1 验收依赖）。 |
| 已知问题 | ① **触发器路径拼写 bug**：脚本写 `/var/mobile/km_autotest.trigge`（缺 `r`，`autotest.sh:15`），App 读 `.trigger`（`KMAppDelegate.m:15`），文件触发永不生效，只有 `kumone://$MODE` URL 可用，导致 `scroll/coldrestore/ui101` 等模式不可达；② 自测仅为文本断言，无结构化报告；③ 117KB 单文件，维护成本高。 |
| 对其他模块影响 | 无生产影响（Release 剥离），但它是唯一自动化回归手段。 |

---

## 14. 构建、打包、安装与卸载

| 项 | 内容 |
| :-- | :-- |
| 功能说明 | Theos 构建（tweak 先编、ldid 签名、主程序 `make package`）、deb/ipa 产出、WSL DrvFS 权限修复、SSH 安装、uicache 刷新、卸载清理日志。 |
| 入口文件 | `Makefile`、`tweak/Makefile`、`scripts/build.sh`、`scripts/deb_pack.sh`、`scripts/deploy.sh`、`layout/DEBIAN/{postinst,postrm}`、`control`。 |
| 关键实现 | `TARGET iphone:clang:6.1:6.0`、`ARCHS armv7`、`-Hsha1 -S`、gzip、`_THEOS_PLATFORM_DPKG_DEB=./scripts/deb_pack.sh`（`Makefile:1-6`）；框架 7 个（`:12`）；文件清单（`:20-53`）；autotest 开关（`:14-18,55-57`）；`after-package` 打 IPA（`:61-67`）。build.sh：CRLF 规范化、先编 tweak、ldid 签名、`make clean package`、统计 warning/error（`build.sh:9-56`）。deb_pack：0755/0644 权限规范 + `dm.pl`（`deb_pack.sh:24-38`）。deploy：SSH 密钥算法兼容、选最新 deb、`dpkg -i`、uicache、Respring 提示（`deploy.sh:9-33`）。postinst 仅 `uicache`（`postinst:1-3`）；postrm 删两个日志 + uicache（`postrm:1-6`）。 |
| 依赖关系 | Theos/iPhoneOS6.1.sdk、`ldid`、`otool`、`dm.pl`、`fakeroot`、SSH。 |
| 重要数据结构 | `control` 元数据：`com.kumone.ios6` v1.3.1（`control:1-4`）；`Info.plist` bundle/scheme/版本（`Resources/Info.plist:18-19,26-35,56-66`）。 |
| 外部/系统 API | Theos makefile 体系、`ldid`、`dpkg`、`uicache`、OpenSSH。 |
| 当前状态 | 已实现-真机可用（v1.3.1 已产出 `packages/com.kumone.ios6_1.3.1_iphoneos-arm.deb`）。 |
| 已知问题 | ① **`verify.sh` 几乎全是 print-only**：只有「缺 otool/ldid」和「缺 .deb」会 `exit 1`（`verify.sh:11-15`），签名/SDK/禁用符号/资源/剥符号异常**不会失败**（`:26-90`）；② install 路径为 `/Applications/KumoneIOS6.app`（`verify.sh:21-24`），非数据分区；③ `deploy.sh` 临时文件 `/tmp/kumone.deb` 固定名，双 App 共存会冲突；④ `autotest.sh` 触发器拼写 bug（见 §13）。 |
| 对其他模块影响 | 安装路径与 bundle/scheme/日志名是「共存」设计的全部关键点（见 `07`）。 |

---

## 15. 功能点计数（供 09 汇总）

| 域 | 功能点数 |
| :-- | :-- |
| 1 生命周期与导航 | 5（入口/窗口/三Tab/迷你条/modal 播放/URL 路由） |
| 2 API·加密·登录·Session | 6（eapi 加密/传输/会话落盘/登录态/过期/退出） |
| 3 搜索·歌单·推荐 | 9（搜索4类/我的歌单/歌单曲目/雷达/每日/FM/心动/云盘/歌手/专辑/喜欢） |
| 4 音源解锁 | 4（pyncmd/酷我/酷狗/并发仲裁） |
| 5 播放器 | 8（双播放器/预载/转正/拆卸/失败重试/队列持久化/恢复/模式） |
| 6 歌词·封面 | 5（LRC/yrc/译文/索引/封面双缓存） |
| 7 本地音乐 | 4（扫描/缓存/三层歌词/编码） |
| 8 Now Playing/中断 | 4（NowPlaying/远程控制/中断/耳机） |
| 9 睡眠定时 | 3（倒计时/播完停/取消） |
| 10 闹钟 | 6（调度/重试/本地降级/铃声降级/SpringBoard钩子/唤醒） |
| 11 二维码登录 | 4（编码/展示/轮询/成功入态） |
| 12 诊断日志 | 4（落盘/flush/reset/RSS） |
| 13 自测 | 7（7 模式） |
| 14 构建发布 | 7（构建/签名/打包/安装/卸载/共存/回滚） |
| **合计** | **76**（去重合并后按「用户可感知功能」计 **68**，见 09） |

> 说明：76 为细粒度功能点计数；68 为去掉「构建/发布/自测」等工程性条目前的用户可感知功能数（详见 `09` 的口径）。
