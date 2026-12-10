# MorningHubIOS6

iOS 6.1.3 / armv7 / iPhone 4s 原生客户端，对接线上 **https://example.invalid**（morning-hub-server v1）：
科技/AI 生活早报闹钟 + 文字资讯 + 云主机/Docker 实时监控 + 床头常亮副屏。

当前进度：**P0 / P1 / P2 / P3 全部完成并真机验收（4-Tab 架构 + 新版详情/播报稿）**。

> **2026-12-10 重要修复**：P0 交付的界面实际不可用——三个 Tab 里只有「早报」有数据，
> 「闹钟」两行死占位、「监控」五行永远是 `…`。根因见下方「P0 的架构错误」。
> 现已重做为完整的 P1 界面，并补上 UI 层自测（P0 只测了网络，所以没测出来）。
>
> **2026-12-10 晚 视觉验收第二轮**：首页拥挤 → 拆成 4-Tab；详情页只有一行字 → 重做；
> 播报稿像记事本 → 杂志排版；刷新按钮点了没反应 → 修好并加反馈；
> 床头时钟被裁切 → 按真实横屏 bounds 重排；本地缓存 7 天 → 2 天。

| 项 | 值 |
| :-- | :-- |
| bundle id | `com.he2000.morninghub` |
| URL scheme | `morninghub://`（`news` / `alarm` / `monitor` / `bedside` 子路径） |
| 安装位置 | `/var/mobile/LegacyApps/MorningHubIOS6.app`（数据分区）+ `/Applications/MorningHubIOS6.app` 软链 |
| 日志 | `/var/mobile/MorningHub.log` |
| 自测触发器 | `/var/mobile/morninghub_autotest.trigger` |
| 配置 | `/var/mobile/Library/Application Support/MorningHub/config.plist` |
| 音频缓存 | `/var/mobile/Library/Caches/MorningHub/audio/` |
| 早报 JSON 缓存 | `/var/mobile/Library/Caches/MorningHub/briefing/{date}.json` |

---

## 全 App 统一暗黑主题（终版）

**一条硬规则：全 App 任意角落都不许出现白底或暖白底。**
上一轮的暖白纸面（`#F7F5F0` / `#F6F4EE` / `#ECEAE3`）已全部废弃，所有页面复用闹钟/监控页的同一套深色色板：

| 用途 | 色值 | 宏 |
| :-- | :-- | :-- |
| 页面底色 | `#11151B` | `MHColorPageDark` |
| 卡片 / 列表行 | `#1B212C` | `MHColorCardDark` |
| 列表行选中 | `#242D3C` | `MHColorCardSelected` |
| 次级引用（摘录 / 章节块） | `#151B24` | `MHColorQuoteDark` |
| 边框与分割线 | `#293241` | `MHColorBorderDark` |
| 主标题 | `#F1F5F9` | `MHColorTextTitle` |
| 正文 | `#DCE3EC` | `MHColorTextBody` |
| 次要 / 摘要 | `#94A3B8` | `MHColorTextMuted` |
| 主题蓝 | `#38BDF8` | `MHColorAccent` |
| 主按钮渐变 | `#2563EB → #1D4ED8` | `MHColorBlue` → `MHColorBlueDark` |

全部 CoreGraphics 烘焙，cell 与所有子 label `opaque = YES` 且底色与父容器一致。

### iOS 6 分组表的浅灰条纹必须用 backgroundView 压

设置页用的是 `UITableViewStyleGrouped`，iOS 6 会在分组之间画一条接近白的浅灰条纹。
**只改 `backgroundColor` 压不掉它**，必须同时把 `backgroundView` 换成深色块：

```objc
// MHStyle +applyDarkThemeToTableView:grouped:
if (grouped) {
    UIView *bg = [[UIView alloc] initWithFrame:tableView.bounds];
    bg.opaque = YES;
    bg.backgroundColor = MHColorPageDark;
    tableView.backgroundView = bg;
}
```

section header/footer 的文字也要在 `willDisplayHeaderView:` / `willDisplayFooterView:`
里显式刷成 `#94A3B8`——系统默认的深灰在深底上几乎看不清。

---

## Tab 1｜早报首页（终版：两张舒展大卡片）

首页只负责「看天气」和「听早报」。**底部两个按钮已全部迁走**：

