# RetroRadio v1.2.0 架构审查与 TuningLab 融合设计方案

> **状态标注**：本提案**已于 `v1.2.0` / `v1.2.1` 完整实现并封版**（`suite=all` **90/90 PASS**，详见 [README.md](../README.md) 与 [evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md](../evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md)）。以下内容保留作为历史设计决策记录。

> **文档性质**：只读架构审查与产品/技术融合设计提案（供评审拍板）。本轮未修改 `RetroRadio-ios6/`、`TuningLab/`、`WaveAtlas/`、`LegacyNetworkKit/` 中的任何源码、plist、Makefile 或资源文件。
>
> **基线版本**：`RetroRadio-ios6` `v1.1.1`（`CFBundleVersion=7`，真机 `suite=all` **84/84**，横屏 20 次切台峰值 RSS **47.40–49.06 MB**，硬红线 **≤ 55 MB**）；`TuningLab` `v0.1.0`（4 模式 `suite=all` **10/10**，4 模式全轮切峰值 RSS **32.15 MB**，89 次速率采样 `zeroRate=0`）。
>
> **目标设备**：iPhone 4s（`iPhone4,1` / iOS 6.1.3 / `armv7` / A5 双核 / 512 MB RAM / `320×480 pt @2x`）。

---

## 一、原项目（`RetroRadio-ios6`）现有交互与数据全景盘点

### 1.1 现有导航树与核心页面路径

```text
UIWindow (320×480 pt, Portrait)
└── RRMainTabBarController (TabBar 49pt + 悬浮 RRMiniPlayerBar 46pt)
    ├── Tab 0 [发现] UINavigationController (NavBar 44pt)
    │   └── RRDiscoverViewController
    │       ├── UISegmentedControl: 精选 | 华语 | 热门 | 标签(UIActionSheet)
    │       ├── 华语子分类横向条 (全部/音乐/新闻/交通/经济/文艺/...)
    │       └── UITableView (rowHeight=56pt, 静态目录 + Radio Browser 在线目录)
    ├── Tab 1 [收藏] UINavigationController
    │   └── RRFavoritesViewController (星标电台 | 最近收听, + 手动添加/导入 M3U)
    ├── Tab 2 [搜索] UINavigationController
    │   └── RRSearchViewController (UISearchBar 0.5s防抖 + 分页 30 条/页)
    ├── Tab 3 [设置] UINavigationController
    │   └── RRSettingsViewController (定时停播 / 节点 / 已验证过滤 / M3U / 缓存诊断)
    │       └── RRNodeProbeViewController (并发测速、LED延迟条、一键切换节点)
    └── [模态] RRNowPlayingViewController (点击 RRMiniPlayerBar 弹出)
        ├── 正面: 胡桃木收音机 + 可拖拽调谐针 + 5格真实音频电平表 + 遥测行 + 播放底栏
        ├── 翻面: 3D 翻面封面卡 (ALBUM ART / STATION COVER / RETRO VINYL)
        └── 右下角 20×20pt 全屏展开按钮
            └── [模态横屏 480×320pt] RRLandscapeRadioViewController
                └── 4 皮肤预烘焙切换: 01 Marantz / 02 WalnutTube / 03 Braun / 04 Shortwave
```

### 1.2 「发现页」与 `TuningLab` 新交互的重叠与冲突矩阵

| 现有「发现页」能力 | `TuningLab` 对应模式 | 关系判定 | 风险/冲突 |
| :--- | :--- | :--- | :--- |
| `精选`（96 台种子列表） | Mode C `此刻精选` 卡带 + Mode A `全球音乐/国家总台` | **高度重叠** | 若并存两套精选入口，用户不知从哪听推荐台；列表形式浪费了已打通的 HTTPS/ICO 高清封面链路 |
| `华语`（400 台本地目录 + 11 分类条） | Mode B `中国地图`（34 省 1,336 台）+ Mode A 华北/华东/华南/中西部波段 + Mode C `家乡台/交通/新闻` | **严重偏科 vs 维度互补** | 原 `chinese_catalog.json` 缺广东/天津/安徽等大省，但「按分类（音乐/新闻/交通）」筛选比单纯按省找台更直接 |
| `热门`（Radio Browser 在线 Top 30） | Mode D `世界地图` 全球精选（20 台）与 23 国（580 台） | **部分重叠** | 在线 `热门` 支持动态发现新台（保留价值高），而 `世界地图` 解决「按国家/洲探索」的离线秒开体验 |
| `标签`（`jazz/news/classical/rock/pop/ambient`） | Mode C `深夜爵士 / 新闻时事 / 古典轻音` | **高度重叠** | 现有 `UIActionSheet` 弹窗操作干瘪，升级为情绪场景卡带体验显著更优，但需保留在线按标签拉取更多台的能力 |

