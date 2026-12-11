# 07 · Lumone 分阶段开发计划（含工程/发布/共存设计）

> 阶段：Phase 0（只读规划，不含任何实现）
> 目的：把 `06` 的迁移矩阵落成可执行阶段、可验收门禁，并给出工程、发布、共存与回滚方案。
> 术语与阶段编号与 `06` 一致：**P1 地基 / P2 控制面 / P3 播放与媒体 / P4 新 UI / P5 音源与闹钟 / P6 测试与发布**。

---

## 0. 阶段总表

| 阶段 | 目标 | 关键产出 | 出口门禁（必须全绿） |
| :-- | :-- | :-- | :-- |
| P1 | 工程可编译、可安装、存储隔离、底座就位 | `lumone-ios6/` 可 build 出 deb 并装到真机；`LMCrypto`/`LMSessionStore`/`LMDiagnostics`/`LMStoragePaths`/模型 就绪 | 真机安装启动；路径断言含 `lumone`；加密向量单测通过；与 Kumone 同机共存不冲突 |
| P2 | 控制面打通（登录/曲库/搜索/歌词） | eapi 全链、二维码登录、歌单/搜索/每日/FM 数据、歌词解析/索引、封面缓存 | 真机登录成功；歌单/搜索/云盘分页正确；301 过期引导；歌词样本全通过 |
| P3 | 播放与媒体面（含回环代理） | `LMMediaEngine`+`LMPlaybackCoordinator`+`LMAudioProxy`+`LMLocalMusicService`+`LMNowPlayingCenter`+睡眠定时 | 真机切歌 `<12ms`；预载切歌；队列恢复；代理 Range 逐字节；双流/取消/RSS；锁屏/耳机/中断 |
| P4 | 全新 UI 落地 | `LMTheme` + 组件 + 10 页面 | 逐页真机走查通过（05 的尺寸/对比度/性能规范）；无溢出/无闪白；RSS ≤55MB |
| P5 | 音源解锁 + 闹钟 | 三源 `LMResourceSource` + `LMUnblockAggregator` + `LMAlarmManager` + `LumoneAlarmHook` | 灰歌可播；闹钟四降级；熄屏真机响铃 |
| P6 | 测试收口 + 发布共存 | `LMAutotest`/`LMTestSuite`、硬化 `verify.sh`、正式包、回滚 | 全套 `failures=0`；verify 全硬断言；双 App 共存；回滚演练成功 |

---

## 1. P1 · 地基与骨架

**目标**：可编译、可安装、可回滚的最小工程；所有「路径/加密/会话/诊断/模型」就位。

| 任务 | 说明 | 依赖 |
| :-- | :-- | :-- |
| P1-T1 建工程 | 独立 Theos 工程 `lumone-ios6/`，复制 `Makefile` 骨架并改 `APPLICATION_NAME=LumoneIOS6`、框架清单、`ENABLE_AUTOTEST` 开关 | — |
| P1-T2 存储隔离 | `LMStoragePaths` 集中所有路径；沙盒 + `/var/mobile/LegacyApps/Lumone` 数据分区 | — |
| P1-T3 搬底层 | `LMCrypto`(A)、`LMDiagnostics`(A,改路径)、`LMSessionStore`(B) | T2 |
| P1-T4 模型 | `LMTrack`(B,加 provider/globalKey)、`LMPlaylist/LMArtist/LMAlbum/LMLyricLine`(A)、新增 `LMPlaybackResource` | T2 |
| P1-T5 LNK 封装 | `LMNetworkClient` 薄封装 LNK；注入 `ca-bundle.crt`；验证控制/媒体双实例可行性 | LNK |
| P1-T6 构建脚本 | `build.sh`/`deb_pack.sh`/`deploy.sh` 改标识/路径；`/tmp/lumone.deb` | T1 |
| P1-T7 骨架 UI | 空 `LMRootTabController` + 空白页，验证启动与共用窗口层级 | T1 |

**出口验收（真机）**：装 `com.lumone.ios6` 到 4s；与 `com.kumone.ios6` 并存；启动进空壳页；`launch` 后 `find /var/mobile/LegacyApps/Lumone` 有目录；`LMCrypto` 与旧实现同输入同密文；杀进程重启不崩。

---

## 2. P2 · 控制面与曲库

**目标**：把 eapi 与曲库数据打通（先无花哨 UI，用简单列表验证）。

