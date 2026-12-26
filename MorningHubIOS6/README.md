# MorningHubIOS6

iOS 6.1.3 / armv7 / iPhone 4s 越狱设备上的原生 Objective-C 客户端，
对接自建的 **morning-hub-server v1** 后端（地址由本机 `.mh_secrets` 提供，不入版本库）：

**多源科技早报闹钟** + **文字资讯阅读** + **云主机/Docker 实时监控** + **床头常亮副屏**，
并支持**锁屏免解锁自动播报**（launchd 定时拉起，不需解锁、不需 App 在前台）。

| 项 | 值 |
| :-- | :-- |
| 当前版本 | **1.3.0**（源码 / `control` / `Info.plist`；上一封版 tag `morninghub-ios6-v1.2.2-sealed`） |
| bundle id | `com.he2000.morninghub` |
| URL scheme | `morninghub://`（`briefing` / `news` / `alarm` / `monitor` / `bedside`） |
| 目标平台 | `iPhone4,1` / iOS 6.1.3 / armv7 / 512 MB |
| 安装位置 | `/var/mobile/LegacyApps/MorningHubIOS6.app`（数据分区）+ `/Applications` 软链 |
| 真机验收 | `p0`–`p7` + `ui` + `probe2` 共 **229 项断言，0 失败**，CrashReporter 零新增 |

### 版本历史（封版 tag）

| 版本 | 说明 | tag |
| :-- | :-- | :-- |
| 1.0.0 | 首个封版（暗黑 UI 时期） | `morninghub-ios6-v1.0.0-sealed` |
| 1.0.1 | 音频/网络契约加固 + App 图标 + 图标缓存 | `morninghub-ios6-v1.0.1-sealed` |
| 1.2.2 | v1.1 原生浅色 UI + 闹钟多点连播修复 + v1.2 全量原生化打磨 | `morninghub-ios6-v1.2.2-sealed` |
| 1.3.0 | 纯 C `quirc` 二维码导入 API Key + 全局 32pt 迷你播放条 + `MHStateView` + `UIRefreshControl` + 详情快进/字号档位 + 床头滑动调光（当前） | — |

三个可执行文件：

| 文件 | 体积 | 链接 | 作用 |
| :-- | --: | :-- | :-- |
| `MorningHubIOS6` | 3741.6 KB | UIKit + AVFoundation + LNK | App 本体 |
| `mh_sync` | 51.7 KB | 仅 Foundation | 把 `alarm.plist` 翻译成 launchd 定时配置 |
| `mh_alarmd` | 3347.8 KB | Foundation + AVFoundation + CoreMedia + LNK | 锁屏预下载 / 连播 / 离线兜底 |

---

## 目录结构

```
MorningHubIOS6/
├── src/                       App 源码（53 个文件，按职责分层）
│   ├── App/                   main.m · AppDelegate · RootViewController
│   ├── Core/                  MHConfig · MHLog · MHModels · MHAPI · MHDataStore
│   ├── Audio/                 MHAudioPlayer · MHAudioCache · MHFeedCache · MHPlaylistStore
│   ├── Alarm/                 AlarmScheduler
│   ├── UI/                    MHStyle · MHToast + 11 个 ViewController
│   └── Autotest/              MHAutotest（默认编译期剥离）
├── cli/                       锁屏播报的可执行文件源码（不依赖 src/）
│   ├── mh_sync.m              闹钟配置 → launchd 定时（纯 Foundation，51 KB）
│   └── mh_alarmd.m            预下载 / 连播 / 停止（含音频栈）
├── Resources/                 进 bundle 的资源（Info.plist、CA bundle、提示音、App 图标）
├── layout/                    deb 打包树（DEBIAN 脚本 + LaunchDaemon plist）
├── scripts/                   构建 / 装机 / 自测 / 门禁脚本
├── evidence/                  真机验收证据（报告、日志、截图；清单见 evidence/README.md）
├── packages/                  构建产物（.deb / .ipa，gitignore）
└── .theos/                    Theos 构建缓存（gitignore）
```

### 源码分层

| 目录 | 文件 | 职责 |
| :-- | :-- | :-- |
| `src/App/` | `main.m` `AppDelegate` `RootViewController` | 入口、URL scheme、4-Tab 容器 |
| `src/Core/` | `MHConfig` `MHLog` `MHModels` `MHAPI` `MHDataStore` | 配置、日志、模型、HTTP、**唯一数据源单例** |
| `src/Audio/` | `MHAudioPlayer` `MHAudioCache` `MHFeedCache` `MHPlaylistStore` | 连播引擎、两套缓存、双队列 |
| `src/Alarm/` | `AlarmScheduler` | 写 `alarm.plist`、前台闹钟 |
| `src/UI/` | `MHStyle` `MHToast` + 11 个 `*ViewController` | 色板/烘焙绘图、轻提示、各页面 |
| `src/Autotest/` | `MHAutotest`（4171 行） | 真机自测跑者，默认编译期剥离 |

**依赖关系**（实测 import 拓扑，不是理想分层）：

- `App` / `UI` / `Autotest` 在最上层，依赖下面所有层
- **`Core` 与 `Audio` 是双向依赖**：`MHDataStore` 持有播放器与两套缓存
  （`#import "MHPlaylistStore.h"` / `"MHAudioCache.h"` / `"MHFeedCache.h"`），
  而 `MHAudioCache` / `MHFeedCache` 又要用 `MHAPI` 发请求。
  这是既有设计，**拆分目录时不要试图改成单向** —— 会连带改动 800 行的 `MHDataStore`
- `Alarm` 依赖 `Core` + `Audio`
- `cli/` 下的两个可执行文件**完全不依赖** `src/`（`mh_alarmd` 只额外链 LegacyNetworkKit）

> **改源码时注意**：53 个文件之间的 `#import` 全是**扁平写法**（`#import "MHAPI.h"`），
> 不带目录前缀。Makefile 里 `MH_SRC_IFLAGS` 把 6 个源码目录都加进了 `-I` 搜索路径，
> 所以新增文件时**只需把文件名加进 `MorningHubIOS6_FILES`**，import 不用改。
> 新增子目录则必须同步往 `MH_SRC_DIRS` 里加一条，否则编译找不到头。

---

## 4-Tab 架构