> **顺手发现的代码死分支**：`RRDiscoverViewController.m` 的 `reloadCurrentSegment` 中，`if (chineseTab)` 分支已直接 `return`，导致文件后半段的 `if (idx == 1) [api fetchChineseStationsWithLimit:30 ...]` 永远不可达。合入 v1.2 时应一并清理。

### 1.3 四份电台数据集精确盘点与合并方案

实测脚本对 4 份 JSON 做规范化 URL 去重（去除协议头 `http://`/`https://` 与尾 `/`）：

| 数据集 | 字节数 | 条目数 | 唯一 URL | 非 HLS 占比 | 有 Favicon 占比 | 地域覆盖 |
| :--- | ---: | ---: | ---: | ---: | ---: | :--- |
| `RetroRadio/Resources/seed_stations.json` | 49,911 B | 96 | 93 | 15.6% (15) | 40.6% (39) | CN 89 + US 5 + IT 1 + CH 1 |
| `RetroRadio/Resources/chinese_catalog.json` | 169,445 B | 400 | 394 | 22.0% (88) | 43.5% (174) | 仅 18 省，**46 条未归类，广东仅 1 / 天津 2 / 安徽 1** |
| `TuningLab/Resources/stations.json` | 367,436 B | 1,336 | 1,330 | 37.2% (497) | 55.4% (740) | **34 省全覆盖**（最少 3 / 最多 128，广东 62 / 安徽 46）+ 12 国家总台 |
| `TuningLab/Resources/world_stations.json` | 226,894 B | 580 | 579 | **98.1% (569)** | **95.3% (553)** | **6 大洲 23 国**（0 空白国）+ 20 跨洲精选 |

- **交叉重合度**：`seed ∩ chinese_catalog = 46`、`seed ∩ tl_cn = 83`、`chinese_catalog ∩ tl_cn = 254`、`tl_cn ∩ tl_w = 44`、`seed ∩ tl_w = 16`；**四份并集共 1,983 条唯一流**。
- **合并与防重复解析方案**：
  1. **构建期离线合并为单一 `Resources/catalog_cn.json`（替代旧 `chinese_catalog.json` + `stations.json` 双份）**：保留 `seed_stations.json` 精选置顶权重（`priority=3`），合入 `chinese_catalog` 独有的 140 条台（补齐分类与历史收藏兼容性），再合入 `tl_cn` 完整 34 省 1,336 台；按「规范化 URL 去重 → 同省同名去重 → **快流优先排序（非 HLS 直连 > `xmcdn`/`qingting`/`ngcdn` > `lhttp.qtfm.cn`/`satellitepull`）**」。单文件字段短键化（`id/n/u/f/p/c/k/b/t/h`）后预估仅 **~320 KB**（解压后总条数约 1,450，**不再同时解析两份中文库**）。
  2. **保留精简 `seed_stations.json`（≤ 60 KB）**：仅供冷启动秒开、离线兜底与既有自测用例兼容（`seed_stations` 里部分历史断言依赖它）。
  3. **独立 `Resources/world_stations.json`（226 KB）按需懒加载**：启动时不读取、不创建 `RRStation` 对象，仅当用户首次切入「世界地图」时解析；收到系统内存警告且不在世界地图页时直接释放内存字典，回到该页时再重新加载（解析仅耗时 ~40 ms）。

### 1.4 队列联动机制核对（发现既有架构隐患！）

审查 `RRAudioEngine.m`、`RRNowPlayingViewController.m` 与 `RRLandscapeRadioViewController.m` 后发现一处**真实存在的队列失步问题**：

- `RRAudioEngine` 本身已支持完整动态队列：`playStation:inPlaylist:` 会更新 `self.playlist` 与 `self.currentPlaylistIndex`，`playNext` / `playPrevious` 及锁屏线控 `UIEventSubtypeRemoteControl*` 均正确围绕 `self.playlist` 循环切台。
- **隐患所在**：
  - `RRNowPlayingViewController.m:816-831` 的拖拽调谐针 `onDialPan:` **硬编码了 `seedStations`**，忽略了 `engine.playlist`；
  - `RRLandscapeRadioViewController.m:1860-1915` 的 `currentSeedIndex` / `stationProgress` / `stepStationBy:` **同样硬编码了 `seedStations`**。
