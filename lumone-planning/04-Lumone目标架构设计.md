# 04 · Lumone 目标架构设计

> 阶段：Phase 0（只读规划，不编写任何实现代码）
> 约束：Objective-C + C；iOS 6.1 SDK；armv7；不使用 iOS 7+ API；320×480；低内存低 CPU。
> 本文是**架构建议**，其中「沿用/封装/重写」的判定与 `02-源码资产复用矩阵.md` 保持一致。

---

## 0. 一句话架构

**分层 + 协议化 Provider + 统一播放资源模型 + 双通道网络（控制面 / 媒体面）+ 独立媒体代理 + 独立存储与测试模块。**

- 控制面（JSON API、登录、歌词、歌单）走 `LMNetworkClient`（封装 LegacyNetworkKit）。
- 媒体面（音频字节流）走 `LMMediaProxy` + 独立的第二个 `LMNetworkClient` 实例，AVPlayer 只访问 `127.0.0.1`。
- 业务层（`LMLibraryService`、`LMPlaybackCoordinator`）不直接碰 curl/URLConnection；UI 层不直接碰业务单例以外的任何东西。

---

## 1. 为什么需要重新分层（而不是复制 Kumone）

Kumone 的现实结构是「一个大 `KMAPIClient`（1578 行）+ 一个大 `KMPlayerManager`（约 61KB）+ 12 个 UI 控制器」，模块间靠单例与通知耦合。它跑得稳，但存在三个结构性问题，会在「多平台 / 多音源 / 现代 HTTPS」目标下放大：

1. **传输与业务混在一起**：`KMAPIClient` 同时负责 eapi 加密、URLConnection、缓存、业务解析（证据：`Core/KMAPIClient.m:245-417` 的 `postEAPI:` 与 `1346-1576` 的音频解析同处一文件）。换网络栈要动业务文件。
2. **音源来源没有抽象**：官方 URL、pyncmd、酷我、酷狗在 `resolveAudioForTrack:` 里用 if/else 串起来（`Core/KMAPIClient.m:1440-1479`），新增音源必须改核心方法。
3. **播放资源与歌曲混为一谈**：`KMTrack` 只有元数据，实际可播 URL 在 `KMPlayerManager` 内部临时解析，没有「资源」这一层对象，导致无法表达「同一首歌、多个候选音源、不同音质、会过期」。

Lumone 的分层就是为了把这三件事拆开：**传输 / 来源 / 资源** 各自可替换、可测试。

---

## 2. 目录树（建议）

