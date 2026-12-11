# 06 · Kumone → Lumone 功能迁移矩阵

> 阶段：Phase 0（只读规划）
> 用途：把 `01` 的功能清单逐项映射到 `04` 的目标架构，标注复用策略、依赖、阶段与验收。
> 阶段编号与 `07-Lumone分阶段开发计划.md` 完全一致：**P1 地基 / P2 控制面 / P3 播放与媒体 / P4 新 UI / P5 音源与闹钟 / P6 测试与发布**。
> 复用策略沿用 `02` 的 A/B/C/D/E。

---

## 0. 阶段与功能映射总览

| 阶段 | 主题 | 覆盖功能域 |
| :-- | :-- | :-- |
| P1 | 地基与骨架 | 工程/构建、存储隔离、诊断、加密、会话、模型、LNK 封装 |
| P2 | 控制面与曲库 | eapi 传输、登录、搜索/歌单/推荐、歌词解析、封面缓存 |
| P3 | 播放与媒体面 | 双播放器、队列/恢复、媒体代理、本地音乐、Now Playing/中断、睡眠定时 |
| P4 | 新 UI | 主题、组件、10 个页面、导航 |
| P5 | 音源与闹钟 | 三源解锁、闹钟调度/降级、SpringBoard 钩子 |
| P6 | 测试与发布 | 自测体系、verify 硬化、共存打包、回滚 |

---

## 1. 逐功能迁移矩阵