- **后果**：若用户从「广东 62 台」「英国 25 台」「深夜爵士」起播，点「上一台/下一台」会留在当前队列，但一拖调谐针或拨动横屏飞轮就会**瞬间跳回 `seedStations` 覆盖掉原队列**！
- **v1.2 修复方案**：在 `RRAudioEngine` 新增统一只读方法 `- (NSArray *)activeTuningPlaylist;`（优先返回 `self.playlist`，为空时兜底 `RRStationStore.seedStations`），并同步改造：
  1. `RRNowPlayingViewController`（`onDialPan:` / `syncNeedleToStation`）绑定 `activeTuningPlaylist`；
  2. `RRLandscapeRadioViewController`（`currentSeedIndex` 改为 `currentPlaylistIndex`、`stationProgress`、`stepStationBy:`、短波 `M1–M6` 维持收藏直达不变）；
  3. 新合入的地图、波段滚轮、场景卡带在起播时**一律调用 `playStation:inPlaylist:`**（如广东列表、英国列表、当前波段列表、当前场景卡片列表），并在 `RRAudioEngine` 增设 `playlistTitle` 属性（如 `"广东 · 62台"` / `"欧洲 · 英国"` / `"深夜爵士"`），让竖屏/横屏播放页标题副标可直观显示当前所处频道队列。

---

## 二、地图的显示效果与交互深度优化方案（重点）

> 严守硬约束：**0 OpenGL ES、0 在线离屏阴影（禁止 `cornerRadius + masksToBounds + shadowOpacity` 叠加）、纯 `CGContext` 离线预烘焙 `@2x` 底图 + GPU `CGAffineTransform` + 低频 Core Animation。**

### 2.1 统一「世界 ↔ 中国」单入口电波地图（双向无缝下钻）

取消 POC 里割裂的「中国地图 / 世界地图」双顶部标签，合并为**单一「电波地图」沉浸控制器 `RRWaveMapViewController`**，内部维护 4 级连续空间状态机：

```text
[Level 0: 世界 6 大洲全景]
    │ 点大洲胶囊 / 陆地多边形
    ▼
[Level 1: 大洲放大 (2~6 国家)]
    ├── 点英国/日本/美国等 ──► 刷新抽屉 + 金色信标 + 点台即播
    └── 点「中国」 ──► (自动无缝切换底图至中国 34 省，0.35s 交叉淡入 + 缩放)
                          ▼
               [Level 2: 中国 7 大区全景]  ◄── 左上「← 世界」随时退回 Level 1/0
                          │ 点大区胶囊 / 陆地多边形
                          ▼
               [Level 3: 中国大区放大 (3~8 省)] ── 点省高亮矢量轮廓 + 刷新抽屉
```

- **状态记忆**：`RRPreferences` 新增 `lastMapScope`（`0=中国 / 1=世界`）、`lastMapRegion`、`lastMapProvinceOrCountry`（持久化到 `preferences.plist`），下次打开「电波地图」直接回到用户上次停留的位置（冷启动默认中国 7 大区，符合中文用户主场景，右上常驻一枚醒目金属切换钮 `世界 ⇄`）。
- **底图互斥鉄律**：世界底图 `world_map_base@2x.png` 与中国底图 `map_base@2x.png` **严格单活**——从世界下钻中国时，完成 `0.32s` 过渡动画的 completion 回调里立即将旧 `worldMapImage` 置 `nil` 并释放！

### 2.2 向 `RetroRadio` iOS 6 拟物美学靠拢的视觉精修

对比当前 `TuningLab` 偏扁平冷蓝的极简风，`RetroRadio` 的核心气质是 **「胡桃木 / 黄铜 / 拉丝暗金属 / 暖琥珀背光玻璃」**。v1.2 电波地图改造方案：