| # | Tab | 职责 |
| - | :-- | :-- |
| 0 | **播报** | 每日收听中心：天气条 + 播放器卡 + 多源连播列表 |
| 1 | **资讯** | 全屏文字阅读：横滑源切换 + 早报报纸流 / 订阅单集流 |
| 2 | **闹钟** | 闹钟设定 + 播报清单 + 床头模式入口 |
| 3 | **监控** | 云主机 CPU/内存/磁盘/交换 磁贴 + 服务 + 内容服务 |

Tab 图标是 **CoreGraphics 手绘 30×30pt 线框**（早报=报纸 / 资讯=文档堆 / 闹钟=表盘 / 监控=心电图）。
导航栏按钮 tintColor 是深岩灰 `#273140`，不是刺眼的默认亮天蓝。

主界面**仅竖屏**（`UIInterfaceOrientationMaskPortrait`）；只有床头模式自行横屏。

### Tab 1｜播报（几何尺寸，320×480 可用高 367pt）

```
天气条        y=8    h=42    →  8..50      左：城市·日期 / 右：天气·温度
播放器卡      y=58   h=132   →  58..190    轨次 1/N、上一首/播放/下一首、进度、倍速、离线状态
多源连播列表  y=198  → 底边   rowHeight=56  已启用源列表，区头显示「已启用 X 项 · 预计时长」
```

播放器卡内部：

```
Row 1  y=10  h=22   左：当前轨标题(17pt)          右：1/N 轨次
Row 2  y=44  h=40   左：‹  56×56 圆钮  ›
Row 3  y=44  h=20   右：进度滑块
Row 4  y=68  h=18   右：0:21 / 2:32（等宽）
Row 5  y=104 h=18   整行：● 已离线 2.2 MB
```

导航栏：左「顺序」（进队列编辑页）/ 右「刷新」（转圈 + Toast 反馈，绝不静默）。

### Tab 2｜资讯

- 顶部 **横滑源切换栏**（h=38pt）：`今日早报` / `全部订阅` / 各订阅源胶囊
- 列表 `rowHeight=108pt`，cell 底色 `#1B212C`，左侧 3pt 分类亮色竖条
- 字号：分类/来源 12pt、标题 16pt 粗体 `#F1F5F9`（2 行）、摘要 13.5pt `#94A3B8`（2 行）
- **上下文导航**：早报视角 → 左「往期」/ 右「播报稿」；订阅视角 → 左「同步」/ 右「投喂」
- **TabBar 标题坑**：只设 `self.navigationItem.title`（如 `资讯 · 10 条`），
  **绝不动 `self.title`** —— 它同时是 `UITabBarItem` 标题来源，改了底栏就被撑开

二级页：`BriefingDetailViewController`（早报详情）、`FeedDetailViewController`（订阅单集详情）、
`BroadcastScriptViewController`（播报逐字稿）、`ArchiveViewController`（往期）。

### Tab 3｜闹钟

- 时间卡（56pt 大字）+ 重复星期 + 渐强开关
- **闹钟播报清单**双行卡：摘要 + `n/N 音频已离线` + 一键预缓存，点击进队列编辑页
- 右上齿轮进设置；床头模式入口
- 副标宽度 `cardW-28`（不再截断「12月12日 10:45 响铃 · 点击调时间」）

### Tab 4｜监控

- 2×2 磁贴（`kTileHeight=56`）：CPU / 内存 / 磁盘 / 交换，右上紧凑值如 `788M/1.7G`
- 顶部告警区（融合 `alerts` 与 `service issues`）
- 表格 `rowHeight=52`：服务列表 + **内容服务(5)** 分组（`daily_job` / `llm` / `bilibili` / `briefing` / `tts`）
- 右上「刷新」；**只有本页可见时轮询**，切走立即 `stopMonitorPolling`

---

## App 图标

蓝色圆角底 + 摊开报纸，四档尺寸全部放在 `Resources/`，随 `Resources/` 目录一起进 bundle：

| 文件 | 尺寸 | 用途 |
| :-- | --: | :-- |
| `Icon.png` | 57×57 | 主屏（非 Retina 兜底） |
| `Icon@2x.png` | 114×114 | 主屏（iPhone 4s 实际使用） |
| `Icon-Small.png` | 29×29 | 聚焦搜索 / 设置列表 |
| `Icon-Small@2x.png` | 58×58 | 聚焦搜索 / 设置列表（Retina） |

由 `scripts/gen_icon.py` 从 2048×2048 原始素材一次性生成；
1024 的复查用中间图写到 `.theos/Icon-master.png`（不进 bundle、不入库）。

### 三条硬规则

1. **必须是满幅不透明直角方形（RGB，无 alpha）**
   iOS 6 的 SpringBoard 自己给图标加圆角遮罩。输出带 alpha 的圆角图会变成
   「圆角图 + 黑底方块」；留透明则四角显示成黑角。
2. **`Info.plist` 必须同时写两个键**
   `CFBundleIconFiles`（四档文件名数组）与 `CFBundleIconFile`（`Icon.png`）。
   只写其中一个在 iOS 6 上都不够稳。
3. **AI 生成的素材通常带「假透明」**
   这次原图四角是灰色棋盘格（`~126,126,126`），右侧还有一圈深灰暗带（`~43,43,43`）。
   靠阈值猜圆角半径反复失败（露灰角 / 切到黑边），
   **正解是从四角做 flood fill**：把连通的灰底 + 黑边整片灌成图标底色，
   方块形状完全跟随原图，不需要任何半径假设。

### 装完必须刷图标缓存

只跑 `uicache` 常常不够（iOS 6 的 `IconsCache` 是二进制快照）：

```bash
bash scripts/refreshicon.sh   # 删 IconsCache → uicache → killall SpringBoard
```

判定是否生效：`/var/mobile/Library/Caches/com.apple.IconsCache/` 下应出现

```text
com.he2000.morninghub_defaultRole-Icon.png_Icon@2x.png_Icon-Small.png_Icon-Small@2x.png-15
```

文件名里列出的就是 SpringBoard 认到的四档图标。

---

## v1.1 原生 iOS 6 浅色主题

**目标：像系统自带 App（设置 / 时钟 / 股市）一样——浅灰分组底 + 纯白列表行 + 蓝色导航栏 +
系统蓝 tint。** 视觉层彻底重做，数据流与业务逻辑一律不动。