```
lumone-ios6/
├── Makefile
├── control
├── Lumone-Prefix.pch
├── Resources/
│   ├── Info.plist
│   ├── ca-bundle.crt
│   ├── alarm_fallback.caf
│   └── icons/…
├── layout/
│   ├── DEBIAN/{postinst,postrm}
│   └── Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.{dylib,plist}
├── tweak/
│   ├── Makefile
│   └── LumoneAlarmHook.m
├── Sources/
│   ├── main.m
│   ├── App/
│   │   ├── LMAppDelegate.{h,m}          # 生命周期、URL scheme(lmone://)、路由
│   │   └── LMRouter.{h,m}               # scheme → 页面/动作 的集中路由表
│   ├── Foundation/
│   │   ├── LMDefines.h                  # 版本、日志宏、编译开关
│   │   ├── LMDiagnostics.{h,m}          # 文件日志 + RSS 采样（沿用 Kumone 思路）
│   │   └── LMNotifications.h            # 全局通知名集中声明
│   ├── Storage/
│   │   ├── LMStoragePaths.{h,m}         # 所有路径的唯一来源（沙盒+数据分区）
│   │   ├── LMDiskCache.{h,m}            # 通用 JSON/文件缓存（TTL、原子写）
│   │   └── LMSessionStore.{h,m}         # cookie/device/profile 持久化
│   ├── Network/
│   │   ├── LMNetworkClient.{h,m}        # 封装 LNKClient：超时、重试、凭证策略
│   │   ├── LMRequestFactory.{h,m}       # 构造 LNKRequest（头、编码、POST）
│   │   ├── LMCredentialPolicy.{h,m}     # 何时允许带凭证、https-only 规则
│   │   └── LMResponseError.{h,m}        # 统一网络错误模型
│   ├── Crypto/
│   │   └── LMCrypto.{h,m}               # 由 KMDirectCrypto 迁移（A 类）
│   ├── Providers/
│   │   ├── LMProviderProtocol.h        # 音乐平台协议
│   │   ├── LMProviderRegistry.{h,m}    # 已安装平台 + 启用顺序
│   │   ├── NetEase/
│   │   │   ├── LMNetEaseProvider.{h,m} # eapi 业务（搜索/歌单/云盘/FM/歌词）
│   │   │   └── LMNetEaseAuth.{h,m}     # 二维码登录/会话
│   │   └── Unblock/
│   │       ├── LMUnblockAggregator.{h,m}   # 并发仲裁 + 超时（沿用匹配逻辑）
│   │       ├── LMSourcePyNcmd.{h,m}
│   │       ├── LMSourceKuwo.{h,m}
│   │       └── LMSourceKugou.{h,m}
│   ├── Models/
│   │   ├── LMTrack.{h,m}
│   │   ├── LMPlaylist.{h,m}
│   │   ├── LMArtist.{h,m}
│   │   ├── LMAlbum.{h,m}
│   │   ├── LMLyricLine.{h,m}
│   │   └── LMPlaybackResource.{h,m}    # 新增：一次可播资源
│   ├── Library/
│   │   ├── LMLibraryService.{h,m}      # 对 UI 的曲库门面（发现/搜索/歌单）
│   │   ├── LMLocalMusicService.{h,m}   # 本地 iPod 曲库
│   │   └── LMLyricService.{h,m}        # 3 层歌词解析 + 索引
│   ├── Media/
│   │   ├── LMMediaEngine.{h,m}         # AVPlayer ×2、播放状态机
│   │   ├── LMPlaybackCoordinator.{h,m} # 队列/模式/预载/切歌（业务）
│   │   ├── LMAudioProxy.{h,m}          # 回环 HTTP 代理（方案 D）
│   │   ├── LMAudioProxySession.{h,m}
│   │   ├── LMAudioProxyConnection.{h,m}
│   │   └── LMNowPlayingCenter.{h,m}    # MPNowPlayingInfoCenter/远程控制
│   ├── Alarm/
│   │   └── LMAlarmManager.{h,m}
│   ├── UI/
│   │   ├── Theme/LMTheme.{h,m}
│   │   ├── Components/…
│   │   └── Screens/…                   # 10 个页面控制器
│   └── Debug/
│       ├── LMAutotest.{h,m}
│       └── LMTestSuite.{h,m}
├── scripts/{build,verify,deb_pack,deploy,autotest}.sh
└── lumone-planning/                    # 本阶段文档（不属于产物）
```

> 命名前缀统一 `LM`；目录按「层」而非按 Kumone 的「Core/UI」粗分。测试代码放在 `Debug/` 并通过编译开关剥离（与 Kumone `ENABLE_AUTOTEST` 一致）。

---

## 3. 分层与依赖方向

```
        ┌──────────────────────────────────────────────┐
        │                    UI 层                      │
        │  Screens / Components / Theme                 │
        └───────────────┬──────────────────────────────┘
                        │ 依赖（只读服务 + 通知）
        ┌───────────────▼──────────────────────────────┐
        │                 业务门面层                    │
        │  LMLibraryService · LMPlaybackCoordinator     │
        │  LMAlarmManager · LMLyricService              │
        └───────┬───────────────────────┬──────────────┘
                │                       │
     ┌──────────▼─────────┐   ┌─────────▼──────────────┐
     │   Providers 层     │   │       Media 层          │
     │  Protocol/Registry │   │ Engine/Proxy/Session    │
     │  NetEase/Unblock   │   │ (AVPlayer + 回环代理)    │
     └──────────┬─────────┘   └─────────┬──────────────┘
                │                       │
        ┌───────▼───────────────────────▼──────────────┐
        │              Network 层（LNK 封装）           │
        │  LMNetworkClient ×2（控制 / 媒体）            │
        │  LMRequestFactory · LMCredentialPolicy        │
        └───────┬──────────────────────────────────────┘
                │
        ┌───────▼──────────┐   ┌───────────────────────┐
        │  Crypto 层       │   │  Storage 层            │
        │  LMCrypto        │   │  Paths/Cache/Session   │
        └──────────────────┘   └───────────────────────┘
        ┌──────────────────────────────────────────────┐
        │  Foundation（Diagnostics / Defines）          │
        └──────────────────────────────────────────────┘
```