| 原按钮 | 迁到哪 |
| :-- | :-- |
| 阅读完整播报稿 | **资讯页导航栏右上角**「播报稿」 |
| 重生成今日早报 | **设置页「维护」分组**最后一行 |

纵向几何（可用 367pt = 480 − 20 状态栏 − 44 导航 − 49 TabBar）：

| 区块 | y | h | 范围 |
| :-- | --: | --: | :-- |
| 顶部留白 | | | 0..16 |
| **Card 1 天气主卡** | 16 | 144 | 16..160 |
| 卡片间距 | | | 160..176 |
| **Card 2 播放器卡** | 176 | 172 | 176..348 |
| 底部留白 | | | 348..367 |

**总底边 348pt ≤ 351pt**，零滚动、零拥挤。

### Card 1 天气卡内部（卡高 144）

```
Row 1  y=14  h=20   →  14..34    左：深圳 · 12月10日(15pt)   右：晴间多云(15pt)
Row 2  y=40  h=46   →  40..86    左：19.3°(40pt 粗体)        右：15~23° · 降水 69%
分割线  y=92  h=1   →  92..93    #293241，左右缩进 14pt
Row 3  y=99  h=36   →  99..135   通栏 2 行穿衣/带伞建议(14.5pt)
```

**这条分割线是修掉「文字重叠」的关键。** 上一版温度 40pt 落在 y=34..72、
建议区在 y=54..94，两块直接叠在一起（真机截图上「19.3°」压在「建议长袖加薄外套」上面）。
现在用一条物理隔离线把「温度区」和「建议区」彻底分开，四块两两不交叠。

左右两块宽度也算死了：`innerW = 296 - 28 = 268`，行 1 是 `150 + 112 = 262`（留 6pt 空隙），
行 2 温度占 128pt、右侧从 148 起 —— 都不交叠。

### Card 2 播放器卡内部（卡高 172）

```
Row 1  y=18   h=46  →  18..64    左：今日科技早报(20pt) + 12-10 · 785 字(14pt)   右：1.0x 胶囊
Row 2  y=76   h=56  →  76..132   左：56×56pt 圆钮   右：滑块 + 0:00 / 2:27(14.5pt 等宽)
Row 3  y=140  h=20  → 140..160   ● 已离线 1.1 MB（整行，宽 253pt）
```

**Row 3 独立成整行**是修掉缓存状态截断的关键。上一版这个 label 只有 88pt 宽，
真机截成「已离线 1.1...」。现在给到 253pt，实测文本只需 90pt。

---

## Tab 2｜资讯列表（暗黑 + 放大字号）

- **修复 TabBar 标题被覆盖**：只设 `self.navigationItem.title = @"资讯 · 10 条"`，
  **不动 `self.title`**（它同时是 UITabBarItem 的标题来源，改了底栏就被撑成
  「资讯 · 10 条」）。底栏恒为简洁的 `资讯`。
- `rowHeight = 108pt`，cell 底色 `#1B212C`，底部分割线 `#293241`，左侧保留 3pt 分类亮色竖条。
- 字号全面放大：分类/来源 **12pt**、标题 **16pt 粗体 `#F1F5F9`**（2 行）、
  摘要 **13.5pt `#94A3B8`**（2 行，底部留 10pt 余白）。

## 资讯详情页（暗黑 + 真实 detail/source_content）

页面 `#11151B`，左右 16pt。分类胶囊 + 日期来源(13pt)；标题 **19pt 粗体 `#F8FAFC`** + 6pt 行距；
「核心解读」卡（`#1B212C` + `#293241` 描边）：小标 12.5pt `#38BDF8` + `item.detail` **15.5pt `#DCE3EC` + 7pt 行距**；
「原信源摘录」卡（`#151B24` + 左侧 3pt `#38BDF8` 竖线）：**14pt `#94A3B8` + 6pt 行距**；
底部左「打开原文」（`#1B212C` + `#334155` 描边白字 15pt）/ 右「收听今日早报」（蓝渐变白字 15pt 粗体）。

> **后端已落盘**（2026-12-10 19:20 起）：`items[]` 现在带
> `detail`（实测 244~255 字）、`source_content`（60~497 字）、`source`、`published_at`。
> 真机断言已验到真实渲染：`detail=255 渲染=255`、`src=497 渲染=497`。