| 用途 | 色值 | 宏（旧名保留为兼容别名） |
| :-- | :-- | :-- |
| 分组表外底色 | `#F2F2F7` | `MHColorPageDark` |
| 列表行 / 卡片底色 | `#FFFFFF` | `MHColorCardDark` |
| 次级引用（摘录 / 章节块） | `#F7F7F9` | `MHColorQuoteDark` |
| 分割线 | `#C8C7CC` | `MHColorBorderDark` |
| 主标题 | `#1C1C1E` | `MHColorTextTitle` |
| 正文 | `#3A3A3C` | `MHColorTextBody` |
| 次要 / 摘要（系统 secondaryLabel） | `#8E8E93` | `MHColorTextMuted` |
| 系统蓝 tint | `#007AFF` | `MHColorAccent` |
| 导航栏渐变 | `#6D84A2 → #455B7B` | `MHColorNavTop` → `MHColorNavBottom` |
| 状态色（系统绿 / 橙 / 红） | `#34C759` / `#FF9500` / `#FF3B30` | `MHColorGreen` / `MHColorOrange` / `MHColorRed` |

### 重构要点（轻量 + 响应迅速）

1. **原生控件优先**：4 个主 Tab 全部改成系统 `UITableView`（播报/闹钟 = Grouped，
   资讯/监控 = Plain）+ 系统 `UITableViewCell`（Default / Subtitle）+ 系统 `UISwitch` /
   `UISlider` / `UIProgressView` / `UIDatePicker` / `UIActivityIndicatorView`。
   不再自建 cell 骨架、不再画自定义分割线。
2. **不再烘焙装饰底图**：`MHStyle` 不再给卡片/列表行画渐变图；列表行就是 UIColor 纯白。
   页面内存与首帧成本显著下降。
3. **主题色板集中在一处**：所有色值只在 `MHStyle.h` 的宏里定义，页面只引用宏，改主题只改一处。
   宏名沿用旧的 `MHColor*Dark`（值为浅色），避免大规模重命名引入回归。
4. **原生导航栏 / TabBar**：`UINavigationBar` 用 iOS 6 经典蓝灰渐变 + 白色粗体标题 +
   下投影；`UITabBar` 用系统默认深炭黑渐变底，**只设 `selectedImageTintColor`（`#2890FF`）**，
   **绝不设 `tabBar.tintColor`**（否则整条底栏被染蓝、未选中项糊成一片——v1.2 已修）。
5. **床头模式仍是黑底**（省电 + 夜间不刺眼），但其文字全部改为白色/橙色；
   其余全局色板改动不影响它。

### 自测（`src/Autotest/MHAutotest.m`）

p3 / p4 / p5 / ui 中针对旧暗黑 UI 的断言已按新设计改写，保留同等覆盖度并新增：

- **P4 原生浅色**：各页根视图浅色、列表行纯白、不透明 label 的文字对比度 ≥ 1.5（防白底白字）。
- **P4 首页**：系统 Grouped 表格三分组（天气 / 播放器 / 连播清单）、播放器行高 118 且含原生
  `UISlider`、天气行为系统 Subtitle cell；旧「头版导览 / 今日全部资讯 / 播报稿 / 重生成」仍断言不存在。
- **P5**：播放器行内可见元素两两不重叠、缓存状态文案完整、闹钟时间行副标不截断。
- **ui**：`UISwitch` 走 cell `accessoryView` 时按尺寸断言（UIKit 负责贴右对齐），inline 开关仍按父宽判边界。

---

## v1.1 闹钟多点连播修复（`cli/mh_alarmd.m`）

**现象**：设备深睡后闹钟只播了早报，后面 4 个订阅源没播。

**根因**（`/var/mobile/MorningHubAlarmd.log` 实锤）：launchd 在深睡唤醒后把 T-15 的
`--prefetch` 与 T-0 的 `--fire` **合并补跑**。`--prefetch` 08:29:49 才启动、08:30:02 才写完
`alarm_resolved_queue.plist`（5 轨）；`--fire` 08:30:00 启动，读到的是**旧队列**
（昨天/前天的路径，文件已不在）→ 只剩早报轨可播，播完就退出。

**修复**（`--fire` 必须自给自足）：

1. **等 prefetch**：`--prefetch` 启动即写 `alarmd_prefetch.pid`，退出时删。`--fire` 在解析
   队列前若看到它还活着，先最多等 25 秒（每 0.1s 主 run loop 轮询），prefetch 一结束立刻继续。
2. **队列有效期**：`alarm_resolved_queue.plist` 增加 `updatedAt` 检查，>2 小时视为过期，
   不再信任。
3. **自解析缺失源**：`--fire` 按 `alarmPlaylist` 顺序逐个校验轨道文件：
   - 有文件直接用；
   - 文件缺失/队列过期 → **异步**拉 `/feeds/episodes` 找每个源最新单集，已有缓存直接用，
     没有则并发下载到 `feeds_audio/<episodeId>.mp3`（带 `size_bytes` 校验）；
   - 全程不阻塞早报起播；播到某轨时若它还在下载，最多再等 12 秒，失败/超时自动跳下一轨。
4. **永不漏响**：单轨失败跳下一轨；全部不可用仍回落到内置 `alarm_chime.caf`。

**前台/床头模式同步修**：`BedsideViewController -playAlarmAudio` 原来只
`loadFileAtPath:` 单条早报，现改为 `[[MHAudioPlayer shared] playQueue:[[MHDataStore shared]
buildAudioQueueAlarm:YES] startIndex:0 fadeIn:fade]`（缺轨由 `trackPreparer` 现场下载）。
P2 自测新增断言：前台闹钟队列数 == 启用源数且 ≥ 2。

**p7 回归**：新增 `test_v11_fire_self_resolve` —— 构造 alarm.plist（5 源全启用）并**删掉**
`alarm_resolved_queue.plist`，起 `--fire --no-delay`，断言日志出现「预解析队列不存在」
→「自解析」→「开始播放 + duration=」。测试结束恢复原 alarm.plist / 队列 / playlists。

**真机实测**（2026-12-15 19:58 / 20:11 两轮）：

- 并发场景：`--fire` 检测到 prefetch 正在运行，等 4 秒直到队列写完 →
  「预解析队列 有效，待自解析订阅源 0 个」→ 起播；早报播完自动接第 2 轨
  `bili_BV1fqCRzmE6u.mp3`（140.2s，`fadeIn=0`）。
- 自解析场景：删掉队列后 `--fire` 秒开播早报（0 等待），后台并发下完 4 个源（约 5–32 秒）→
  早报 141s 播完自动推进第 2 轨。

---

## v1.2 原生化打磨与 v1.2.2 封版（当前版本）

在 v1.1 浅色主题基础上做的一轮「纯 UI 原生化打磨」，业务逻辑 / 网络层 / plist 结构 / `mh_alarmd` 均未改动。