**铁律**

1. 依赖只能**向下**；下层不得 import 上层（`Storage` 不得知道 `UI`；`Network` 不得知道 `Providers`）。
2. UI 只通过 `LMLibraryService` / `LMPlaybackCoordinator` / 通知与业务交互，**不直接**持有 `LMNetworkClient` 或 `LMAudioProxy`。
3. `Media` 层不解析任何平台 JSON；它只接受 `LMPlaybackResource`。
4. `Providers` 层不直接创建 `AVPlayer`；它只产出 `LMPlaybackResource`。
5. 唯一允许跨层共享的是 `Models` 与 `LMNotifications`。

---

## 4. 统一数据模型

### 4.1 歌曲身份：`LMTrack`

在 Kumone `KMTrack`（`Sources/Models/KMTrack.h`）字段基础上，新增「来源无关身份」：

```objc
typedef NSString *LMProviderID;   // @"netease" | @"local" | ...
@interface LMTrack : NSObject
@property (copy) LMProviderID provider;   // 归属平台
@property (copy) NSString *providerTrackID; // 平台内 ID（网易云为 long long 字符串）
@property (copy) NSString *name, *artist, *album;
@property (assign) NSInteger durationMs;
@property (copy) NSString *coverPath, *coverLargePath;
@property (assign) BOOL noCopyright, isCloud, isLocal;
// 本地曲库
@property (strong) NSURL *localAssetURL;
@property (strong) NSNumber *localPersistentID;
// 唯一键：provider + id（本地用 persistentID）
- (NSString *)globalKey;
@end
```

**关键决策**：`globalKey = "<provider>:<id>"` 作为播放队列、缓存、去重的唯一键，替换 Kumone 里散落的 `trackId`/`trackIdString` 双字段（`Sources/Models/KMTrack.h:7-8`）。歌词、封面、播放资源都以 `globalKey` 关联。

### 4.2 播放资源：`LMPlaybackResource`（新增核心对象）

这是 Kumone 缺失、Lumone 必须补上的一层：

```objc
typedef NS_ENUM(NSInteger, LMResourceKind) { LMResourceKindDirectURL, LMResourceKindProxied };
@interface LMPlaybackResource : NSObject
@property (copy) NSString *urlString;        // 上游真实 URL（https）
@property (copy) NSString *mime;             // audio/mpeg | audio/mp4
@property (assign) NSInteger bitrate;
@property (copy) NSString *source;           // netease|pyncmd|kuwo|kugou|local
@property (assign) BOOL isTrial;
@property (assign) NSTimeInterval expiresAt; // 0 = 不过期
@property (assign) LMResourceKind kind;      // 直连 or 需代理
@property (copy) NSDictionary *requiredHeaders; // 音源强制的头（如 Referer）
- (BOOL)isExpiredAt:(NSTimeInterval)now;
@end
```

- **为什么单独建模**：同一首歌可能有「官方 128k / 官方 64k / 酷我 / 酷狗」多个 `LMPlaybackResource`，各自会过期、各有格式与头要求。把它对象化后，重解析、降级、预载都变成对数组的操作，而不是改 if/else。
- `kind` 让「是否走本地代理」成为数据属性：控制面 LNK 无法直连的现代 HTTPS 源，标 `Proxied`；本地曲库标 `DirectURL`（`file://`/`ipod-library://`）。

### 4.3 队列模型：`LMPlaybackCoordinator` 内部

