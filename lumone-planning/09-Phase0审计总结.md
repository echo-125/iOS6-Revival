# 09 · Phase 0 审计总结

> 阶段：Phase 0（只读审计与规划）
> 结论对象：`kumone-ios6/`（封版 v1.3.1）+ `LegacyNetworkKit/` + `poc/LocalAudioProxyPoC/`（均为只读）
> 交付：`lumone-planning/01`–`09` 共 9 份文档。**本阶段未创建 Lumone 工程、未复制旧源码、未写 UI 代码、未修改任何旧项目。**
> 纪律核对：`git status --short` 仅有既有未跟踪项（`kumone-ios6/Kumone-LocalAudioProxy-Feasibility.md`、`poc/`）与新增 `lumone-planning/`；`git diff --stat` 为空——**Kumone/LNK/PoC 零改动**。

---

## 1. 审计覆盖率

| 范围 | 文件数 | 覆盖 | 方式 |
| :-- | :-- | :-- | :-- |
| `kumone-ios6/Sources/**` 文本源码 | 67 | 100% | 逐文件通读（含 `.h`/`.m`），逐方法定位行号 |
| `kumone-ios6/tweak/`、`Makefile`、`control`、`scripts/`、`layout/`、`README.md` | 15 | 100% | 通读，逐条核验 |
| `kumone-ios6/Resources/` 二进制资源 | 15（12 宫格 PNG + 2 图标 + 1 铃声） | 登记 | 按类型/尺寸登记，未解码像素内容 |
| `LegacyNetworkKit/` 生产源码与头文件 | 12（5 头 + 7 源/内部） | 100% | 通读关键实现 |
| `poc/LocalAudioProxyPoC/LegacyNetworkKitExperimental/` | 13 | 100% | 与正式版逐差异对照 |
| `poc/LocalAudioProxyPoC/` 设计/结果文档 | 10（PLAN/RESULTS/B1–B3 共 10 篇） | 100% | 通读 |
| `poc/LocalAudioProxyPoC/` 源码（代理/探针） | 8 | 100% | 通读 |
| `poc/LocalAudioProxyPoC/evidence/*.log` | 4（含 crash 前后对比） | 关键行核对 | 按 suite 汇总，抽查逐字节/取消/RSS 关键行 |
| `Kumone-LocalAudioProxy-Feasibility.md` | 1（392 行） | 通读 | — |

**未覆盖/局限（如实声明）**：
1. 本轮**未重新编译、未上真机**；所有「真机可用」均来自既有记录（README、`KMM3Autotest` 用例、PoC evidence 日志），非本轮复测。
2. 二进制资源只登记不解码；音频/图片内容质量未评估。
3. PoC 证据日志按关键行核对，未逐行解析全部 288 行。
4. `KMM3Autotest.m`（约 117KB）覆盖到方法级与结构，未逐条用例展开。

---

## 2. 已确认功能数量

| 口径 | 数量 | 说明 |
| :-- | :-- | :-- |
| 功能域 | 14 | 见 `01` 的 14 章 |
| 细粒度功能点 | **76** | 见 `01` §15 分域计数 |
| 用户可感知功能 | **68** | 去掉「构建/发布/自测/诊断」等工程性条目后 |
| 源码确认的功能 | 76/76 | 均有 `文件:行号` 证据 |
| 其中有真机记录佐证的 | 约 60 | README + 自测记录 + PoC 证据 |

**必须诚实标注的边界**：这 76 项中，**「功能存在」由源码确认**；**「功能在真机可用」依赖历史记录**（本轮未复测）。凡 PoC 声明的能力，已在 `03` §14 按「真机验证 / 仅源码确认 / 未验证」三分。

---

## 3. 代码资产分类统计

（详见 `02-源码资产复用矩阵.md`）