| # | 功能 | 原实现（证据） | 新模块归属 | 复用 | 前置依赖 | 阶段 | 验收标准 | 真机测试 |
| :-- | :-- | :-- | :-- | :-- | :-- | :-- | :-- | :-- |
| 1 | 进程入口/窗口 | `Sources/main.m:4-8`；`KMAppDelegate.m:52-56` | `App/LMAppDelegate` | B | P1 骨架 | P1 | 启动进根页，无崩溃，窗口 opaque | 冷启动 20 次无闪退 |
| 2 | URL Scheme 路由 | `KMAppDelegate.m:96-138` | `App/LMRouter` | B | 新 scheme `lmone` | P1 | `lmone://alarm`/`autotest` 正确分派 | 用 `uiopen` 逐路由验证 |
| 3 | Tab 导航与迷你条 | `KMRootTabController.m:109-127,164-175` | `UI/Screens/LMRootTabController` | B | P4 主题/组件 | P4 | 4 Tab 切换、迷你条常驻、点击弹播放页 | 连续切 Tab 200 次无泄漏 |
| 4 | 播放页 modal 呈现 | `KMRootTabController.m:210-224` | `UI/Screens/LMNowPlayingVC` | C | P3 播放器 | P4 | 从任意 Tab 唤起/关闭，返回原上下文 | 反复开关 50 次 |
| 5 | eapi 加密 | `KMDirectCrypto.m:48-99` | `Crypto/LMCrypto` | A | — | P1 | 与旧实现同输入同密文（单测向量） | 真机登录成功 |
| 6 | eapi 传输管线 | `KMAPIClient.m:245-417` | `Network/LMNetworkClient` + `Providers/NetEase` | B | LNK 封装 | P2 | 请求成功、状态码/业务码正确、无明文降级 | 真机拉歌单/搜索 |
| 7 | 会话持久化 | `KMSessionStore.m:40-118` | `Storage/LMSessionStore` | B | 存储隔离 | P1 | 0600 落盘、重启保持登录 | 杀进程重启仍登录 |
| 8 | 301 过期识别 | `KMAPIClient.m:386-391`；`KMSessionStore.m:275-313` | `Storage/LMSessionStore` + `LMNetEaseAuth` | B | 会话 | P2 | 过期后 UI 标红引导重登 | 构造 301 响应验证 |
| 9 | 二维码登录 | `KMQRCodeGenerator.m`；`KMQRLoginVC.m`；`KMAPIClient.m:459-535` | `Crypto`(A) + `UI/Screens/LMQRLoginVC`(C) | A+C | 二维码编码 + 轮询 | P2(逻辑)/P4(UI) | 扫码 803 成功入态 | 真机扫码全流程 |
| 10 | 我的歌单/分页 | `KMAPIClient.m:558-730` | `Providers/NetEase` + `Library/LMLibraryService` | B | 传输 | P2 | 分页正确、缓存命中 | 断网看缓存 |
| 11 | 歌单曲目 | `KMAPIClient.m:748-1066` | 同上 | B | 传输 | P2 | 曲目解析正确（v3/legacy/cloud） | 真机打开多歌单 |
| 12 | 每日推荐 | `KMPlaylistsVC.m:openDaily`；API | `Library/LMLibraryService` | B | 播放器 | P2 | 返回当日列表并可播 | 真机验证 |
| 13 | 私人 FM | `KMAPIClient.m:1195-1226`；`KMPlayerManager.m:529-601` | `Library` + `Media/LMPlaybackCoordinator` | B | 播放器 | P3 | FM 连播、垃圾桶跳过、补量 | 连续 FM 30 首 |
| 14 | 心动模式 | `KMAPIClient.m` intelligence | `Providers/NetEase` | B | 传输 | P2 | 种子曲目生成列表 | 真机验证 |
| 15 | 云盘分页 | `KMAPIClient.m:654-730` | `Providers/NetEase` | B | 传输 | P2 | 100/页增量、磁盘秒开 | 真机滚动分页 |
| 16 | 歌手热歌/专辑 | `KMAPIClient.m` | `Providers/NetEase` | B | 传输 | P2 | 正确跳转并播放 | 真机验证 |
| 17 | 搜索 4 类分页 | `KMAPIClient.m:1230-1306`；`KMSearchVC.m` | `Library/LMLibraryService` + `UI/Search` | B | 传输 | P2/P4 | 4 类结果、分页、陈旧响应保护 | 快速改词验证无错乱 |
| 18 | 喜欢/取消喜欢 | `KMAPIClient.m:181-208,1070-1226` | `Library` + `LMNetEaseProvider` | B | 会话 | P2 | 心形状态同步、跨页一致 | 真机点 20 首 |
| 19 | 歌词解析（LRC/yrc/译文） | `KMLyricParser.m:18-198` | `Library/LMLyricService` + `Models/LMLyricLine` | A | — | P2 | 解析结果与旧实现一致（单测） | 多格式歌词样本 |
| 20 | 歌词索引（O(logN)） | `KMLyricIndex.m:93-147` | `Library/LMLyricIndex` | A | — | P2 | 二分命中当前行 | 长歌词滚动 |
| 21 | 封面双级缓存 | `KMImageLoader.m:5-8,143-172` | `UI` 服务 or `Media/LMImageLoader` | B | 传输可选 | P2 | 8MB/240 + 6 LRU，滚动不闪白 | 快速滚动 2000 行 |
| 22 | 双播放器/预载/转正 | `KMPlayerManager.m:36-38,816-892,1382-1417` | `Media/LMMediaEngine` + `LMPlaybackCoordinator` | B | P3 媒体代理 | P3 | 预载切歌 Ready、`<12ms` 主线程 | 连续切歌 100 次 |
| 23 | 队列持久化/恢复 | `KMPlayerManager.m:365-506` | `Media/LMPlaybackCoordinator` | B | 存储 | P3 | 冷启动恢复队列与索引/模式 | 杀进程重启恢复 |
| 24 | 播放失败重试/降级 | `KMPlayerManager.m:997-1097` | `Media/LMPlaybackCoordinator` | B | — | P3 | 2 次重试→3 连败暂停+Toast，单曲循环降级 | 构造失败音源 |
| 25 | 本地音乐扫描 | `KMLocalMusicService.m:41-105` | `Library/LMLocalMusicService` | B | 权限 | P3 | 扫描出曲目、缓存命中 | 真机有本地歌 |
| 26 | 本地三层歌词 | `KMLocalMusicService.m:236-606` | `Library/LMLocalMusicService` | B | 歌词解析 | P3 | 外挂/内嵌/在线三级命中 | 三种场景各测 |
| 27 | 媒体代理（回环 HTTPS→本地 HTTP） | PoC `poc/LocalAudioProxyPoC/KMLocalAudioProxy*` | `Media/LMAudioProxy*` | B（移植 PoC） | LNK media stream | P3 | Range 逐字节、双流、取消、RSS | 见 03 的 B3 证据 |
| 28 | Now Playing 写入 | `KMPlayerManager.m:1513-1545` | `Media/LMNowPlayingCenter` | B | 播放器 | P3 | 锁屏信息/封面正确 | 锁屏查看 |
| 29 | 远程控制/耳机/中断 | `KMPlayerManager.m:125,251-300,1768-1786` | `Media/LMNowPlayingCenter` | B | 播放器 | P3 | 耳机拔停、来电恢复、控制键生效 | 真机插拔/来电 |
| 30 | 睡眠定时 | `KMPlayerManager.m:1222-1281` | `Media/LMPlaybackCoordinator` | B | 播放器 | P3 | 倒计时/播完停/取消三态正确 | 3 分钟倒计时 |
| 31 | pyncmd 源 | `KMUnblockService.m:346-376` | `Providers/Unblock/LMSourcePyNcmd` | B/E | 端点探活 | P5 | 命中即返回可播 URL | 真机灰歌 |
| 32 | 酷我源 | `KMUnblockService.m:378-464` | `Providers/Unblock/LMSourceKuwo` | B/E | 端点探活 | P5 | 匹配+过滤占位 | 真机灰歌 |
| 33 | 酷狗源（含明文 http 修正） | `KMUnblockService.m:466-542` | `Providers/Unblock/LMSourceKugou` | B/E | 端点探活+https | P5 | 命中可播，且不依赖明文 | 真机灰歌 |
| 34 | 解锁并发仲裁（8s/3并发/匹配） | `KMUnblockService.m:262-543` | `Providers/Unblock/LMUnblockAggregator` | B | 三源 | P5 | 8s 超时、首胜、格式拒绝 | 断网/超时验证 |
| 35 | 闹钟调度 | `KMAlarmManager.m:191-289` | `Alarm/LMAlarmManager` | B | — | P5 | 每日重复、下次触发正确 | 设 1 分钟后响 |
| 36 | 闹钟 12s/4 次重试 | `KMAlarmManager.m:390-451` | `Alarm/LMAlarmManager` | B | 播放器 | P5 | 12s 内 4 次，超时进降级 | 断网触发 |
| 37 | 闹钟四级降级 | `KMAlarmManager.m:467-591` | `Alarm/LMAlarmManager` | B | 本地库+铃声 | P5 | 每日→本地→扫描→铃声 | 逐级构造 |
| 38 | SpringBoard 钩子 | `tweak/KumoneAlarmHook.m:7,69-125` | `tweak/LumoneAlarmHook` | C/E | 独立标识 | P5 | 熄屏亮屏解锁拉起 | 熄屏真机闹钟 |
| 39 | 诊断日志 | `KMDiagnostics.m` | `Foundation/LMDiagnostics` | A | 路径改名 | P1 | 落盘/flush/RSS 正常 | 取日志验证 |
| 40 | 自测驱动 | `KMM3Autotest.m`；`autotest.sh` | `Debug/LMAutotest`+`LMTestSuite` | C | 新 UI | P6 | 每阶段套件 `failures=0` | 真机跑全套 |
| 41 | 构建/签名/打包 | `Makefile`；`build.sh`；`deb_pack.sh` | 新 `scripts/*` | B | 新标识 | P1 | 产出 deb/ipa、SHA-1、gzip | 安装到真机 |
| 42 | verify 门禁 | `verify.sh:11-15`（仅 2 处硬失败） | 新 `verify.sh` | B（硬化） | 构建 | P6 | 签名/符号/资源/路径全部硬断言 | CI/本地跑 |
| 43 | 安装/卸载/共存 | `postinst`/`postrm`；`deploy.sh:24-30` | 新 layout/脚本 | B | 独立路径 | P6 | 与 Kumone 共存、互不覆盖 | 同机双装 |