| 任务 | 说明 |
| :-- | :-- |
| P2-T1 eapi 管线 | `Providers/NetEase` 实现请求组包（复用 `KMAPIClient.m:245-417` 逻辑），**删除明文降级**，POST 补 `Expect:` |
| P2-T2 会话/登录 | `LMNetEaseAuth` 二维码创建/轮询/803 入态；`LMSessionStore` 多值 Set-Cookie |
| P2-T3 曲库 API | 歌单/歌单曲目/每日/FM/心动/云盘/歌手/专辑/搜索/喜欢 |
| P2-T4 磁盘缓存 | `LMDiskCache` 实现歌单/云盘 TTL 缓存 |
| P2-T5 歌词 | `LMLyricParser`(A)+`LMLyricIndex`(A)+`LMLyricService` 三层 |
| P2-T6 封面 | `LMImageLoader`(B) 双级缓存 |

**出口验收**：真机扫码登录成功；`killall` 后仍登录；歌单/搜索/云盘分页正确；构造 301 触发过期引导；歌词多格式样本解析与旧实现一致；快速滚动封面不闪白。

**注**：P2 不要求完整 UI，可用 `LMAutotest` 或临时列表页验证 API。

---

## 3. P3 · 播放与媒体面

**目标**：复刻 Kumone 的播放体验，并接入方案 D（回环代理 + LNK 真流式）。

| 任务 | 说明 | 依据 |
| :-- | :-- | :-- |
| P3-T1 媒体引擎 | `LMMediaEngine`：主/预载双 `AVPlayer`、代际守卫、串行拆卸 | `KMPlayerManager.m:36-38,327-345,816-892,1382-1417` |
| P3-T2 协调器 | `LMPlaybackCoordinator`：队列/模式/预载/失败重试/队列恢复 | `KMPlayerManager.m:365-506,997-1097` |
| P3-T3 媒体代理 | 移植 PoC `KMLocalAudioProxy*`→`LMAudioProxy*`；token 生命周期绑定播放会话 | `poc/LocalAudioProxyPoC/KMLocalAudioProxy*` |
| P3-T4 双客户端 | 控制面 LNK 与媒体面 LNK 分离（最多 2 实例） | `LMNetworkClient` |
| P3-T5 本地音乐 | `LMLocalMusicService` 扫描/缓存/三层歌词（换 `LumoneLyrics` 目录） | `KMLocalMusicService.m` |
| P3-T6 NowPlaying/中断 | `LMNowPlayingCenter`：写入、远程控制、耳机、来电中断 | `KMPlayerManager.m:251-300,1513-1545,1768-1786` |
| P3-T7 睡眠定时 | 倒计时/播完停/取消 | `KMPlayerManager.m:1222-1281` |

**出口验收（真机，硬指标）**：
- 连续切歌 100 次，主线程单次 `<12ms`，无黑屏/卡死；
- 预载命中切歌 `Ready` 快速（参考 Kumone `~227ms`，以实测为准）；
- 杀进程重启恢复队列/索引/模式；
- 媒体代理：Range 逐字节一致、M4A 尾部、双流并发、下游关闭取消上游、`active connections=0`；
- 10 分钟长稳 RSS 无单调增长（<55MB）；
- 锁屏信息/封面正确；耳机拔出暂停；来电中断后恢复。
- **声学输出确认** 与 **真实 Wi-Fi 断开/恢复** 在本阶段真机人工补做（B3 遗留，见 03/08）。

---

## 4. P4 · 全新 UI

**目标**：按 `05` 的设计落地 10 个页面。

| 任务 | 说明 |
| :-- | :-- |
| P4-T1 `LMTheme` | 颜色/字体/尺寸 token 集中（深色） |
| P4-T2 组件 | `LMTableView/LMTrackRow/LMPlaylistRow/LMSegmented/LMProgressSlider/LMMiniPlayerBar/LMLyricView/LMToast/LMIconFactory` |
| P4-T3 导航 | 4 Tab + 导航栏 + 迷你条 + 全屏播放 modal |
| P4-T4 页面 | 发现/搜索/歌单详情/正在播放/歌词/队列/本地/音源管理/设置/闹钟 |
| P4-T5 走查 | 按 05 的性能与可读性规范逐页真机检查 |

**出口验收**：10 页均可进可退、无溢出、对比度达标（05 §9）、滚动 60fps 观感（4s 上允许 30fps 稳定）、无 `layer.cornerRadius/shadow` 出现在滚动路径（verify 源码扫描硬断言）。

---

## 5. P5 · 音源与闹钟