| 视觉要素 | `TuningLab` POC 现状 | v1.2 融合精修方案（纯 `CGContext` 离线预烘焙 + 低开销 CA） |
| :--- | :--- | :--- |
| 海洋底色与氛围 | 纯深蓝径向微渐变 `#0F1722` | 深海靛蓝 + 暗角径向晕影（`r0=0` 防针孔黑斑！）+ 极淡航海罗盘玫瑰十字星水印（右下/左下角 `alpha 0.08`），像经典短波电台室墙上的复古航空频谱挂图 |
| 陆地与海岸线 | 单色纯平填充 + 1px 描边 | 低饱和青灰/蓝灰/暖板岩大区/大洲微差 + **双层离线海岸线**（外扩 2px `alpha 0.14` 浅青微光 + 1px 清晰边界 `#4E7494`）模拟微亮灯箱地图 |
| 地图视口外框 | 无边框直贴黑底 | 顶/左/右/下预烘焙 **1px 黄铜内嵌细线 + 顶部 8pt 暗色内凹投影渐变条 + 微弱 45° 玻璃反光带**（离线叠图，零离屏渲染），与竖屏胡桃木收音机玻璃窗语言统一 |
| 标签胶囊 | 扁平纯色圆角按钮 | 预烘焙 **iOS 6 经典微渐变金属胶囊图**（深钢蓝高光顶边 `1px white 0.25` + 暗底），选中态切换为 **拉丝琥珀金 `#E5A93C` + 深棕粗体字**；大区/省/国台数用右侧极淡等宽数字徽标呈现 |
| 正在播放信标 | 中国无信标、世界仅选中时亮 | **全局联动**：只要当前 `RRAudioEngine.currentStation` 所属省/国位于当前可视地图内，就在其锚点亮起 **琥珀发光信标 + 轻柔扩散波纹**（`CABasicAnimation` `scale 0.45→1.6` + `opacity 0.9→0`，1.8s 慢呼吸，**非活跃页/后台立即移除动画**，CPU 几乎 0%） |
| 左上角提示文案 | 直接透明叠字（在北美陆地上对比略弱） | 增加深色半透明圆角托底胶囊（`#0B121B alpha 0.72`），在任何陆地/海洋背景上清晰锐利 |

### 2.3 地图交互手感升级（解决「只能点胶囊、不能点陆地」）

1. **多边形陆地命中 + 胶囊双触发**：
   - 中国地图已有 34 省 `rings`，点空白先做 `bbox` 粗筛再做 Ray-Casting `pointInRings:`，直接命中对应大区（Level 2）或省份（Level 3）。
   - 世界地图的 `prepare_world_assets.py` 补充精简版 **6 大洲合并粗轮廓 & 23 国（除香港/新加坡等微岛）bbox/simplified rings** 写入 `world_map.json`（预计仅增 `~18 KB`），点击欧洲/北美/日本/澳洲任意陆地轮廓即可放大或选中国家！
   - 微小地区（香港、澳门、新加坡、台湾）使用扩大至 **`≥ 32×32 pt`** 的最近锚点热区兜底。
2. **放大后的低开销手势（零掉帧、防误触）**：
   - **单指平移 + 边界回弹**：放大至 Level 1/Level 3 后，把 `_mapTransformView` 放进一个原生 `UIScrollView`（`minimumZoomScale = 1.0`, `maximumZoomScale = 1.0`，由我们自己管理聚焦缩放后的 `contentSize` 或拦截 `UIPanGestureRecognizer` 更新平移偏移并在手势 `Ended` 时 `UIView animateWithDuration:0.25` 回弹钳制在地图边缘内）。**推荐轻量 `UIPanGestureRecognizer` + 手动边界回弹**（比嵌套 `UIScrollView` 少一层代理冲突，且能精准在拖动期间暂停信标波纹计算、同步刷新胶囊屏幕坐标）。
   - **双击聚焦 / 还原**：`UITapGestureRecognizer` `numberOfTapsRequired = 2`（单机手势 `requireGestureRecognizerToFail:` 延迟控制仅在双击启用区开启；在 Level 0/2 双击陆地直接聚焦放大，在 Level 1/3 双击空白平滑还原上一级）。
   - **轻点空白海洋退回上一级**：放大态下轻点无多边形命中的深海区域，弹回上一级（避免只靠左上角小返回钮才能退出）。
   - **拖动地图绝不误切台**：所有地图手势只改视野与选中地区列表，**仅点击底部抽屉行或「随机漫游」按钮才触发 `RRAudioEngine` 切流**。
3. **底部电台抽屉优化（兼顾大视野 + 高效选台）**：
   - 抽屉顶部 `30 pt` 双功能条：左显示 `广东 · 62台`，右放紧凑分段筛选 **`全 | 音 | 新 | 交`**（`全部/音乐/新闻/交通`，零弹窗 1 点即滤）+ **骰子图标小按钮**（随机播当前区域）。
   - **两档抽屉高度手势展开/收起**（抽屉标题条支持上滑/点击箭头切换）：
     - **标准态**（看地图优先）：地图 `~246 pt` + 抽屉 `~124 pt`（可见 2.4 行，52pt/行）；
     - **展开态**（快速挑台优先）：地图微缩保留 `~130 pt`（仍可点切地区）+ 抽屉展开至 `~240 pt`（可见 4.6 行）。

---

## 三、三种新交互与原项目的融合方案对比（`320×480 pt` 精确预算）