## 播报稿页（暗黑杂志卡片）

背景 `#11151B`；顶部信息卡与四段正文卡全部 `#1B212C` + `#293241` 描边（左侧 3pt 蓝竖条）；
章节眉标 **13.5pt 粗体 `#38BDF8`**，正文 **16.5pt `#DCE3EC` + 8pt 行距**，
与底部 48pt `#151A22` 迷你播放条浑然一体。

## 往期早报页 & 设置页（暗黑）

彻底替换 iOS 6 默认浅灰条纹与白底 Grouped Table：
`#11151B` 背景 + `#1B212C` 行底色 + `#293241` 分割线 + `#F1F5F9` / `#94A3B8` 文字。
行内分割线是自绘的 1px `UIView`（最后一行不画），系统 separator 已关闭。

---

## 4-Tab 架构

| # | Tab | 职责 |
| - | :-- | :-- |
| 0 | **早报** | 纯粹的每日收听与总览中心（3 块组件） |
| 1 | **资讯** | 独立的全屏文字阅读页 |
| 2 | **闹钟** | 早报闹钟设定 + 床头模式入口 |
| 3 | **监控** | 云主机 / Docker 实时监控 |

Tab 图标全部是 **CoreGraphics 手绘 30×30pt 线框**（早报=报纸 / 资讯=文档堆 / 闹钟=表盘 / 监控=心电图）。
导航栏按钮 tintColor 是**深岩灰 `#273140`**（`MHColorNavButton`），不是刺眼的默认亮天蓝。

---

## 本轮修掉的两个真机 Bug

### Bug 1：首页右上角刷新按钮点击无反应

三个叠加原因：

1. 按钮是 `initWithBarButtonSystemItem:` 一次性建的，点下去没有任何视觉变化；
2. `MHDataStore` 在 `_briefingLoading` 时**直接 return**，用户连点或首次请求还没回来时完全无感；
3. 请求结束无论成功失败都没有任何 UI 反馈 —— 这就是「无反应」。

修法（`BriefingViewController -refreshTapped:`）：

- 点下去立刻把右栏按钮换成 `UIActivityIndicatorView` 并禁用；
- `force = YES` 时 `MHDataStore` **显式传 nil 的 If-None-Match**，确保一定拿到 200 全量，
  而不是被 304 打发（手动刷新必须真的问到服务端）；
- 同时刷早报 + 归档，两个都回来才收尾；
- 结束**必定**弹 `MHToast`：`早报已更新` / `已是最新早报` / `刷新失败：<原因>`，禁止静默。

新增 `MHRefreshCompletion` 回调（`Updated` / `NotModified` / `Failed` / `Busy`），
请求在飞时到达的 completion 会挂进 pending，等当前请求结束一起回调 —— 点两次一定收到两次反馈。

### Bug 2：床头时钟上下被裁切 & 顶部天气右侧截断

**根因不是字号，是布局时机**：`viewDidLoad` 里拿到的 `self.view.bounds` 是**竖屏 320×480**，
所有 y 都按 480 高算。转成横屏 480×320 后，`autoresizingMask` 的 `FlexibleHeight`
把 clockLabel 的高度也压掉了 160pt，直接夹到 0 —— 88pt 大字只剩中间一条。

修法：新增 `viewDidLayoutSubviews`，用**真实**横屏 bounds 重排：

- 时钟高度 `>= max(120, ceilf(font.lineHeight) + 16)`（88pt Courier-Bold 的 lineHeight 实测 101，实际取 120）；
- 时钟垂直居中，`y = (h - clockH) / 2`；
- 天气行放宽到 290pt（480 屏减去右侧闹钟与退出键后的实际最大值），并改紧凑格式
  `12月10日 周四 · 晴间多云 20.4° (15~23°)`；闹钟文字收成 `闹钟 07:20`（日期不重复写）；
- 时钟刻意**不给** `FlexibleHeight`，不再让 autoresizing 猜尺寸。

真机实测：`height=120.0 lineHeight=101.0 frame={{0, 100}, {480, 120}}`，
天气 `labelW=290.0 textW=252.0` —— 上下留白各 100pt，温度完整显示。

---

## 新版详情页 / 播报稿页