- `NSArray<LMTrack *> *queue` + `NSInteger currentIndex` + `LMPlaybackMode`（顺序/单曲/随机，沿用 Kumone `KMPlaybackMode`）。
- 每项额外持有 `LMPlaybackResource *resolved` 与 `AVPlayerItem *preloadedItem`（预载槽）。
- **双播放器保持 Kumone 已验证的「主 + 预载」结构**（`Sources/Core/KMPlayerManager.m` 的 item 创建/预载/转正逻辑），但把「解析资源」从播放器里抽出到 `LMLibraryService`/`LMUnblockAggregator`，播放器只接收 `LMPlaybackResource`。
- 队列持久化只存 `LMTrack` 元数据 + `currentIndex` + 模式（沿用 Kumone `last_queue.json` 思路，见 `Sources/Core/KMPlayerManager.m` 的 `savedQueueFilePath/restoreLastQueueIfNeeded`），**不存音频、不存资源 URL**（URL 会过期）。

### 4.4 歌词模型

沿用 Kumone 的 `KMLyricLine` + `KMLyricIndex`（O(log N) 查当前行，`Sources/Core/KMLyricIndex.h`）。`LMLyricService` 负责「外挂 LRC / 内嵌 / 在线匹配」三层解析（沿用 `KMLocalMusicService` 与 `KMLyricParser` 的成熟逻辑），索引对象不变。

---

## 5. Provider 可扩展设计

### 5.1 协议

```objc
@protocol LMMusicProvider <NSObject>
@required
- (LMProviderID)providerID;                 // @"netease"
- (NSString *)displayName;                  // @"网易云音乐"
- (BOOL)isConfigured;                        // 是否已登录/可用
// 曲库
- (void)searchTracks:(NSString *)kw type:(LMSearchType)t page:(NSInteger)p completion:(void(^)(NSArray<LMTrack*>*, BOOL hasMore, NSError*))cb;
- (void)fetchPlaylistsWithCompletion:(void(^)(NSArray<LMPlaylist*>*, NSError*))cb;
- (void)fetchPlaylistTracks:(NSString *)pid completion:(void(^)(NSArray<LMTrack*>*, NSError*))cb;
- (void)fetchLyricForTrack:(LMTrack *)t completion:(void(^)(NSArray<LMLyricLine*>*, NSError*))cb;
// 资源
- (void)resolveResourceForTrack:(LMTrack *)t
                       quality:(LMAudioQuality)q
                    completion:(void(^)(LMPlaybackResource *res, NSError *err))cb;
@optional
- (void)fetchDailyRecommendWithCompletion:…;
- (void)fetchPersonalFMWithCompletion:…;
@end
```

### 5.2 音源（unblock）不是 Provider，而是「资源补充器」

这一点必须讲清楚，否则扩展会走偏：

- **Provider** = 一个音乐平台（有自己的曲库、账号、搜索）。当前只有 `NetEase`；未来可加 `QQMusic`、`Spotify`（若有 iOS6 可用的 API）。
- **Source / Unblocker** = 当 Provider 对某首歌拿不到可播资源时，按顺序去「灰色音源」找替代 URL。它是一个**资源解析链**，实现 `LMResourceSource` 协议：

```objc
@protocol LMResourceSource <NSObject>
- (NSString *)sourceID;             // @"pyncmd" | @"kuwo" | @"kugou"
- (BOOL)isEnabled;
- (void)resolveTrack:(LMTrack *)t completion:(void(^)(LMPlaybackResource *res))cb;
@end
```

- `LMUnblockAggregator` 并发跑所有已启用 source，8s 总超时、首个通过匹配的胜出（沿用 `KMUnblockService` 的匹配/超时逻辑，`Sources/Core/KMUnblockService.m:262-543`）。
- `LMProviderRegistry` 管理 Provider 列表；`LMUnblockAggregator` 管理 Source 列表与顺序。**音源管理页直接读写这两张注册表**，这就是「音源管理」页的数据基础。

### 5.3 扩展新平台的成本

- 加一个音乐平台：实现 `LMMusicProvider`，在 `LMProviderRegistry` 注册，UI 自动出现该平台的入口（若 UI 做平台维度）。
- 加一个音源：实现 `LMResourceSource`，注册，音源管理页自动多一行。
- **核心 `LMPlaybackCoordinator` 不需改动**——这正是 Kumone 当前 `if/else` 结构做不到的。