### v1.2 主要改动

- **TabBar 还原**：去掉 `tabBar.tintColor`（整条底栏被染蓝的根因），只保留 `selectedImageTintColor=#2890FF`；系统深炭渐变底栏 + 蓝色选中项。
- **二级页层级**：详情 / 播报稿 / 往期 / 单集详情 / 队列编辑 `hidesBottomBarWhenPushed=YES`（在 `-init` 设置，push 时即生效）；设置页改为从 tabBarController 模态覆盖；选时弹层挂到 `tabBarController.view` 覆盖 TabBar。
- **选时弹层**：原生 `UIToolbar`（取消 / 完成 + 蚀刻标题）+ 24 小时制 `UIDatePicker`。
- **星期胶囊两态**：选中系统蓝渐变 + 白字 / 未选中浅灰白底 + 深灰字；修复「预设标题永远停在默认值」的懒加载时序 Bug。
- **对比度**：次级文字 `#8E8E93 → #666E78`（白底 ≥4.5:1）；设置页 Value1 值用 `#385487`。
- **播报页**：降水并入天气首行、离线状态并入清单表头；播放器改双行（满宽滑块 + 居中三键 + 独立倍速钮）、双三角切歌、高光播放钮；首屏完整露出 2 条清单。
- **资讯页**：下划线切换条改 iOS 6 分段栏；`sizeWithFont:` 预计算行高 O(1) 返回；原生 `UIRefreshControl`（「更新于 HH:mm」）+ `DisclosureIndicator`。
- **监控页**：2×2 磁贴扁平化进单个 Grouped cell（十字分割线 + 原生 `UIProgressView`），轮询就地更新；统一分组头；首屏露出 2 行服务。
- **阅读页**：详情 / 播报稿 / 单集详情统一白纸排版（18pt 标题、14pt `#385487` 小节标题、15pt 正文、1px 细线），详情页新增系统 Action 按钮 → `UIActionSheet`（Safari / 复制链接）。

### v1.2.1 / v1.2.2 两个小补丁

- **v1.2.1**：闹钟页底部 footer 精简为单行 + `contentInset.bottom` 留白；修复「闹钟播报清单」副标卡在「检查中…」；资讯「纯列表」截图改为「全部订阅」单集列表（原先是脚本把图 2 重拍了一遍）。
- **v1.2.2**：星期胶囊改由 `MHWeekdayCell -layoutSubviews` 按 `contentView` 真实宽度（≈300pt）重排，修复「六」溢出分组白卡；分组 cell `contentView` 透明化，消除右侧 accessory 区竖向色差接缝。

### 封版

- 版本号 `1.0.1 → 1.2.2`（`control` / `Info.plist` 同步）。
- tag：`morninghub-ios6-v1.2.2-sealed`。
- 产物：`packages/com.he2000.morninghub_1.2.2_iphoneos-arm.deb`（4,062,846 字节，sha256 `53e08e9446fa5e3053eeae9d3875134489a1cbb3e8baa3ea7722b4b4ffc39d88`）。
- 真机：`dpkg` 1.2.2、`/` 分区增量 0 KB、冷启动正常、3 个守护进程、CrashReporter 零新增。
- 全量自测 **229 项断言 / 0 失败**（p0–p7 + ui + probe2）。

---

## 数据流：`MHDataStore` 是唯一真源

这是本项目最不能动的架构决定，源自一次真实的交付事故（见文末「教训」）。

**约定**：

1. 网络结果**只写进 `MHDataStore`（单例），只发通知，绝不碰任何视图**
2. 每个页面在 `viewWillAppear` 和通知回调里**各自**从 store 拉一次最新值
3. 视图无论何时创建、何时销毁重建，都能自己取到当前数据

```objc
// 错误做法（P0 的事故）：请求回来直接写视图
[briefingVC setRow:i value:...];   // 该页还没 viewDidLoad，rows 为 nil，数据被静默丢弃

// 正确做法：只写 store + 发通知
store.briefing = briefing;
[[NSNotificationCenter defaultCenter] postNotificationName:MHBriefingDidUpdateNotification object:nil];
```

对外通知：`MHBriefingDidUpdate` / `MHMonitorDidUpdate` / `MHArchiveDidUpdate` /
`MHFeedsDidUpdate` / `MHSettingsDidUpdate` / `MHConnectionStateDidChange`。

---

## 网络层

全部请求经 `MHAPI` 走 **LegacyNetworkKit**（`LNKClient`，自带 OpenSSL 3.5.8 + libcurl 8.23 静态链接）。
**严禁回退 `NSURLConnection`** —— 设备自带 OpenSSL 0.9.8zg 只到 TLS 1.0，对现代 CDN 一律
`tlsv1 alert protocol version`。

- `requestForPath:` 是唯一出口；非 `https://` 的 baseURL 直接返回空 URL 并以
  `MHAPIErrorCodeInsecureURL` 失败，**不做明文降级**
- 统一注入 `User-Agent: MorningHub-iOS6/<版本>` 与 `X-API-Key`
- 写接口（`sync` / `ingest` / `PATCH settings` / `rebuild`）用 `Authorization: Bearer <adminApiKey ?: apiKey>`
- `If-None-Match` 命中 `304` 时返回 `notModified=YES` 且不解析 body
- **GET/HEAD 瞬时错误退避重试**最多 2 次（0.8s / 1.8s）；POST/PATCH 不重试；
  显式排除 `LNKErrorCodeCancelled` / `LNKErrorCodeTLS`，重试前后双重检查 `cancelled`
- **下载一律先写 `.tmp`，校验通过后 `moveItemAtPath:` 原子替换**
- 下载层把 HTTP ≥ 400（含 **416**）抬成错误；缓存层识别 416 后删除越界残留、
  去掉 Range 整份 200 重下（**只恢复一次**）

### 后端契约偏差（客户端已兼容，需服务端侧优化）

| 现象 | 实测 | 客户端处理 |
| :-- | :-- | :-- |
| `audio.size_bytes` 与真实文件不符 | 元信息 1144624 / 实测 1216931 | 以**本地文件大小**为准夹 offset，不信元信息 |
| 越界 Range 返回 416 | 契约写的是 200 + 完整内容 | 识别 416 后整份重下 |
| 同一音频 URL 被边缘缓存住旧内容 | 不带 `?v=` 拿到旧文件 | v1.0.1 改用服务端 `audio.url` + `If-Range` 强 ETag |
| `POST /rebuild` 长期停在 `running` 且 `date: null` | 60s 后仍 `running` | UI 容忍该状态并显示 |