**资讯详情**（`BriefingDetailViewController`）：`UIScrollView` + 暖白纸面 `#F7F5F0`，左右 16pt 留白。

- 顶栏：分类胶囊 + 信源域名 + 发布时间
- 标题：18pt 粗体 `#0F172A` + `NSAttributedString` 5pt 行距
- **核心解读卡片**（纯白圆角）：渲染 `item.detail`；旧数据没有 `detail` 时回退 `summary`，
  永不出现空页面（`-[MHBriefingItem bodyText]` 保证非 nil）
- **原信源摘录卡片**（浅暖灰 `#ECEAE3` + 左侧 3pt 竖线）：`item.sourceContent` 非空才显示，
  13.5pt + 5pt 行距，并做 HTML 标签 / 实体 / 连续空白清洗
- 底部：左「复制原文链接」（写 `UIPasteboard` + `MHToast` 提示已复制）、右「收听今日早报」

> **后端契约现状**：`/api/v1/briefing/latest` 目前只下发
> `items[].{title, summary, category, url}`，**没有 `detail` 与 `source_content`**。
> 客户端两种字段名都容忍（`detail`/`body`、`source_content`/`sourceContent`/`excerpt`），
> 缺失时按上面的降级路径走，不会出现空卡片。

**播报稿**（`BroadcastScriptViewController`）：`UIScrollView` + 逐段 `UILabel`，
**不用裸 `UITextView`**（iOS 6 没有 `textContainerInset`，靠 `contentInset` 凑的留白会跟着内容滚）。
暖白 `#F6F4EE`，左右 18pt。

- 顶部标题头卡：`2026-12-10 早报逐字稿` + `约 775 字 · 时长 2:23`
- 按 `\n\n` 拆段，每段一张独立卡片，自动识别章节眉标
  （`今日天气` / `重点速览` / `逐条详述` / `结语`，识别不出来就不配眉标，绝不硬贴）
- 正文 15.5pt + 7pt 行距（`NSAttributedString` + `NSMutableParagraphStyle`，只用 iOS 6.0 原生属性）
- 底部 48pt 深色迷你播放条 `#151A22`：顶部 2pt 进度条 + 左播放圆钮 + 中 `0:21 / 2:32` + 右 `1.0x`

---

## 播放器「0:00 / 0:00」修复

时长只从 `MHAudioPlayer.duration` 取，而那是 `AVAudioPlayer` 载入后才有的值；
用户还没点播放，播放器没载入任何文件，`duration` 恒为 0。

修法：`-[MHPlayerCardView updatePlayerState:currentTime:duration:metaDuration:]`
按 **播放器真实时长 → 服务端 `briefing.audio.durationSec` → `—:—`** 的顺序取值。
拿到 briefing 后立刻渲染，真机实测未播放时显示 `0:00 / 2:23`。

---

## 本地缓存瘦身：7 天 → 2 天

`MHLocalCacheRetentionDays = 2` / `MHLocalCacheRetentionCount = 2`（`MHConfig.h`）。

- **音频**：`-[MHAudioCache pruneKeepingLatestCount:]` 按文件名日期倒排，只留最近 2 份。
  刻意**不用文件 mtime** 判断——缓存文件都是刚下载的，mtime 全是今天，按 mtime 剪枝一个都删不掉。
- **早报 JSON**：从单文件 `briefing-latest.json` 改成 `briefing/{date}.json` 按日期分文件，
  `-[MHDataStore pruneBriefingCache]` 同样只留 2 份；启动时会把旧单文件缓存迁过去再删掉。
- 清理时机：每次 App 启动 + 每次新音频下载完成后。
- 设置页 footer 同步显示新策略。

---

## 为什么装在数据分区

设备 `/` 只剩 **约 30 MB**，而本 App 链接 LegacyNetworkKit（自带 OpenSSL 3.5.8 +
libcurl 8.23 静态库），二进制 **3.5 MB**、bundle **3.7 MB**，还叠加 iOS 6 上
`.deb` 解包需要的中转空间。因此：

- `Makefile` 里 `MorningHubIOS6_INSTALL_PATH = /var/mobile/LegacyApps`
- `layout/DEBIAN/postinst` 建软链 `ln -sfn /var/mobile/LegacyApps/MorningHubIOS6.app /Applications/MorningHubIOS6.app`，
  再把 bundle 属主改成 `mobile:mobile`，最后 `su mobile -c /usr/bin/uicache`