iPhone 4s 逻辑屏幕总高 **`480 pt`**，扣除固定状态栏 `20 pt` 后可用高度 **`460 pt`**：
- 常驻 `NavBar 44` + `TabBar 49` + `MiniBar 46` = **`139 pt`** → 内容净高仅 **`321 pt`**（无 MiniBar 时 `367 pt`）；
- **若二级页隐藏 `TabBar 49 pt`**：`NavBar 44` + `MiniBar 46` = `90 pt` → 内容净高跃升至 **`370 pt`**（无 MiniBar 时 **`416 pt`**，地图体验比 POC 的 `372 pt` 更舒展！）。

### 3.1 方案一（首选推荐）：保留 4-Tab 稳定框架 + 「发现页」三视图整合 + 「电波地图」沉浸二级页

- **现有「发现页」去留处理**：
  - `精选` → 升级为 **`卡带`** 视图（复用 Mode C 最多 5 卡复用池，直接展示高清台标/封面与复古双轮磁带机；`此刻精选 / 家乡台 / 交通路况 / 深夜爵士 / 新闻时事 / 古典轻音` 6 场景完美替代干瘪的 `UIActionSheet` 标签弹窗！）；
  - `华语` + `热门` + `标签` → 保留在 **`列表`** 视图（保留高效 56pt 列表与 Radio Browser 在线目录拉取、下拉刷新与 `全部/音乐/新闻/交通/...` 筛选，删掉死分支）；
  - 新增 **`滚轮`** 视图（整合 Mode A 暖琥珀玻璃调谐尺 + `国家总台/华北东北/华东/华南/中西部/全球音乐` 6 波段 + 盲盒「随机漫游」大按钮）；
  - **右上角 NavBar 常驻拟物地球罗盘按钮 `[地图]`**：一键 push `RRWaveMapViewController`（设置 `hidesBottomBarWhenPushed = YES`，隐藏 49pt TabBar 换取 **`370 pt`** 沉浸大地图画布！）。
- **核心优势**：不破坏老用户 4-Tab 肌肉记忆、不牺牲「搜索」一级入口、地图获得比 `TuningLab` 更大的 **`246 pt`** 地图视口、同时所有三种新交互（卡带/滚轮/地图）**零重复堆砌**！

```text
【方案一 · 发现页 (TabBar 常驻, 320×480)】       【方案一 · 电波地图沉浸页 (隐藏TabBar, 320×480)】
+----------------------------------+ 0             +----------------------------------+ 0
| Status Bar                (20pt) |               | Status Bar                (20pt) |
+----------------------------------+ 20            +----------------------------------+ 20
| [随机]     RetroRadio     [地图] | 44pt NavBar   | [←返回]   电波地图      [世界⇄]  | 44pt NavBar
+----------------------------------+ 64            +----------------------------------+ 64
|  [ 列表 ]  [ 滚轮 ]  [ 卡带 ]    | 36pt 模式条   | +------------------------------+ |
+----------------------------------+ 100           | | 提示胶囊             [总台]  | |
|                                  |               | |                              | |
|   (净高 285pt 含MiniBar /        |               | |   世界 ↔ 中国 统一拟物地图    | | 246pt
|    无MiniBar 331pt)              | 285pt         | |   (双触发/平移/双击/信标)     | | 地图视口
|   • 列表: 华语/热门/标签 + 分类条 | 主舞台        | |                              | | (展开态缩
|   • 滚轮: 玻璃窗调谐尺 + 盲盒按钮 |               | +------------------------------+ |  至 130pt)
|   • 卡带: 6场景 + 5槽复用翻页墙   |               +----------------------------------+ 310
|                                  |               | 广东·62台 [全|音|新|交] [🎲]     | 30pt 抽屉头
+----------------------------------+ 385           +----------------------------------+ 340
| RRMiniPlayerBar           (46pt) | (可隐)        | [台标] 广州汽车音乐台     [直播] | 94pt 抽屉
+----------------------------------+ 431           | [台标] 广东珠江经济台     [HLS ] | (展开态210pt)
| [发现]  [收藏]  [搜索]  [设置]   | 49pt TabBar   +----------------------------------+ 434
+----------------------------------+ 480           | RRMiniPlayerBar           (46pt) | (可隐)
                                                   +----------------------------------+ 480
```

> *注：方案一电波地图在 `MiniBar` 隐藏时净高 `416 pt`；若在地图页内将 `MiniBar` 替换为紧凑底部 `42 pt` 迷你条（复用同实例或仅缩 4pt 高度），抽屉可用高升至 `98 pt`（≈2 行完整展示），上拉展开可达 `214 pt`（4 行完整展示）。*