---

## 播放引擎：多源连播

`MHAudioPlayer` 用 `AVAudioPlayer` 读本地文件（iOS 6 上没法给 `AVPlayer` 可靠注入请求头）。

- `playQueue:startIndex:fadeIn:` 建立队列，播完自动推进下一轨
- 未缓存的轨由 `trackPreparer` 下载后起播；单条失败/异常**自动跳过**，不中断整条队列
- `queueGeneration` 代数拦截：快速切歌/停止后，前一次的异步回调不会偷播
- `seekToTime:` 钳位 `[0, MAX(0, dur - 0.05)]`，短音频不再产生负值
- 监听 `AVAudioSessionInterruptionNotification`（来电暂停）与 `RouteChangeNotification`
  （拔耳机 → 暂停）
- 线控 Previous/Next/TogglePlayPause 走 `beginReceivingRemoteControlEvents` +
  `remoteControlReceivedWithEvent:`（iOS 6 没有 `MPRemoteCommandCenter`）
- 倍速 1.0 / 1.25 / 1.5（`AVAudioPlayer.rate` + `enableRate`）
- `MPNowPlayingInfoCenter` 同步标题

**双队列** `MHPlaylistStore`：`homePlaylist` / `alarmPlaylist` 持久化到 `playlists.plist`。
统一源 ID：`briefing` 与 `feed:<source_id>`。briefing 恒首位；新源**增量追加**，
**绝不覆盖用户既有排序与开关**。

### 播放器「0:00 / 0:00」的修法

时长只从 `MHAudioPlayer.duration` 取的话，用户还没点播放时播放器没载入文件，恒为 0。
改为按 **播放器真实时长 → 服务端 `audio.durationSec` → `—:—`** 的顺序取值。

---

## 锁屏后台播报（三层架构）

**目标：锁屏熄屏状态下，闹钟到点由系统直接开口播报，不需解锁、不需 App 在前台。**

| 层 | 机制 | 负责 |
| :-- | :-- | :-- |
| 层 1 | App 前台 `NSTimer` | 前台 / 床头模式到点播报 |
| 层 2 | **launchd `StartCalendarInterval` → `mh_alarmd --fire`** | **锁屏 / 后台 / App 未运行** |
| 层 3 | `UILocalNotification` | 靠系统 RTC 唤醒休眠设备 + 弹锁屏横幅 |

三层之间靠 `alarm_fired.plist` 的**分钟戳**防双响。

### 架构约束（全部实测达成）

- **0 后台常驻**：`mh_alarmd` 是一次性进程，launchd 到点拉起、播完自退
- **0 setuid**：无任何 setuid 二进制，`mh_alarmd` 以 `UserName = mobile` 运行
- **`/` 分区增量 < 16 KB**：实体全部在数据分区，`/` 只多 LaunchDaemon plist

### 三个子命令

```bash
mh_alarmd --prefetch        # 闹钟前 15 分钟：预下载全部启用源 + 写 resolved_queue + 清缓存
mh_alarmd --fire            # 闹钟整点：连播（防双响、首条 20s 渐强、失败跳过、离线兜底）
mh_alarmd --stop            # 停止正在播报的实例
mh_sync   --sync            # 手动翻译 alarm.plist（无参数时同样执行，供 WatchPaths 拉起）
```

### 为什么 `mh_sync` 是纯 Foundation 而不是 shell 脚本

设备上**没有** `plutil` / `awk` / `python` / `sed`。解析 plist 只有两条路：
自己写 XML 解析，或用系统自带的 `NSPropertyListSerialization`。
后者能正确处理整数/数组/布尔，不会被格式变化搞崩。

调用 `launchctl` 用 `posix_spawn` 而不是 `system()`：直接 execve，拿得到真实退出码，
也不依赖 `/bin/sh` 存在。

### 跨午夜陷阱（T-15 分钟）

`00:05` 的闹钟，前 15 分钟是**前一天 23:50**。如果 prefetch 的 `Weekday` 不跟着退一天，
周一的闹钟在周日就**不会预下载** —— 到点时没缓存，只能走兜底铃声。

```objc
NSInteger preMinuteOfDay = fireMinuteOfDay - 15;
NSInteger preDayShift = 0;
if (preMinuteOfDay < 0) {
    preMinuteOfDay += 24 * 60;
    preDayShift = -1;              // 星期也要退一天
}
if (preDayShift < 0) { preWd = wd - 1; if (preWd < 0) preWd = 6; }   // 周日 → 周六
```

### WatchPaths 必须用「原地覆写」

launchd 的 `WatchPaths` 基于 kqueue `EVFILT_VNODE`，监听的是**那个 inode**。
`atomically:YES` 走「写临时文件 + rename」，rename 后路径指向新 inode，
被监听的老 inode 已消失 —— **launchd 收不到事件**。

**真机实测：原子写触发率约 1/3，原地覆写稳定 100%。**

```objc
// 正确：原地覆写，保住 inode
[stamp writeToFile:kSyncTriggerPath atomically:NO
    encoding:NSUTF8StringEncoding error:NULL];
chmod([kSyncTriggerPath fileSystemRepresentation], 0666);
```

### 日志权限陷阱

launchd 的 `StandardOutPath` 会**先**把日志文件创建出来，属主 `root:wheel 0644`。
而 `mh_alarmd` 以 `UserName = mobile` 运行，打开就 EACCES ——
**日志全空，看起来像播放没起来，其实只是写不进日志。**

三道保险：`postinst` 预建并 `chmod 0666` + `chown mobile`；程序内 `access(W_OK)` 探测后
自行 chmod 重试；再不行退到 `App Support/MorningHub/alarmd.log`。

### 防双响

`alarm_fired.plist` 记录 `"YYYY-MM-DD HH:mm"`：

- App 前台/床头触发 → `markFiredNow` 写标记，**再**发通知
- `mh_alarmd --fire` → 先读标记，同一分钟直接跳过

**顺序很重要：标记必须先落盘**，否则两边都读到「还没响过」就会双响。

### 离线兜底（绝不漏响）

`--fire` 拿不到今日音频时：先尝试最多 8 秒快速拉取；仍失败 → 循环播放内置
`alarm_chime.caf`（2 秒 × 15 次 ≈ 30 秒）。

### `alarm_chime.caf`