> 共 43 行映射，覆盖 `01` 的 14 个功能域与 68 个用户可感知功能点（部分行合并了同类功能）。

---

## 2. 绝对不能遗漏的功能（红线清单）

以下功能一旦漏迁，用户会立刻感知为「退步」。逐项必须在对应阶段验收：

1. **零卡顿切歌**：双播放器预载 + 转正（`KMPlayerManager.m:816-892,1382-1417`）。
2. **冷启动恢复队列**：`last_queue.json`（`:365-506`）。
3. **睡眠定时**的两种模式（`：1222-1281`）。
4. **锁屏 Now Playing + 远程控制 + 耳机拔出暂停 + 来电中断恢复**（`:251-300,1513-1545,1768-1786`）。
5. **熄屏 RTC 音乐闹钟**的四级降级与 SpringBoard 钩子（`KMAlarmManager.m:467-591`；`KumoneAlarmHook.m`）。
6. **灰色歌曲解锁**三源并发（`KMUnblockService.m:262-543`）。
7. **本地音乐 + 三层歌词**（`KMLocalMusicService.m`）。
8. **二维码登录**（`KMQRCodeGenerator` + `KMQRLoginVC`）。
9. **封面/歌词在弱网下的占位与重试**（`KMImageLoader.m`、`KMTableViewController.m` 空态）。
10. **播放失败自动重试与降级**（`KMPlayerManager.m:997-1097`）。