---

## 6. 网络层：双客户端 + 凭证策略

| 关注点 | 设计 |
| :-- | :-- |
| 客户端数量 | **最多 2 个** `LMNetworkClient` 实例：`controlClient`（JSON/登录/歌词）与 `mediaClient`（音频字节流）。二者各自对应一个 LNK 媒体/普通请求入口。 |
| 底层 | 复用 LegacyNetworkKit（静态 OpenSSL/libcurl/zlib）。`LMNetworkClient` 是**薄封装**，不重写 curl 逻辑。 |
| 凭证策略 | `LMCredentialPolicy` 集中判定：只有「与 Provider 主域同源」的 https 请求才附带 cookie；跨源重定向一律剥离（沿用 LNK 已有行为，`LegacyNetworkKit/src/LNKClient.m` 的重定向凭证剥离）。 |
| 明文降级 | **禁止**在 Lumone 中保留 `KMAPIClient.m:324-336` 的 https→http 降级。改为「系统优先 + LNK https 兜底」，任何情况下不发明文。策略集中在 `LMCredentialPolicy`，可单测。 |
| 超时/重试 | 集中配置：控制面 15s、媒体面连接 15s/低速 30s；重试只对幂等 GET，且最多 1 次。 |
| POST 头 | `LMRequestFactory` 对 POST 显式设置 `Expect:`（抑制 100-continue）并设置 `Content-Length`，修复 Kumone 未处理项。 |

---

## 7. Media 层：三方分离

```
LMPlaybackCoordinator（业务：队列/模式/预载/切歌）
        │ 提供 LMPlaybackResource(kind=Proxied/Direct)
        ▼
LMMediaEngine（AVPlayer ×2，纯播放状态机）
        │ AVPlayerItem URL = http://127.0.0.1:<port>/audio/<token>
        ▼
LMAudioProxy（回环 HTTP 服务）
        │ 每个连接 = 一个上游 Range 请求
        ▼
LMNetworkClient(media) → LNK Media Stream → 真实 HTTPS CDN
```

- **`LMMediaEngine` 不解析 URL**：它拿到的永远是「本地代理 URL + token」或「直连 URL」。
- **`LMAudioProxy` 生命周期绑定播放会话**：一次 `playQueue` 建立一个代理 token 表；切歌/停止时释放旧 token 及其连接。代理可全程常驻（端口在启动时绑定一次），也可按会话启停——建议**常驻单例 + token 表**，减少端口反复绑定的风险。
- **双播放器并发**：主/预载各用独立 token 与独立上游 LNKTask；`LMAudioProxy` 每连接独立线程（沿用 B3 已验证的每连接线程模型），并受 `maxConnections`（建议 16）约束。
- **失败降级**：媒体代理不可用时（端口绑定失败/进程内异常），`LMMediaEngine` 回退到「直连 URL（若资源 kind=DirectURL 且系统栈可播）」或提示重试；绝不崩溃。

---

## 8. 存储与隔离

| 数据类型 | 位置（示例） | 说明 |
| :-- | :-- | :-- |
| 会话（cookie/device/profile） | `Library/Application Support/lumone/session.json`，0600 | 与 Kumone 的 `kumone_session.json` **完全不同名** |
| 元数据缓存（歌单/云盘/本地列表） | `Library/Caches/lumone/*.json` | TTL 由 `LMDiskCache` 管理 |
| 歌词缓存 | `Library/Caches/lumone/lyrics/` | 与本地歌词目录分开 |
| 日志 | `Library/Logs/lumone.log` 或 `/var/mobile/lumone_m2.log` | 路径前缀 `lumone` |
| 音频 | **不落盘** | 维持「零磁盘缓存」；音源 URL 只在内存缓存（TTL 10 分钟） |
| 封面 | **仅内存** | 8MB 缩略 + 6 张大图 LRU（沿用 Kumone 策略） |
| 数据分区 | `/var/mobile/LegacyApps/Lumone/…` + 符号链接到 `/Applications/Lumone.app` | 与 Kumone 分区隔离；详见 07 |