| 级别 | 数量 | 占比 | 代表资产 |
| :-- | :-- | :-- | :-- |
| **A 直接迁移** | 16 | 39% | `KMDirectCrypto`、`KMQRCodeGenerator`、`KMLyricParser`、`KMLyricIndex`、`KMDiagnostics`、`KMPlaylist/KMArtist/KMAlbum/KMLyricLine`、`KMQueueVC`、`KMMiniPlayerBar`、`KMTrackCell`、`KMToast`、`KMTableViewController`、`alarm_fallback.caf`、`LegacyNetworkKit` |
| **B 保留核心·重设接口** | 16 | 39% | `KMAPIClient`、`KMSessionStore`、`KMUnblockService`、`KMPlayerManager`、`KMAlarmManager`、`KMLocalMusicService`、`KMImageLoader`、`KMTrack`、4 个列表/设置页、构建脚本 |
| **C 需重写** | 7 | 17% | `KMNowPlayingVC`、`KMQRLoginVC`、`KMUITheme`、`KMM3Autotest`、`KumoneAlarmHook.m`、`autotest.sh`、图标/宫格资源 |
| **D 可淘汰** | 0 | 0% | 未发现确定可整体丢弃者（最接近的旧 UI/图标归入 C，因被新设计取代而非废弃） |
| **E 待验证** | 2 | 5% | 三个解锁音源端点存活率、`KumoneAlarmHook.plist`（是否保留取决于闹钟方案） |
| **合计** | **41** | 100% | 覆盖源码/工程/资源/LNK |

**核心判断**：Kumone 的**底层质量足以原样带走**（A 39%）；迁移主体是 B（搬逻辑换外壳）；真正要重写的是 C（新 UI 与新标识强绑定）。**不为架构整洁重写稳定底层**。

---

## 4. 核心架构建议（详见 `04`）

一句话：**分层 + 协议化 Provider + 统一播放资源模型 + 双通道网络 + 独立媒体代理 + 独立存储/测试。**

1. **分层**：`UI → 业务门面（Library/Playback/Alarm）→ Providers/Media → Network/Crypto/Storage → Foundation`，依赖只能向下。
2. **统一歌曲模型**：`LMTrack` 增 `provider + globalKey`（`"<provider>:<id>"`），支撑多平台。
3. **新增 `LMPlaybackResource`**（Kumone 缺失的关键层）：把「一首歌的多个可播候选（官方/酷我/酷狗）、音质、过期、是否需代理、强制头」对象化；重解析/降级/预载都变成数组操作。
4. **Provider 与 Source 二分**：`LMMusicProvider` = 音乐平台（曲库/账号/搜索）；`LMResourceSource` = 灰歌补源（pyncmd/酷我/酷狗）。**新增平台/音源不改核心播放器**。
5. **双通道网络**：`LMNetworkClient(control)` 走正式 LNK 整包能力；`LMNetworkClient(media)` 走实验版媒体流。**禁止明文降级**，凭证 https-only。
6. **媒体面方案 D**：`AVPlayer → http://127.0.0.1:PORT/audio/TOKEN → LMAudioProxy → LNK 媒体流 → HTTPS CDN`。
7. **存储隔离**：`LMStoragePaths` 唯一来源；沙盒 `lumone/*` + `/var/mobile/LegacyApps/Lumone` 数据分区；与 Kumone 完全不同的 bundle/scheme/日志/默认值/插件标识。
8. **测试独立**：`Debug/LMTestSuite` + `LMAutotest`，分套件、URL 触发、Release 剥离、verify 硬断言。

> 与「不重写底层」一致：`LMCrypto`(A)、`LMQRCodeGenerator`(A)、`LMLyricParser/Index`(A)、`LMDiagnostics`(A)、LNK 底层（封装不改）均保留。

---

## 5. 迁移风险（详见 `08`）

**P0（阻断，必须清除）**：
- R01 到网易云的真实 TLS 未验证（现有证据只到 samplelib/badssl）。
- R02 实验版 LNK 与正式版分叉，合并回归风险高。
- R03 签名 URL 过期无重解析（真实 CDN 会 403）。
- R04 Wi-Fi 断开/恢复未验证。
- R05 声学输出未验证（只有播放头代理）。
- R06 多 LNKClient 实例未验证。
- R07 eapi 常量/会话 cookie 重复名覆盖。
- R08 移除明文降级后旧源可能不可达。

**P1（重要）**：播放器拆分回归、代理持锁阻塞 send、Range 脏输入、CA bundle 无更新通道、闹钟依赖私有 API、音源存活未知、verify 几乎 print-only、存储/标识混用、双 App 共存、新 UI 小屏性能。