### 3.2 方案二（备选）：重构 4-Tab 为「发现 / 地图 / 收藏 / 设置」，搜索移入 NavBar

- **调整**：将「地图」提升为独立第 2 个 Tab，`搜索` 改为 NavBar 左/右放大镜按钮 push 弹出。
- **代价**：TabBar `49 pt` 在地图页常驻不可隐藏，地图 + 抽屉净高被压缩至 **`321 pt`**（比方案一少了 **`49 pt`**——几乎整整 1 行电台列表的高度！）；同时把原本高频的独立「搜索」Tab 藏进了二级入口，破坏了 v1.1.1 既有 Tab 架构与相关 `suite=all` UI 断言。

```text
【方案二 · 备选独立地图Tab (320×480)】
+----------------------------------+ 0
| Status Bar                (20pt) |
+----------------------------------+ 20
| [搜索]     电波地图      [世界⇄] | 44pt NavBar
+----------------------------------+ 64
|     地图视口 (仅 197pt, 偏局促)   | 197pt
+----------------------------------+ 261
| 广东·62台 [全|音|新|交] [🎲]     | 28pt 抽屉头
+----------------------------------+ 289
| 列表仅剩 96pt (<2行完整显示!)     | 96pt 抽屉
+----------------------------------+ 385
| RRMiniPlayerBar           (46pt) |
+----------------------------------+ 431
| [发现]  [地图]  [收藏]  [设置]   | 49pt TabBar
+----------------------------------+ 480
```

### 3.3 核心用户路径点击步数对比

| 用户高频场景 | 原版 `v1.1.1` | **方案一（首选推荐）** | 方案二（备选） |
| :--- | :--- | :--- | :--- |
| 找家乡台（如广东/北京） | 4–6+ 步（切华语→翻 441 行或搜索） | **3 步**（卡带→家乡台→点播，或 2 步直达地图记忆省份） | **2–3 步**（地图Tab→点省→点播） |
| 随便听听 / 盲盒漫游 | 2 步（精选随机点一行） | **2 步**（点 NavBar `[随机]`，或滚轮→随机漫游） | **2 步**（滚轮→随机漫游） |
| 听国外台（如英国/意大利） | 4 步（搜索输国家码 `GB`→等联网） | **3 步**（`[地图]`→世界/欧洲→英国→点播，离线秒开） | **3 步**（地图Tab→切世界→英国→点播） |
| 精准搜索电台 | 1 步（底栏 `[搜索]` Tab） | **1 步**（底栏 `[搜索]` Tab 完整保留） | **2 步**（先点 NavBar 放大镜） |
| 大视野地图观感 | 无 | **优秀（`370 pt` 净高，隐藏 TabBar）** | 偏局促（`321 pt` 净高，常驻 TabBar） |

**结论：强烈推荐方案一**——它在零破坏既有 4-Tab 框架和搜索体验的前提下，为「电波地图」争取到了最大的 `370–416 pt` 黄金画布，并彻底消除了 `精选/华语/热门/标签` 与 `卡带/滚轮/地图` 之间的功能冗余。

---

## 四、512 MB 内存与性能红线预算（否决级约束）

`RetroRadio v1.1.1` 在真机横屏 20 次切台压测中峰值 RSS 已达 **`47.40–49.06 MB`**（硬红线 **`≤ 55 MB`**），剩余安全余量仅 **~5.9 MB**！因此 **绝不能把 `TuningLab` 几套底图常驻内存**。

### 4.1 新增模块逐项内存增量估算

| 新增资源 / 模块 | 物理尺寸 / 数量 | 解压后峰值增量估算 | 驻留策略 |
| :--- | :--- | ---: | :--- |
| 中国地图底图 `map_base@2x.png` | `640×452 px` RGB | **~1.16 MB** | 仅 `RRWaveMapViewController` 处于中国态时持有 |
| 世界地图底图 `world_map_base@2x.png` | `640×452 px` RGB | **~1.16 MB** | 仅世界态时持有，**与中国底图严格互斥（并发=1）** |
| 中国/世界矢量几何 JSON | `54 KB` + `~24 KB` | **~0.25 MB** | 进入地图页懒加载，退出地图/收到内存警告即释放 |
| 统一电台库 `catalog_cn.json` | `~320 KB`（替代旧 `169 KB`） | **+0.6–0.9 MB** | 常驻（短键精简字段，消除 `chinese_catalog` 双份） |
| 世界电台库 `world_stations.json` | `227 KB` | **~0.75 MB** | **首次进世界地图时懒加载**，非地图页内存警告可释放 |
| 模式 A 滚轮单瓦片 + 玻璃框 | `52×156@2x` + `300×180@2x` | **~0.57 MB** | 仅发现页处于「滚轮」子模式时持有，切走即 `purge` |
| 模式 C 卡带共享底板 + 5 卡复用池 | `244×236@2x` ×1 + 5 轻量视图 | **~0.46 MB** | 仅发现页处于「卡带」子模式时持有，切走即 `purge` |
| `RRImageCache` 内存池收紧 | 原 `6 MB / 96 条` → **`4 MB / 64 条`** | **−2.00 MB** | 净释放给新 UI，磁盘缓存仍保留 `15 MB`（零感知降级） |