- `layout/DEBIAN/prerm` 卸载时清掉软链

实测装前/装后 `/` 的 Available 列 **30108 KB → 30108 KB（0 KB 增量）**。
桌面图标、`uiopen 'morninghub://'`、自测全部正常。

---

## P0 的架构错误（必须记住的教训）

P0 报告「19/19 通过」，但真机上三个 Tab 里有**两个是空白**的。原因是：

`UITabBarController` **只加载当前选中 Tab 的 `viewDidLoad`**。P0 在
`RootViewController` 里 0.4 秒后直接把请求结果 `setRow:` 到各页，而那时被选中的只有
「早报」页，闹钟/监控两页的 `self.rows` 还是 `nil`：

```objc
- (void)setRow:(NSInteger)index value:(NSString *)value color:(UIColor *)color
{
    if (index < 0 || index >= (NSInteger)[self.rows count])
        return;          // ← rows 为 nil 时 count 是 0，数据被静默丢弃
    ...
}
```

等用户切过去时 `viewDidLoad` 才创建那几行，全部是初始占位 `…`，而且**再也不会被填充**。
日志里 `monitor OK level=ok cpu=2.9 services=5 containers=2` 打得漂漂亮亮，界面就是空的。

**修法（现在的架构）**：

1. 网络结果只写进 `MHDataStore`（单例），**只发通知，不碰任何视图**
2. 每个页在 `viewWillAppear` 和通知回调里各从 store 拉一次最新值
3. 视图无论何时创建、何时被销毁重建，都能自己取到当前数据

**并且自测必须测界面**：`scripts/autotest.sh ui` 会真的把各个控制器按
`viewWillAppear`/`viewDidAppear` 跑起来，遍历所有**可见** `UILabel` 与表格 cell，
断言页面上真的有非占位文字。P0 只测网络层，所以这个 bug 完全测不出来。

---

## 门禁