`UILocalNotification` 的作用是靠系统 RTC 唤醒休眠设备并弹横幅，它自己的提示音只该起
「轻提示」作用。所以给的是一段 2 秒双音 chime（E6 → A6，指数衰减包络），
把主体让给 `mh_alarmd` 的早报正文。
用 `scripts/gen_chime.py` 在**构建期生成**（真 CAF 容器，Linear PCM big-endian），不进版本库。

### 前台接管停播

用户听到声音点亮屏幕进 App，第一件事就是找「怎么关掉」。
`applicationDidBecomeActive:` 检测 `alarmd.pid`（`kill(pid,0)==0`，并结合
`waitpid(WNOHANG)` 排除僵尸与 2 小时 mtime 过期），在播就弹暗黑浮层：
**停止闹钟**（SIGTERM）/ **停止并看文字版**（停播 + 切到资讯页）。

### 生命周期脚本

- `postinst`：修正权限 → `launchctl load -w` sync daemon → 若已有闹钟顺手 `mh_sync --sync`
- `prerm`：`mh_alarmd --stop` → 卸载并删除 3 个 LaunchDaemon plist → 清软链
- `deb_pack.sh`：`mh_sync` / `mh_alarmd` 显式置 0755，LaunchDaemon plist 置 0644

---

## 缓存策略

| 类型 | 路径 | 策略 |
| :-- | :-- | :-- |
| 早报音频 | `Library/Caches/MorningHub/audio/{date}.mp3` | 保留最近 **2** 份 |
| 早报 JSON | `Library/Caches/MorningHub/briefing/{date}.json` | 保留最近 **2** 份 |
| 订阅音频 | `Library/Caches/MorningHub/feeds_audio/{episode_id}.mp3` | 受保护 LRU，上限 **35 MB** |
| 播放队列 | `App Support/MorningHub/playlists.plist` | 持久化 |

- `MHLocalCacheRetentionDays = 2` / `MHLocalCacheRetentionCount = 2`（`MHConfig.h`）
- 音频按**文件名日期倒排**剪枝，**刻意不用 mtime** —— 缓存文件都是刚下载的，
  mtime 全是今天，按 mtime 剪一个都删不掉
- 订阅缓存 LRU **永远保护**两套队列里已启用源的最新一期
- 清理时机：每次启动 + 每次新音频下载完成后

---

## 构建与门禁