| 任务 | 说明 |
| :-- | :-- |
| P5-T1 源探活 | 对 pyncmd/酷我/酷狗端点逐个联网验证，产出存活表（E 类结论） |
| P5-T2 三源实现 | `LMSourcePyNcmd/LMSourceKuwo/LMSourceKugou` 实现 `LMResourceSource`；酷狗改 https |
| P5-T3 仲裁器 | `LMUnblockAggregator` 8s/3 并发/匹配/格式拒绝/占位过滤 |
| P5-T4 闹钟 | `LMAlarmManager` 调度+12s/4 次+四级降级 |
| P5-T5 钩子 | `LumoneAlarmHook` 独立标识（bundle 门 `com.lumone.ios6`），亮屏解锁拉起 `lmone://alarm`；若方案不可行，保留标准本地通知兜底 |

**出口验收**：灰歌在至少 1 个存活源可播；断网触发闹钟走完四级降级；熄屏真机到点亮屏响铃。

---

## 6. P6 · 测试收口与发布

| 任务 | 说明 |
| :-- | :-- |
| P6-T1 测试体系 | `LMTestSuite` 断言框架 + 分套件（网络/播放/代理/UI/闹钟）；`lmone://autotest?suite=` 触发 |
| P6-T2 verify 硬化 | 见 §7；把所有 print-only 改为硬断言 |
| P6-T3 正式包 | Release（`ENABLE_AUTOTEST=0`）产 deb/ipa |
| P6-T4 共存验证 | 与 Kumone 同机双装、互不覆盖 |
| P6-T5 回滚演练 | 见 §8 |

**出口验收**：全套件 `failures=0`；`verify.sh` 全部硬断言通过；双 App 共存；回滚成功。

---

## 7. 工程、发布与共存设计（Task 7 落地方案）

### 7.1 身份与命名（与 Kumone 完全隔离）

| 项 | Kumone（现有） | Lumone（新，建议） |
| :-- | :-- | :-- |
| Debian 包名 | `com.kumone.ios6` | `com.lumone.ios6` |
| Bundle ID | `com.kumone.ios6` | `com.lumone.ios6` |
| 可执行/App 名 | `KumoneIOS6` / `KumoneIOS6.app` | `LumoneIOS6` / `LumoneIOS6.app` |
| 显示名 | `Kumone` | `Lumone` |
| URL Scheme | `kumone` | `lmone` |
| Tweak 名 | `KumoneAlarmHook.dylib` | `LumoneAlarmHook.dylib` |
| Tweak bundle 门 | `com.kumone.ios6` | `com.lumone.ios6` |
| 日志 | `/var/mobile/kumone_m2.log` | `/var/mobile/lumone_m2.log` |
| 钩子日志 | `/var/mobile/kumone_alarm_hook.log` | `/var/mobile/lumone_alarm_hook.log` |
| 默认值前缀 | `kumone.*` | `lumone.*` |
| 通知 flag | `kumone_alarm` | `lumone_alarm` |
| 外挂歌词目录 | `/var/mobile/Media/KumoneLyrics` | `/var/mobile/Media/LumoneLyrics` |
| 部署临时文件 | `/tmp/kumone.deb` | `/tmp/lumone.deb` |
| GCD 队列标签 | `com.kumone.ios6.*` | `com.lumone.ios6.*` |
| NSError 域 | `com.kumone.ios6.*` | `com.lumone.ios6.*` |

> 全部集中到 `LMDefines.h` / `LMStoragePaths` / `Info.plist` / `control`；禁止散落。verify 需断言「源码中不出现 `kumone` 字符串」。

### 7.2 存储隔离

- 沙盒：`Library/Application Support/lumone/session.json`(0600)、`Library/Caches/lumone/*`、`Library/Logs/lumone.log`。
- 数据分区安装：`/var/mobile/LegacyApps/Lumone.app` + 符号链接到 `/Applications/LumoneIOS6.app`（沿用 `AGENT.md` §12.2 做法，避免根分区空间紧张）。
- **不写**任何 Kumone 目录；卸载 Lumone 不删 Kumone 数据，反之亦然。

### 7.3 构建与打包

- 默认 `FINALPACKAGE=1 ENABLE_AUTOTEST=0`；测试构建 `ENABLE_AUTOTEST=1`。
- `TARGET := iphone:clang:6.1:6.0`，`ARCHS := armv7`，`-Hsha1 -S`，gzip，`deb_pack.sh` 修 DrvFS 权限。
- 产物：`packages/com.lumone.ios6_<ver>_iphoneos-arm.deb` 与 `LumoneIOS6.ipa`。
- tweak 先编、`ldid -Hsha1 -S` 签名，`-Werror` 零警告。