**P2（监控）**：M4A 尾先未确立、2MB 预算未压测、无 HEAD/Keep-Alive、证据不入库、单设备单网络、无正式测试框架、连接阶段取消时延未测。

**安全专项**：禁止明文带凭证；代理仅回环；日志脱敏；Release 剥测试符号。

---

## 6. 尚未解决的问题

1. NetEase 真实 TLS/证书链未实测。
2. 实验版 LNK 合并策略未定。
3. 签名 URL 过期重解析未实现。
4. Wi-Fi 断开/恢复、声学输出未验证。
5. 多 LNKClient 实例未验证。
6. 2MB 全局预算/高并发未压测。
7. CA bundle 无更新通道。
8. 三个音源端点存活未探活。
9. **设计待人工确认**：Lumen Amber 强调色、4 Tab 结构、闹钟方案（SpringBoard 钩子 vs 标准通知兜底）。
10. 证据归档策略（PoC evidence 被 `.gitignore` 排除）。

---

## 7. 是否具备进入 Phase 1 的条件

**结论：具备进入 Phase 1 的条件（有条件）。**

**理由**：
- Phase 1（P1 地基）的范围是「工程骨架 + 存储隔离 + 加密/会话/诊断/模型 + LNK 封装」，**不依赖** R01（NetEase TLS）、R03（重解析）、R04/R05（断网/声学）这些 P2/P3 才验收的 P0 项。
- P1 自身需要解决的 P0 是 R02（媒体分支合并 spike）与 R06（双实例），它们**应在 P1 内并行完成**，作为进入 P3 的前置。
- 架构方向（方案 D）已在 B3 真机通过（主套件 60/0、长稳 6/0），无需在 P1 重新证明链路可行性。

**前置条件（建议在启动 P1 前由人工确认）**：
1. 批准 `04` 的分层与命名（`com.lumone.ios6` / `lmone` / `lumone-ios6/`）。
2. 批准 `05` 的视觉方向（强调色、Tab 结构）。
3. 确认「先做 P1 骨架、媒体分支 spike 并行」的排期，而非等所有 P0 清完再动。
4. 明确证据归档与测试框架投入（R22/R24）。

**不允许直接进入的情形**：若要求「P1 结束即宣称现代 HTTPS 已接入」——不行，R01/R02 未清前不能宣称。

---

## 8. 交付物清单

| 文档 | 内容 |
| :-- | :-- |
| `01-Kumone功能全量清单.md` | 14 功能域、76 功能点，每项含说明/入口/实现/依赖/数据结构/API/状态/问题/影响 |
| `02-源码资产复用矩阵.md` | 41 项 A/B/C/D/E 分类 + 证据 + 迁移方式 + 统计 |
| `03-HTTPS与媒体代理集成审计.md` | 正式/实验/PoC 对比、TLS/CA/重定向/Range/背压/取消/并发/token/断网/RSS/端口、证据三分、集成建议 |
| `04-Lumone目标架构设计.md` | 目录树、分层依赖、模型/Provider/网络/媒体/存储/线程、目录与依赖图 |
| `05-Lumone产品与UI设计方案.md` | 深色设计规范、信息架构、跳转、导航、控件、10 页规格、性能约束、难度 |
| `06-Kumone到Lumone功能迁移矩阵.md` | 43 行映射、必迁红线、兼容风险、顺序 |
| `07-Lumone分阶段开发计划.md` | P1–P6 任务/门禁、工程/发布/共存设计、回滚、硬门禁清单 |
| `08-风险与待验证事项.md` | P0/P1/P2 风险、安全专项、进度风险、未决清单 |
| `09-Phase0审计总结.md` | 本文件：覆盖率/功能数/资产统计/架构建议/风险/未决/Phase1 条件 |

---

## 9. 下一步（等待人工审核，不自动开始）

- 本阶段完成，**停止**。
- 请人工审阅 9 份文档，重点确认：
  1. `04` 架构是否采纳（尤其 `LMPlaybackResource`、Provider/Source 二分）。
  2. `05` 视觉方向是否认可。
  3. `07` 的阶段划分与门禁是否可接受。
  4. 是否批准启动 Phase 1（P1 地基），并同意 R02/R06 作为 P1 并行 spike。
- 未获批准前，**不创建 `lumone-ios6/`、不复制源码、不写 UI**。