**净内存预算核对**：
- 停留在「发现页 · 卡带/滚轮」时：新增约 `+1.2 MB` − `RRImageCache` 收紧 `2.0 MB` = **净变化 −0.8 MB**（稳低于 v1.1.1）；
- 停留在「电波地图」时（中国/世界单活，且已卸掉发现页的卡带/滚轮底图）：新增约 `1.16 + 0.25 + 0.75 = +2.16 MB` − `2.0 MB` = **净增量仅 ~+0.2 MB**；
- **进入横屏 4 皮肤收音机时（关键互斥！）**：在 `RRLandscapeRadioViewController viewDidAppear:` 里主动发出通知 **`RRDidEnterImmersiveLandscapeNotification`**，触发 `RRDiscoverViewController` 销毁滚轮/卡带底图、`RRWaveMapViewController` 释放地图底图与世界 JSON 字典、并 `clearMemoryCache`——确保横屏 20 次切台时**与 v1.1.1 同口径，甚至更低！**
- **硬红线预估**：合并后全流程 `suite=all` 峰值 RSS 稳守 **`≤ 51.5 MB`**（目标 **≤ 52 MB**，距 `55 MB` 熔断线留足 **3 MB+** 缓冲）。

### 4.2 性能与平台硬约束

1. **单 `CADisplayLink` 互斥原则**：滚轮飞转动画（`1.1s`）、卡带双齿盘旋转（`frameInterval=3`）、竖屏播放页 5 格电平表（`frameInterval=3`）、横屏 4 皮肤动画（`frameInterval=3`）**严格互斥**，同一时刻最多 1 个活跃 link，退后台/离开视图立即 `invalidate`。
2. **滚动零切流铁律**：滚轮 `scrollViewDidScroll:` 仅更新槽位文字与节流机械哒声（`≥ 50ms`），停稳后 1 次锁台；卡带左右滑页绝不打断播放；地图拖动绝不误切台。
3. **编译与禁用 API 门禁**：延续 `Makefile` 全部既有门禁（`armv7` / `6.1:6.0` / `-Hsha1 -S` / gzip `.deb` / `-Werror` / `-DRR_ENABLE_LNK=1` / `/var/mobile/LegacyApps` 软链）；禁用列表继续保持 `0/0/0`，并合入 `TuningLab` 已加严的 `firstObject`、`NSTimer block API`、`OpenGLES`、`EAGLContext`、`CAEAGLLayer` 五项扫描（共 17 项）。
4. **切台主线程耗时**：复用 `TuningLab` 实测单 `AVPlayer` + 异步 `dispatch_after`，保证 `soak_20` 平均切台 **`< 25 ms`**。

---

## 五、分阶段合入计划（低风险、每步可独立真机回归）

### M1：统一数据底座 + 队列联动修复（v1.2.0-m1）
- **改动范围**：
  - 新增离线合并脚本 `scripts/build_unified_catalog.py`，产出 `Resources/catalog_cn.json`（1,450+ 条、34 省零空白、快流优先）并引入 `Resources/world_stations.json`（懒加载）；
  - 升级 `RRStationStore` 统一读取 `catalog_cn.json` + 懒加载 `world_stations.json` + `RRPreferences` 记忆字段（`hometownProvince`、`lastMapScope`、`lastDiscoverMode`）；
  - **修复核心隐患**：`RRAudioEngine` 新增 `activeTuningPlaylist` + `playlistTitle`；将 `RRNowPlayingViewController.onDialPan:` 与 `RRLandscapeRadioViewController.stepStationBy:/stationProgress` 改为绑定 `activeTuningPlaylist`（空时兜底 `seedStations`）；清理 `RRDiscoverViewController` 的 `idx == 1` 死分支；
  - 将 `RRImageCache.totalCostLimit` 收紧至 `4 MB` / `64` 条。