`Makefile` 里四条硬门禁一条不少：

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh
```

`scripts/deb_pack.sh` 相对模板有两处本项目必需的改动：

1. 维护脚本按 `preinst/postinst/prerm/postrm` 统一置 0755
   （模板只处理 `postinst`，加了 `prerm` 后会报 `bad permissions 644`）
2. 可执行文件不再只扫 `/Applications/*.app`，而是遍历 staging 里所有 `*.app`，
   否则装在 `/var/mobile/LegacyApps` 的二进制拿不到 0755，装上也起不来

`scripts/verify.sh` 相应改成先找 `var/mobile/LegacyApps`、再回落 `/Applications`，
并且从 **control.tar.gz 里读** postinst/prerm 的权限与换行
（解包到 DrvFS 后每个文件都报 0777，读磁盘只会得到假结果）。

---

## 常用命令

从 Windows 调用一律走 `wsl -d Ubuntu-26.04-LTS -- bash <脚本>`，不要把带 `$` 的命令内联进 `wsl -c "..."`。
环境变量需要用 `WSLENV` 透传（否则 PowerShell 侧不会进到 WSL）：

```powershell
$env:DEVICE_IP="192.168.1.101"
$env:DEVICE_PW="alpine"
$env:MH_BASE_URL="https://example.invalid"
$env:MH_API_KEY="<你的 key>"
$env:WSLENV="DEVICE_IP/u:DEVICE_PW/u:MH_BASE_URL/u:MH_API_KEY/u:MH_AUTOTEST/u"
```

| 目的 | 命令 |
| :-- | :-- |
| 写配置到设备 | `bash scripts/push_config.sh` |
| 构建（自测包） | `MH_AUTOTEST=1 bash scripts/build.sh` |
| 静态门禁 | `bash scripts/verify.sh` |
| 装机 + 记录磁盘变化 | `bash scripts/install.sh` |
| P0 真机自测 | `bash scripts/autotest.sh p0` |
| UI 回归（各页有内容） | `bash scripts/autotest.sh ui` |
| P1 音频全链路 | `bash scripts/autotest.sh p1` |
| P2 床头/闹钟/内存 | `bash scripts/autotest.sh p2` |
| P3 视觉回归（布局/刷新/4-Tab/详情/缓存） | `bash scripts/autotest.sh p3` |
| P4 全暗黑验收（暗黑一致性/无溢出/TabBar/详情数据） | `bash scripts/autotest.sh p4` |
| **P5 首页减法验收（零重叠/不截断/入口迁移）** | `bash scripts/autotest.sh p5` |
| 收齐 P0 证据 | `bash scripts/p0_evidence.sh` |
| 秒级热替换 | `bash scripts/dev.sh`（直接替换数据分区那份二进制） |
| 拉回真机截图 | `bash scripts/pull_screens.sh 0187 0192` |
| LF 检查 / 修正 | `bash scripts/fix_lines.sh` |

---

## 配置（零手敲）

`scripts/push_config.sh` 从环境变量 `MH_BASE_URL` / `MH_API_KEY`（或工程内已 gitignore 的
`.mh_secrets`）生成 plist，`scp` 到设备并 `chmod 0600 / chown mobile`。
**密钥不进 Git、不写进二进制、不出现在命令行参数里。**

App 侧由 `MHConfig` 读写同一份文件；文件不存在时自动写默认值（`apiKey` 为空）。

```text
baseURL             https://example.invalid
apiKey              （push_config.sh 写入）
monitorIntervalSec  30
alarmConfig         { enabled, hour, minute, weekdays, fadeIn }
```

---

## 网络层

全部请求经 `MHAPI` 走 **LegacyNetworkKit**（`LNKClient`），严禁回退 `NSURLConnection`：

- 统一注入 `User-Agent: MorningHub-iOS6/1.0` 与 `X-API-Key`
- `requestForPath:` 是唯一出口，非 `https://` 的 baseURL 直接返回空 URL 并以
  `MHAPIErrorCodeInsecureURL` 失败，不做明文降级
- `If-None-Match` 命中 `304` 时返回 `notModified=YES` 且不解析 body
- `downloadAudioForDate:` 走 `LNKClient downloadRequest:toPath:resumeFrom:`，
  `resumeFrom > 0` 时由库发 `Range: bytes=N-`，206 追加写 / 200 覆盖

### 实测到的后端契约偏差（需服务端确认）

| 现象 | 实测值 | 影响 |
| :-- | :-- | :-- |
| `items[]` 缺 `detail` / `source_content` | 只有 title/summary/category/url | 详情页走 summary 回退；摘录卡不显示（客户端已兼容） |
| `audio.size_bytes` 与真实文件不符 | 元信息 1144624 / 早期实测 1216931 | 断点续传若按元信息夹 offset 会收到 `416`；**以第一次下载后的本地文件大小为准** |
| 同一音频 URL 会被边缘缓存住旧内容 | 不带 `?v=` 时拿到旧文件 | 下载一律带 `?v=<sha256 前 8 位>` 破缓存 |
| `rebuild` 返回 `date: null` 且长期停在 `running` | `POST /rebuild` 后 60s 仍为 `running` | 「手动重生成」需容忍该状态并显示 |

`GET /api/v1/briefing/audio/{date}.mp3` 对越界 Range 返回 **416**（契约写的是 200 + 完整内容），
客户端已按 416 处理：先把 offset 夹到 `本地文件大小`，不使用元信息里的 `size_bytes`。

---

## 自测

三件套（skill §6）：

1. `/var/mobile/morninghub_autotest.trigger` 内容决定模式（`p0` / `config` / `ui` / `p1` / `p2` / `p3`）
2. `MHAutotest.m` 累积 `PASS/FAIL`，末尾打 `=== SUMMARY === summary: checks=N failures=M` 与 `autotest: DONE`
3. `scripts/autotest.sh` 写 trigger → `uiopen` → 轮询日志 → 比对 CrashReporter 新增

自测代码默认**剥离**（不加 `MH_AUTOTEST=1` 就不编进去），发布包里没有测试字符串。

### 真机实测结果（2026-12-10 晚，本轮）

```text
p0: checks=19 failures=0
ui: checks=9  failures=0
p1: checks=17 failures=0
p2: checks=12 failures=0
p3: checks=43 failures=0
p4: checks=23 failures=0   ← 全暗黑 / 首页无溢出 / TabBar 标题 / 详情数据
p5: checks=13 failures=0   ← 首页零重叠 / 缓存不截断 / 入口迁移
```

**P5 的三类硬断言（本轮新增）：**

```text
PASS P5 首页：天气卡 内可见元素两两不重叠 5 个元素，零重叠
PASS P5 首页：播放器卡 内可见元素两两不重叠 7 个元素，零重叠
PASS P5 首页：两张卡片互不重叠 天气 maxY=160 播放器 minY=176
PASS P5 首页：缓存状态不截断（渲染宽度 <= label 宽度） text=已离线 1.1 MB need=90.0 width=253.0 省略号=0
PASS P5 首页：底部「阅读完整播报稿」按钮已移除
PASS P5 首页：底部「重生成」按钮已移除
PASS P5 首页：总底边 <= 351pt（零拥挤） maxBottom=348.0
PASS P5 迁移：资讯页右上角有「播报稿」入口且已绑定 title=播报稿 action=openBroadcastScript:
PASS P5 迁移：点「播报稿」能 push 到播报稿页 stack=2 top=BroadcastScriptViewController
PASS P5 迁移：设置页「维护」分组有「重新生成今日早报」 3 行：清理音频缓存 | 连通性自检 | 重新生成今日早报
PASS P5 迁移：「重新生成」排在维护分组最后
```

**零重叠断言的做法**：递归收集卡片内所有「可见且有内容」的 label / button / slider / progressView，
两两 `CGRectIntersectsRect`（各内缩 0.5pt 容差，紧贴不算重叠）。
空 label、背景 `UIImageView`、装饰 `UIView` 不参与——它们本来就是互相覆盖的。

> 这条断言第一版就抓到了真问题：天气卡 Row1 的左右两块（`{14,14,170,20}` 与 `{162,14,120,20}`）
> 宽度和 290 > 可用 268，实际交叠 22pt。虽然文字视觉上没挨上，但边界框确实打架了。

> **自测包 vs 发布包**：自测代码默认剥离（不加 `MH_AUTOTEST=1` 就不编进去）。
> 所以**跑自测必须用 `make package FINALPACKAGE=1 MH_AUTOTEST=1` 装出来的包**；
> 验收用的发布包（不带 `MH_AUTOTEST`）里 `autotest: DONE` 永远不会出现，
> 用 `autotest.sh` 去测它会一律「失败或未完成」——那是预期行为，不是回归。
> 顺序：自测包跑完全部模式 → 重新打发布包 → 装发布包 → 人工截图验收。
> 判断依据：日志里有没有 `autotest trigger accepted: <mode>`。

**P3 是本轮新增的视觉验收回归，覆盖验收要求的三类硬断言：**

```text
PASS P3 床头：时钟高度 >= 字体行高（不再上下裁切） height=120.0 lineHeight=101.0 frame={{0, 100}, {480, 120}}
PASS P3 床头：时钟高度 >= 120pt 120.0
PASS P3 床头：时钟完整落在 320pt 屏内 y=100.0 maxY=220.0 screenH=320.0
PASS P3 床头：时钟垂直居中（上下留白差 < 40pt） top=100.0 bottom=100.0
PASS P3 床头：天气 label 宽度 > 文本渲染宽度 labelW=290.0 textW=252.0 text=12月10日 周四 · 晴间多云 20.4° (15~23°)
PASS P3 床头：时钟字号 88pt 88.0pt
PASS P3 刷新：右上角有按钮且 target/action 已绑定 title=刷新 action=refreshTapped: target=BriefingViewController
PASS P3 刷新：点击后立刻进入 loading 状态 briefingLoading=1
PASS P3 刷新：点击后右上角换成转圈指示器 UIActivityIndicatorView
PASS P3 刷新：请求结束有明确反馈（非静默） 早报已更新
PASS P3 刷新：反馈文案明确（已更新/已是最新/失败原因） 早报已更新
PASS P3 刷新：请求结束后按钮已恢复 刷新
PASS P3 刷新：force 绕过 ETag（未被 304 打发） 早报已更新
PASS P3 4-Tab：Tab 数量为 4 count=4
PASS P3 4-Tab：顺序为 早报/资讯/闹钟/监控 早报,资讯,闹钟,监控
PASS P3 4-Tab：4 个 Tab 图标都能画出 30x30pt（含新增「资讯」） [早报 30x30] [资讯 30x30] [闹钟 30x30] [监控 30x30]
PASS P3 4-Tab：TabBar 有 4 个 item 4
PASS UI 早报 页有真实内容 labels=21 ...
PASS UI 资讯 页有真实内容 labels=19 ...
PASS UI 闹钟 页有真实内容 labels=15 ...
PASS UI 监控 页有真实内容 labels=33 ...
PASS P3 播放器：今日有音频元信息与时长 duration=143.0
PASS P3 播放器：未播放前总时长不为 0:00 0:00 / 2:23
PASS P3 详情：bodyText 非空（detail 缺失时回退 summary） detail=0 summary=33 body=33
PASS P3 详情：页面渲染出正文（非空页） 33 字：雷神科技将参加 CES 2027，展示电竞与 AI 算力硬件布局。
PASS P3 详情：正文出现在可见 label 里 labels=7
PASS P3 详情：sourceContent 为空时不渲染摘录卡（无空卡片）
PASS P3 详情：底部有「复制原文链接」与「收听今日早报」
PASS P3 播报稿：有播报稿文本 775 字
PASS P3 播报稿：按 \n\n 拆成多段（>= 3 段） 4 段
PASS P3 播报稿：识别出「今日天气」「重点速览」眉标 今日天气,重点速览,逐条详述,结语
PASS P3 播报稿：底部是 48pt 迷你播放条 {{0, 432}, {320, 48}}
PASS P3 播报稿：迷你条显示真实时长（非 0:00/0:00） 0:00 / 2:23
PASS P3 监控：2x2 磁贴文本无省略号截断 检查 16 个 label 无省略号
PASS P3 监控：磁贴文本宽度不溢出 16 个 全部装得下
PASS P3 缓存：音频只保留最近 2 份 removed=3 remain=1
PASS P3 缓存：最旧的两份音频已删除
PASS P3 缓存：早报 JSON 只保留最近 2 份 removed=2 remain=2
PASS P3 缓存：保留周期常量 == 2 天 days=2 count=2
=== SUMMARY === summary: checks=39 failures=0
autotest: DONE
```

### 自测自身修掉的四个坑（写测试时踩的，记下来别再犯）

1. **`it.image` 在 iOS 6 上恒为 nil**：调用 `setFinishedSelectedImage:withFinishedUnselectedImage:`
   之后两张图存在私有槽位，公开的 `image` / `selectedImage`（后者根本不存在）都读不到。
   断言要直接调 `MHStyle` 把图画出来验尺寸。
2. **`HH:mm` 的冒号在 index 2**，不是 1（写错就永远找不到时钟 label）。
3. **不带 `?v=` 的下载会拿到 CDN 旧文件**，导致「完整下载 1216931 / 续传后 1144624」被误判成续传失败。
   测试的基线下载也必须传 `meta`。
4. **亮度断言不能用绝对值**：上一次跑床头模式若被打断没走到 `viewWillDisappear`，
   亮度会停在 0.30，`b > 0.31` 就永远失败。改成「退出后回到进入前的值」。
5. **RSS 阈值单位**：`MHRSSBytes()` 返回字节，`3 * 1024` 是 3KB 不是 3MB，旧断言标着「<3MB」实际在卡 3KB。

---

## 验收数据（本轮）

| 指标 | 值 |
| :-- | :-- |
| `/` Available 装前 → 装后 | 30108 KB → 30108 KB（**0 KB 增量**） |
| `/var` Available 装前 → 装后 | 2105576 KB → 2106452 KB |
| 二进制体积 | 3676336 B（**3590 KB / 3.5 MB**） |
| app bundle | 3.7 MB |
| `.deb` | 2.0 MB（gzip） |
| verify.sh | 五项全绿 + postinst/prerm 0755 + LF 全 0 |
| 自测 | p0=19 / ui=9 / p1=17 / p2=12 / p3=39，全部 failures=0 |
| CrashReporter | 无新增 |

---

## 后续阶段

- **P4**：`mh_alarmd` 越狱 helper（`launchd` 定时），锁屏后台播报
- **待服务端**：`items[].detail` 与 `source_content` 落库后，详情页会自动升级为完整解读 + 原文摘录
  （客户端已实现，无需再改）