- `LMStoragePaths` 是**唯一**允许出现路径字符串的地方；所有模块向它取路径。这样迁移/共存只改一处。

---

## 9. 线程模型

| 线程/队列 | 用途 | 约束 |
| :-- | :-- | :-- |
| 主线程 | UI、AVPlayer 控制、通知派发 | 切歌 < 12ms；不做 IO |
| LNK 网络线程 ×2 | curl_multi 泵（控制/媒体各一） | 由 LNK 内部管理，业务不阻塞其回调 |
| `lm.session` 串行 | 会话读写 | — |
| `lm.cache` 串行/并发 | 磁盘缓存 JSON 读写 | — |
| `lm.scan` 后台 | MPMediaQuery 扫描 | 不持有 UIImage |
| `lm.decode` 后台 | 封面解码（scale=1.0） | 完成后回主线程 |
| `lm.teardown` 串行 | 播放项拆卸/挂载 | 与 Kumone `teardownQueue` 同思路 |
| 代理连接线程 | 每个 HTTP 连接一个 | 有上限，超限拒绝或排队 |

---

## 10. 是否重写「统一歌曲模型 / 音源协议 / 播放资源 / 队列 / 缓存」的判断

| 对象 | 判断 | 理由 |
| :-- | :-- | :-- |
| 统一歌曲模型 | **重新设计（B/C 之间）** | 需要 `provider + globalKey` 支撑多平台；字段沿用 KMTrack。 |
| 音源协议 | **新增抽象（B）** | Kumone 只有隐式 if/else；抽出 `LMResourceSource` 协议，逻辑可搬。 |
| 播放资源模型 | **新增对象（核心增量）** | Kumone 缺失此层；是「多音源 + 过期 + 代理」的载体。 |
| 播放队列模型 | **保留结构、重写归属（B）** | 双播放器/预载/持久化逻辑成熟，搬到 `LMPlaybackCoordinator`，但资源解析外移。 |
| 缓存策略 | **保留策略、换实现位置（A/B）** | 内存封面缓存、元数据磁盘缓存、零音频落盘策略正确，搬到 `LMDiskCache`/`LMStoragePaths`。 |

**明确不做的事**：不重写 `KMDirectCrypto`（A）、`KMQRCodeGenerator`（A）、LegacyNetworkKit 底层 curl 逻辑（封装而非重写）。这些是已经验证稳定的底层，为了「架构整洁」重写它们只会引入回归风险。

---

## 11. 构建与测试模块（架构视角）

- **构建**：独立 Theos 工程，`TARGET := iphone:clang:6.1:6.0`，`ARCHS := armv7`，沿用 `-Hsha1 -S`、gzip、`deb_pack.sh`。模块化 `_FILES` 按目录分组（`LM_APP_FILES`、`LM_CORE_FILES`、`LM_UI_FILES`、`LM_TEST_FILES`）。
- **测试**：`Debug/LMTestSuite` 提供断言框架（`LM_ASSERT_EQ` 等）+ 分套件（网络/播放/代理/UI/闹钟）；通过 `lmone://autotest?suite=xxx` 或 `/var/mobile/lumone_autotest.trigger` 触发；Release 构建 `ENABLE_AUTOTEST=0` 时整体剥离，并在 `verify.sh` 中断言测试符号为 0。
- 详见 `07-Lumone分阶段开发计划.md`。

---

## 12. 架构风险（详见 08）

1. Provider 抽象若过度设计，会在只有 1 个平台时增加无谓复杂度——本方案用「Provider 只管曲库/资源，Source 只管补资源」的极简二分来控制。
2. 双 `LMNetworkClient` 若共享底层全局状态（curl global init、CA 路径），需确认 LNK 支持多实例；B 阶段已验证单实例多流，**多实例**仍需验证（列入 08）。
3. `LMAudioProxy` 常驻端口的生命周期与「App 后台被系统回收」的交互需真机验证。
4. 资源过期重解析（签名 URL 过期）尚未有真实用例（B3 使用稳定公开源），架构保留 `LMPlaybackResource.expiresAt` 但重解析路径未验证。