- **验收断言与截屏**：保留原 84 项断言 + 新增 `unified_catalog_34_provinces_no_empty`、`queue_sync_dial_pan_keeps_playlist`、`world_stations_lazy_load`；确认 `verify.sh`（17 项禁用 API `0/0/0`）与真机 `suite=all` 全绿、峰值 RSS ≤ 50 MB。

### M2：发现页三视图融合 + 精修统一电波地图（v1.2.0-m2）
- **改动范围**：
  - 从 `TuningLab` 合入并适配 `TLTheme` 拟物素材到 `RRTheme`（预烘焙琥珀玻璃调谐框、单格 52×156 刻度瓦片、卡带共享底板、金属胶囊图、双轮齿轮）；
  - 升级 `RRDiscoverViewController` 顶部 3 段视图切换（`列表 | 滚轮 | 卡带`）+ NavBar `[地图]` / `[随机]` 按钮，单活子视图切换与 `purge`；
  - 新增 `RRWaveMapViewController`（隐藏 TabBar 沉浸页）：升级双层拟物地图底图（深海晕影 + 航海罗盘暗纹 + 双层微光海岸线 + 黄铜内凹视口框）+ **世界 ↔ 中国双向无缝下钻** + **多边形陆地命中 + 单指平移边界回弹 + 双击聚焦/还原 + 空白海洋返回** + **琥珀发光信标** + **可折叠抽屉（含 `全|音|新|交` 快捷筛选与当前区域随机按钮）**；
  - 在 `RRLandscapeRadioViewController` 接入 `RRDidEnterImmersiveLandscapeNotification` 跨页释放互斥逻辑。
- **验收断言**：保留 M1 全部断言 + 新增 `discover_3modes_single_active`、`discover_dial_no_mid_drag_play`、`discover_cards_swipe_uninterrupted`、`wavemap_china_world_orientation_and_zero_overlap`、`wavemap_polygon_hit_and_pan_bounce`、`wavemap_china_world_bidirectional_drill`、`wavemap_beacon_follows_playing_station`。
- **真机截屏清单**（640×960 新增 6 张，保留原 14 张）：`10_discover_cards.png`、`11_discover_dial.png`、`12_wavemap_world.png`、`13_wavemap_europe_playing.png`、`14_wavemap_china_regions.png`、`15_wavemap_china_gd_expanded.png`。

### M3：内存收口、长稳复验与 v1.2.0 Release 封版
- **改动范围**：
  - 真机跑全轮压测：`发现(列表→滚轮→卡带) → 电波地图(世界→欧洲播台→中国→广东播台) → 竖屏播放页 → 横屏 4 皮肤 20 次切台 soak → 退回竖屏`；
  - 若峰值接近 52 MB，按需进一步将地图页世界 JSON 字典在离开后 0 秒即销毁、并将 `RRTheme` 静态小图做懒清理；
  - 更新版本号 `1.2.0`（`CFBundleVersion=8`），补充 `CHANGELOG.md`、`README.md`、`FINAL_ACCEPTANCE_REPORT.md` 与合成总览图；
  - `ENABLE_AUTOTEST=0` 干净构建 Release `.deb`/`.ipa`，跑 `verify.sh` + 部署真机 + 冷启动 + 前后台 15 秒往返复核 `CrashReporter` 0 新增。
- **验收门禁**：`suite=all` **0 失败**、全流程峰值 RSS **≤ 52 MB**（硬红线 ≤ 55 MB）、`soak_20` 平均切台 **< 25 ms**、CrashReporter **0 新增**、Release 冷启动 **`< 14 MB`**。

---

## 六、待评审拍板事项

1. **信息架构确认**：是否拍板采用 **方案一（保留 4-Tab + 发现页 `列表|滚轮|卡带` + 隐藏 TabBar 的「电波地图」沉浸二级页）**？
2. **默认子视图偏好**：打开「发现」Tab 时，默认停留在 **`列表`**（延续老习惯、冷启动最轻）、**`卡带`**（视觉冲击力最强）、还是记住上次退出时的模式？建议：**冷启动默认 `卡带`，并记忆用户上次切换偏好**。
3. **「电波地图」首进默认层级**：首次打开默认展示 **中国 7 大区**（点击右上 `世界 ⇄` 切世界）还是 **世界 6 大洲**？建议：**默认中国 7 大区并持久化上次层级**。
4. **版本号与独立性**：`TuningLab` 在 v1.2.0 封版前保留作真机对照基准，合入完成后是否归档或清理 `.theos/`？