### 四条硬门禁（少一条只得到黑屏或 `Killed: 9`）

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # SHA-1 签名
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # 设备 dpkg 不认 xz/zstd
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # DrvFS 下 0777，dm.pl 会拒包
```

`scripts/deb_pack.sh` 相对模板有两处本项目必需的改动：

1. 维护脚本按 `preinst/postinst/prerm/postrm` 统一置 0755
   （模板只处理 `postinst`，加了 `prerm` 后会报 `bad permissions 644`）
2. 可执行文件遍历 staging 里**所有** `*.app`，不再只扫 `/Applications/*.app` ——
   否则装在 `/var/mobile/LegacyApps` 的二进制拿不到 0755，装上也起不来

`scripts/verify.sh` 相应改成先找 `var/mobile/LegacyApps`、再回落 `/Applications`，
并且从 **control.tar.gz 里读** postinst/prerm 的权限与换行
（解包到 DrvFS 后每个文件都报 0777，读磁盘只会得到假结果）。

### 门禁实测结果（v1.2.2 封版）

| 二进制 | mach-o | version | 签名 | iOS7+ 符号 | 体积 |
| :-- | :-- | :-- | :-- | :-- | --: |
| `MorningHubIOS6` | `V7 EXECUTE PIE` | `version6.0 sdk6.1` | `Hashchoices=sha1` | 全 0 | 3741.6 KB |
| `mh_sync` | `V7 EXECUTE PIE` | `version6.0 sdk6.1` | `Hashchoices=sha1` | 全 0 | 51.7 KB |
| `mh_alarmd` | `V7 EXECUTE PIE` | `version6.0 sdk6.1` | `Hashchoices=sha1` | 全 0 | 3347.8 KB |

deb 为 `data compression gz`，`postinst`/`prerm` 包内 `-rwxr-xr-x`、CRLF=0。

### 为什么装在数据分区

设备 `/` 只剩 **约 30 MB**，而本 App 链接 LegacyNetworkKit（静态 OpenSSL + libcurl），
bundle 约 7.3 MB，还叠加 `.deb` 解包的中转空间。因此：

- `Makefile` 里 `MorningHubIOS6_INSTALL_PATH = /var/mobile/LegacyApps`
- `postinst` 建软链 `ln -sfn /var/mobile/LegacyApps/MorningHubIOS6.app /Applications/MorningHubIOS6.app`，
  再 `chown -R mobile:mobile`，最后 `su mobile -c /usr/bin/uicache`
- `prerm` 卸载时清掉软链

实测装前/装后 `/` 的 Available **30104 KB → 30104 KB（0 KB 增量）**。

---

## 常用命令

从 Windows 调用一律走 `wsl -d Ubuntu-26.04-LTS -- bash <脚本>`，
**不要把带 `$` 的命令内联进 `wsl -c "..."`**（PowerShell 会先展开变量）。
环境变量需用 `WSLENV` 透传：

```powershell
# 真实值放在项目根 .mh_secrets（已 gitignore）；本机另见 AGENT.md §19
$env:DEVICE_IP="<手机局域网 IP>"
$env:DEVICE_PW="<root 密码>"
$env:MH_BASE_URL="https://<你的后端域名>"
$env:MH_API_KEY="<你的 key>"
$env:WSLENV="DEVICE_IP/u:DEVICE_PW/u:MH_BASE_URL/u:MH_API_KEY/u:MH_AUTOTEST/u"
```

| 目的 | 命令 |
| :-- | :-- |
| 写配置到设备 | `bash scripts/push_config.sh` |
| 构建（自测包） | `MH_AUTOTEST=1 bash scripts/build.sh` |
| 构建（**正式发布包**） | `FINALPACKAGE=1 bash scripts/build.sh` |
| 静态门禁（五项） | `bash scripts/verify.sh` |
| 装机 + 记录磁盘变化 | `bash scripts/install.sh` |
| 秒级热替换（只换二进制） | `bash scripts/dev.sh` |
| 真机自测 | `bash scripts/autotest.sh <p0…p7\|ui\|probe2>` |
| 拉回真机截图 | `bash scripts/pull_screens.sh 0205 0213` |
| LF 检查 / 修正 | `bash scripts/fix_lines.sh` |

> **热替换只换可执行文件**：改了 `Resources/Info.plist`、图标或新增资源，必须回头走完整 `.deb` 安装。
> 另注意两种构建产物写在**不同目录**（`obj/armv7/` vs `obj/debug/armv7/`），
> `dev.sh` 按 **mtime 取最新**，不要改回固定路径。

---

## 配置（零手敲）

### 隐私策略：真实值一律不进版本库

仓库里所有被跟踪的文件**都不含**域名、密钥、设备密码。真实值只存在于两处：

| 位置 | 内容 | 是否入库 |
| :-- | :-- | :-- |
| 项目根 `.mh_secrets` | baseURL / apiKey / DEVICE_IP / DEVICE_PW | ❌ 已 gitignore |
| 设备 `config.plist` | 运行时实际读取 | 设备本地 |

首次配置：`cp .mh_secrets.example .mh_secrets` 后填入真实值（示例文件只含占位符）。
之后所有脚本会自动 `source .mh_secrets`，环境变量仍可临时覆盖。

### 写入设备

```bash
bash scripts/push_config.sh
```

它从 `.mh_secrets` / 环境变量读值 → 本地生成 plist → `scp` 到设备 →
`chmod 0600 / chown mobile`。**密钥不出现在命令行参数里。**

plist 结构：

```text
baseURL             https://<你的后端域名>      （必填，无内置默认值）
apiKey              （push_config.sh 写入）
adminApiKey         （可选；空则写接口回退 apiKey）
monitorIntervalSec  30
alarmConfig         { enabled, hour, minute, weekdays, fadeIn }
```

> **后端地址刻意不内置**：`MHDefaultBaseURL` 是空字符串，`mh_alarmd` 与
> `push_config.sh` 也没有域名兜底。这样二进制里 `strings | grep` 搜不到域名。
> 代价是**必须先跑 `push_config.sh`**，否则 App 会显示「未配置」并拒绝发请求
> （这是有意的 fail-fast，而不是拿占位域名去撞 DNS）。

App 内「设置 → 服务器」可改同一份文件。

---

## 自测

设备跑不了 XCUITest / instruments（无 `screencapture`、`task_for_pid` 被拒、无 `ps`）。
唯一可行路径是三件套：

1. **触发器**：`/var/mobile/morninghub_autotest.trigger` 内容决定模式
2. **断言**：`MHAutotest.m` 累积 `PASS/FAIL`，末尾打
   `=== SUMMARY === summary: checks=N failures=M` 与 `autotest: DONE`
3. **宿主驱动**：`scripts/autotest.sh` 写 trigger → `uiopen` → 轮询日志 → 比对 CrashReporter 新增

判定标准：日志出现 `summary: checks=N failures=0` + `autotest: DONE`，且 CrashReporter 无新增。

### 真机实测结果（v1.2.2 封版）

| 模式 | 覆盖范围 | Checks | Failures |
| :--- | :--- | --: | --: |
| `p0` | 冷启动 / 配置 / CA / 数据分区安装 / 基础接口 / 重试与鉴权 | 19 | 0 |
| `p1` | 音频断点续传 → 校验 → 播放 → 倍速 → seek → 缓存清理 | 17 | 0 |
| `p2` | 床头时钟 / 前台闹钟多源队列 / 30 次监控轮询内存 | 14 | 0 |
| `p3` | 视觉布局 / 刷新 / 4-Tab / 详情回退 / 两日缓存 | 43 | 0 |
| `p4` | 原生浅色一致性 / 无文本溢出 / TabBar 标题 / 详情数据 | 38 | 0 |
| `p5` | 首页零重叠 / 不截断 / 入口迁移 / 队列与闹钟细节 | 16 | 0 |
| `p6` | 双 Key / 401 / 409 / Feeds / 队列 / LRU / 416 恢复 / 加固 | 35 | 0 |
| `p7` | WatchPaths / 跨午夜 T-15 / prefetch / fire / stop / 防双响 / 兜底 / 自解析 | 37 | 0 |
| `ui` | 页面真实内容（数据先到、视图后建的时序） | 10 | 0 |
| `probe2` | 4-Tab 与二级页遍历无崩溃探针 | 0 | 0 |
| **合计** | | **229** | **0** |

内存：全量 `p0`–`p7` 峰值 RSS 维持在 **12.7 MB ~ 23.8 MB**；
`p2` 连续 30 次监控轮询 `before=17936KB after=17936KB delta=0KB`。

> **自测包 vs 发布包**：自测代码默认剥离（不加 `MH_AUTOTEST=1` 就不编进去）。
> 所以**跑自测必须用 `MH_AUTOTEST=1` 编的包**；`FINALPACKAGE=1` 正式包里
> `autotest: DONE` 永远不会出现，用 `autotest.sh` 去测它会一律「失败或未完成」——
> 那是**预期行为，不是回归**。
> 顺序：自测包跑完全部模式 → 重新打发布包 → 装发布包 → 人工截图验收。
> 判断依据：日志里有没有 `autotest trigger accepted: <mode>`。

---

## 教训（写下来别再犯）

### 1. 「网络成功但页面空白」——自测只测网络是测不出来的

P0 报告「19/19 通过」，但真机上三个 Tab 里**两个是空白**的：
`UITabBarController` **只加载当前选中 Tab 的 `viewDidLoad`**。P0 在 0.4 秒后把请求结果
`setRow:` 到各页，而那时被选中的只有「早报」页，闹钟/监控两页的 `self.rows` 还是 `nil`：

```objc
- (void)setRow:(NSInteger)index value:(NSString *)value color:(UIColor *)color
{
    if (index < 0 || index >= (NSInteger)[self.rows count])
        return;          // ← rows 为 nil 时 count 是 0，数据被静默丢弃
    ...
}
```

日志里 `monitor OK level=ok cpu=2.9 services=5 containers=2` 打得漂漂亮亮，界面就是空的。

**两条修正**：架构改成「只写 store + 发通知」（见上文）；
自测加 `scripts/autotest.sh ui`，真的把各控制器按 `viewWillAppear`/`viewDidAppear`
跑起来，遍历所有**可见** `UILabel` 与表格 cell，断言页面上真的有非占位文字。

### 2. iOS 6 的 `NSMutableParagraphStyle` 必须显式设 alignment

只设 `lineSpacing` 时默认是 `NSTextAlignmentNatural(4)`，`UILabel.attributedText`
绘制字符串会抛：

```
NSInvalidArgumentException: NSTextAlignmentJustified and NSTextAlignmentNatural
are invalid alignment values when drawing an NSString
```

→ 未捕获异常，点进详情页就闪退。**全项目 3 处 `NSMutableParagraphStyle`
（`BriefingDetailViewController` / `BroadcastScriptViewController` / `FeedDetailViewController`）
都必须显式 `alignment = NSTextAlignmentLeft`。**

### 3. 自测自身的坑

| 坑 | 说明 |
| :-- | :-- |
| `kill(pid, 0)` 对僵尸也返回 0 | 子进程退出后没 `waitpid` 回收就是僵尸，断言永远认为「还活着」。必须先 `waitpid(WNOHANG)` 回收 |
| 日志偏移量不能用字节数 | 中文 1 字 = 3 字节但只算 1 个 UTF-16 字符，拿字节数当 `substringFromIndex:` 偏移会错位。正确做法是先读一次记下**字符串长度**当基线 |
| `it.image` 在 iOS 6 上恒为 nil | `setFinishedSelectedImage:withFinishedUnselectedImage:` 之后图片存在私有槽位，公开的 `image` 读不到。断言要直接调 `MHStyle` 把图画出来验尺寸 |
| `HH:mm` 的冒号在 index **2**，不是 1 | 写错就永远找不到时钟 label |
| 亮度断言不能用绝对值 | 上次若被打断没走到 `viewWillDisappear`，亮度会停在旧值。改成「退出后回到进入前的值」 |
| RSS 阈值单位 | `MHRSSBytes()` 返回字节，`3 * 1024` 是 3 KB 不是 3 MB |
| App 会抢写 `alarm.plist` | `applicationDidBecomeActive` 会按 `MHConfig` 内存值重写 plist。自测写完必须同步 `MHConfig` 再 `save` |
| **断言不能赌「最新一条数据一定够长」** | 详见下方 3.1 |

#### 3.1 断言依赖外部数据时必须能自我容错

`p6` 原来断言「最新一期单集的 `clean_text` > 500 字」，封版时（2026-12-11）那期是 1348 字，
所以一直绿。到 2026-12-13，最新那期换成了**纯音乐 B 站视频**，官方字幕只有 114 字且
全是 `♪ 音乐 ♪` —— 同一份代码、同一套断言，**两条直接红了**：

```text
FAIL P6 文稿：clean_text 长度>500 且不等于 summary   clean=114 summary=76
FAIL P6 文稿：详情页滚动内容高度 > 视口高度          contentH=383.0 viewH=480.0
```

这不是客户端缺陷，是**服务端数据源本身如此**（该视频没有语音可转写）。
正确处理不是放宽阈值糊弄过去，而是：

1. **逐个拉详情挑样本**：列表接口（`/feeds/episodes`）**不返回 `clean_text`**，
   只有详情接口（`/feeds/episodes/{id}`）才有。在列表里比较长度会因为全是 `nil`
   而永远选中第一条 —— 这正是修第一版的坑
2. **按内容特征筛掉纯 BGM**：统计 `♪`(U+266A) 占比，超过 10% 视为无语音字幕
3. **改成相对断言**：`contentH > viewH` 只对长文稿（≥2000 字）要求，
   短文稿只要求「内容高度为正」（说明渲染出来了）

修完后选中了那期 4493 字的单集，断言反而**比原来更严格**：

```text
PASS P6 文稿：clean_text 有实质内容且不等于 summary  clean=4493 summary=80 music=0 id=bili_BV1YFyFzEEM7
PASS P6 文稿：详情页高度随文稿增长（长文稿可滚动）    contentH=7455.0 viewH=480.0 clean=4493
```

> **通用规则**：自测断言只要依赖「服务端最新数据」，就必须假设它可能是坏数据/短数据，
> 要么遍历候选自找合格样本，要么把绝对阈值换成不变量（如「长文稿必须可滚动」）。

### 4. 其它必须记住的约束

- **设备上没有** `ps` `top` `strings` `screencapture` `head` `tail` `tr` `sort` `awk`
  `md5sum` `stat` `defaults`。**设备上不做任何管道过滤**，要什么整文件 `cat` 回宿主再处理
- **没有 `open` 命令**，拉 App 只能靠 URL scheme + `uiopen`（且需亮屏解锁）
- SSH 要老算法 + 长超时；`scp` 必须带 `-O`
- 测音频前先 `killall -9 'Music~iphone'`，否则系统播放器占着音频通路
- **不要在播放/启动测试前 `killall -9 SpringBoard`** —— respring 后 `mediaremoted`
  一段时间加载不了 item，每个 `AVPlayerItem` 都报 Failed，看起来像代码 bug
- iOS 6 不能用：`NSURLSession`、`MPRemoteCommandCenter`、Auto Layout、`UIVisualEffectView`、
  `UIAlertController`、`WKWebView`、`preferredStatusBarStyle`。一律用 frame + `autoresizingMask` 手排

---

## 日志与现场

| 用途 | 路径 |
| :-- | :-- |
| App 日志 | `/var/mobile/MorningHub.log` |
| 同步守护日志 | `/var/mobile/MorningHubSync.log` |
| 闹钟守护日志 | `/var/mobile/MorningHubAlarmd.log` |
| 配置 | `/var/mobile/Library/Application Support/MorningHub/config.plist` |
| 闹钟计划 | `/var/mobile/Library/Application Support/MorningHub/alarm.plist` |
| 播放队列 | `/var/mobile/Library/Application Support/MorningHub/playlists.plist` |
| prefetch 解析结果 | `/var/mobile/Library/Application Support/MorningHub/alarm_resolved_queue.plist` |
| 防双响标记 | `/var/mobile/Library/Application Support/MorningHub/alarm_fired.plist` |
| 闹钟进程 PID | `/var/mobile/Library/Application Support/MorningHub/alarmd.pid` |
| 自测触发器 | `/var/mobile/morninghub_autotest.trigger` |

验收证据：v1.2.2 封版后 `evidence/` 已按要求**清空**（历史截图与临时文件全部删除），
仅保留说明文件；`evidence/` 为空是预期状态。

| 文件 | 内容 |
| :-- | :-- |
| `evidence/README.md` | 清理记录 + 如何用 `scripts/autotest.sh shots` / `<mode>` 重新生成截图与日志 |

> 历史结论（v1.0.1 封版、v1.1 闹钟多点连播修复、v1.2 / v1.2.1 / v1.2.2 UI 打磨与封版）统一保留在仓库 `docs/UI_POLISH_ACCEPTANCE.md`。