---

## 3. 迁移期兼容性风险（按阶段）

| 阶段 | 风险 | 影响 | 缓解 |
| :-- | :-- | :-- | :-- |
| P1 | 存储路径改名不彻底，误读 Kumone 数据 | 两 App 串数据 | `LMStoragePaths` 唯一来源；启动断言路径含 `lumone` |
| P1 | LNK 多实例（控制/媒体）共享 curl 全局态 | 崩溃/握手失败 | 先验证 LNK 支持两实例；否则单实例串行化 |
| P2 | eapi 加密常量漂移 | 登录/接口全挂 | 加密向量单测；灰度对比旧实现 |
| P2 | 会话 cookie 重复名覆盖 | 登录态丢失 | 新增多值 `setCookieHeaders` 吸收 |
| P2 | 无明文降级后，旧 TLS 服务器不可达 | 部分接口失败 | 系统优先+LNK 兜底；监控失败率 |
| P3 | 播放器拆分导致预载/转正不一致 | 切歌卡顿/黑屏 | 以旧实现为对照，逐场景回归 |
| P3 | 媒体代理端口/生命周期异常 | 无法播放 | 启动即绑定、失败回退直连、明确错误 |
| P3 | 代理下双流并发调度饥饿 | 预载饿死 | 沿用 B2 公平调度（见 03） |
| P4 | 新 UI 在小屏溢出/可读性差 | 体验退化 | 05 的尺寸/对比度规范 + 逐页真机走查 |
| P5 | 音源端点失效 | 灰歌不可播 | 提前探活，按 E 类处理，多源冗余 |
| P5 | 闹钟钩子私有 API 变更/失效 | 熄屏闹钟不响 | 保留标准本地通知兜底；真机熄屏验证 |
| P6 | verify 仍为 print-only | 缺陷漏出 | 全部门禁硬断言（见 07） |
| P6 | 双 App 安装路径/插件标识冲突 | 互相覆盖 | 独立 bundle/scheme/数据区/插件名/临时文件 |

---

## 4. 迁移顺序建议（依赖驱动）

```
P1 地基 ──► P2 控制面 ──► P3 播放与媒体 ──► P4 新UI
   │            │              │
   └────────────┴──────────────┴──► P5 音源与闹钟（P3 之后可并行）
                                        │
                                        └──► P6 测试与发布（收尾）
```

- P1 必须在最前（一切依赖路径/加密/会话/诊断）。
- P2 与 P3 可部分并行，但 P3 的「播放列表」需要 P2 的曲目数据，故 P2 先完成传输与曲库。
- P4 依赖 P2/P3 的服务接口稳定；建议接口先冻结再动 UI。
- P5 的音源依赖 P2 的 `LMTrack`/匹配，闹钟依赖 P3 的播放器；可在 P3 后并行。
- P6 贯穿各阶段（每阶段都有自测），最终收口。