### 7.4 安装 / 升级 / 卸载

- `postinst`：`uicache`（`mobile` 身份，回退 root）。
- `postrm`（`remove`/`purge`）：删 `lumone_m2.log`、`lumone_alarm_hook.log`；**不触碰** Kumone 日志。
- `prerm`：停止正在播放（可选）。
- 升级：`dpkg -i` 覆盖安装，数据保留；schema 变更时做版本迁移（`session.json` 加 `schemaVersion`）。
- 部署脚本：`deploy.sh` 支持 `DEVICE_IP`/`DEVICE_PW`，上传 `/tmp/lumone.deb`，`dpkg -i`，`uicache`，提示 Respring 加载新 tweak。

### 7.5 日志与诊断

- `LMDiagnostics` 写 `lumone_m2.log`，256KB 截断；`flush` 供自测；RSS 用 `task_info`。
- 敏感信息脱敏：不记完整 URL query/Cookie（沿用 B3 日志脱敏做法）。

### 7.6 自动化测试

- `LMAutotest` 分套件；`lmone://autotest?suite=net|play|proxy|ui|alarm`。
- 触发同时支持 URL 与文件 `/var/mobile/lumone_autotest.trigger`（**修正 Kumone 的 `.trigge` 拼写 bug**，并让两者都可用）。
- 结果：日志 `autotest: DONE` + `summary: checks=N failures=M`；脚本 PASS 判定 = DONE 且 `failures=0`。

### 7.7 回滚策略

1. **版本回滚**：保留上一版 deb；`dpkg -i` 旧版即可；数据向前兼容（schema 只增不删字段）。
2. **功能开关**：媒体代理、音源、闹钟钩子各设编译/运行开关（`LMFeatureFlags`），出问题可关而不回滚整包。
3. **共存即回滚**：Lumone 出问题不影响 Kumone；用户可继续用 Kumone。
4. **安装失败兜底**：`postinst` 失败不阻断已装版本；`uicache` 失败仅桌面图标异常，不卸载。

---

## 8. 门禁清单（每阶段收尾必须全绿，硬断言）

| 门禁 | 断言 | 阶段 |
| :-- | :-- | :-- |
| 架构 | `otool -hv` 含 `ARM V7`；`LC_VERSION_MIN_IPHONEOS 6.0` | 全部 |
| 签名 | `ldid -h` 为 `sha1`；非 `-S` 或 SHA-256 视为失败 | 全部 |
| 禁用符号 | `NSURLSession`/`MPRemoteCommandCenter`/`UIVisualEffectView`/`NSLayoutConstraint`/`CIQRCodeGenerator`/`UIAlertController` 全 0 | 全部 |
| 静态 UI 红线 | 源码不出现 `layer.cornerRadius`/`shadowOpacity`/`masksToBounds` 于滚动路径 | P4 起 |
| 标识隔离 | 源码/产物不出现 `kumone` 字符串；路径含 `lumone` | P1 起 |
| 测试剥离 | Release 产物无 `LMAutotest`/`LumoneAutotest` 符号 | P6 |
| 资源 | `ca-bundle.crt`、`alarm_fallback.caf`、图标齐备 | P1/P6 |
| 静态链接 | 不出现动态 `libcurl/libssl/libcrypto` 依赖 | P1 起 |
| 共存 | 同机双装、`dpkg -l` 两包都在、互不覆盖 | P6 |

> 关键改进：Kumone 的 `verify.sh` **只有「缺工具/缺 deb」两处会真失败**（`verify.sh:11-15`），其余全是打印（`:26-90`）。Lumone 必须把上表全部改为 `exit 1` 级硬断言。

---

## 9. 人力/时间粗估（相对量，非承诺）

| 阶段 | 相对工作量 | 主要不确定性 |
| :-- | :-- | :-- |
| P1 | 中 | LNK 双实例可行性 |
| P2 | 大 | eapi 常量/会话重构 |
| P3 | 最大 | 播放器拆分 + 代理移植 |
| P4 | 大 | 10 页新 UI |
| P5 | 中 | 音源存活率、钩子可用性 |
| P6 | 中 | verify 硬化、共存验证 |

> 本阶段（Phase 0）只做规划，不进入 P1。进入条件见 `09`。
