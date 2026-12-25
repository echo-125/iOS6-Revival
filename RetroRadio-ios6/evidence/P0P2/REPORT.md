# RetroRadio P0–P2 迭代验收与截图分析（iPhone 4s / iOS 6.1.3）

## 1. 接入的上游开源数据源

| 来源 | 用途 | 处理方式 |
| :--- | :--- | :--- |
| `haoweigem/china-radio` (`data/stations.json`, 1188 台) | 全国电台主目录（央广+31省+港澳台、省份/分类/备用 URL） | 宿主机并发探活，按省份/类别均衡抽样 |
| `fanmingming/live` (`radio/m3u/fm.m3u`) | 央广/地方台 M3U | 解析 `tvg-name`/`group-title` 并探活 |
| `junguler/m3u-radio-music-playlists` (`radio-mixer/China.m3u`) | 华语音乐台 | 同上 |
| `goolguy007/radioer` (`bjmobile.m3u`) | 核验后剔除（IPv6 IPTV 流，不适用于 armv7 回环代理） | — |
| Radio Browser (`de1.api.radio-browser.info`, CN/TW/HK/MO) | 实时目录 + 动态节点发现 (`/json/servers`) | 4 地区各取 top80 并探活 |

新增 `scripts/build_chinese_seeds.py`：抓取 → 归一化 → 去重 → 40 线程并发探活（2003 条候选中 1655 条存活）→ 按省份/类别均衡 + 必选台优先 → 生成：
- `Resources/seed_stations.json`：96 台（原 12 + 中文 84，覆盖 36 省市，含 CNR-1/2/3/4、CRI、RTHK、北京/上海/广东/浙江/江苏/山东/四川等音乐交通台，23 台带备用 URL）
- `Resources/chinese_catalog.json`：400 台、10 个分类、169 KB，供离线即时浏览

## 2. P0–P2 代码改动

- **P0**：`RRStation` 新增 `province`/`category`/`altURLs`；`RRStationStore` 加载中文目录与自定义 M3U 订阅；`RRRadioBrowserAPI` 动态节点发现、并发测速、中文主题查询、POST 点击上报；`RRHTTPClient.POSTEmpty:` 改为真正 POST；`RRAudioEngine.resolvePlaylistURL:` 改走 LNK（HTTPS `.m3u` 可用）；`RRStreamRelay` 支持 `#EXTVLCOPT:http-referrer` 透传、scheme-relative HLS URL、锁保护 `_lnkClient`/`expiresAt`；**新增 `RRNodeProbeViewController` 节点测速页**（LED+延迟条+并发测速+一键切换/自动选最快）。
- **P1**：`RRNowPlayingViewController` 可拖拽调谐刻度盘（拖动吸附切台+震动）、真空管预热动画、长 ICY 曲名跑马灯、基于 relay 吞吐的 5 格信号电平表；`RRDiscoverViewController` 华语分类条（全部/音乐/新闻/交通/经济/文艺…）与 441 台本地目录；`RRTheme` 新增预烘焙指针位图。
- **P2**：多候选源自动替换、重连保留解析后 URL 与 HLS 标志、`handleItemFailed` generation 守卫；`RRAutotestRunner` 新增 9 项断言（中文种子/目录/节点候选/节点页/中文列表/调谐盘/电平表等）与 2 张新截图。

## 3. 真机自动化验收（`evidence/P0P2/`）

- `verify.sh`（Release 与自测双模式）：全部门禁通过，含新 `chinese_catalog.json` 与 `RRNodeProbeViewController` 校验。
- `run_autotest.sh suite=all`：**58 项断言 / 0 失败**，CrashReporter 0 新增。
  - 20 次跨协议切台：主线程均值 `8.70 ms`（最大 `12.32 ms`）
  - 峰值 RSS：`35.71 MB`（较 M4 基线 46.37 MB 降低 10.7 MB；主要得益于截图捕获加 `@autoreleasepool`）
  - `https_hls_playing CNR-1 中国之声`：Playing 29.99s，重写 2 个 playlist、1 个分片
  - 节点测速：可用 2/4，最快 649 ms
- Release 纯净包冷启动：`rss=10.87 MB`，无 autotest 符号，无崩溃。

## 4. 截图视觉审查与迭代

从真机拉取 8 张 `@2x` 截图（`evidence/P0P2/screenshots/`）逐张分析并修复：

1. 初版 `shot_08_chinese.png` 分类条空白 → 修复 `_categoryBar` 子视图移除逻辑，改为直接 `UIScrollView`，并重置表滚动偏移、高亮当前分类。
2. 初版 `shot_07_nodes.png` 顶部空白过大、延迟被勾选附件裁切、被迷你播放条遮挡 → 调整 table 布局、去掉 checkmark 改用 `✓` 文案、增加 46pt 底部 inset、缩短测速超时。
3. 初版 `soak_20_peak_rss_under_55mb` 失败（55.38 MB）→ `captureScreenshotNamed:` 加 `@autoreleasepool`，峰值降至 35.71 MB。
4. 修复 `RRStreamRelay.touchSession:` 误全局替换导致的递归自锁（曾造成真机卡死，已通过崩溃线程回溯定位）。

终版截图确认：节点页显示绿色/红色 LED、延迟与信号格；华语页分类条高亮且首位为 CNR-1 中国之声；播放页调谐指针、信号电平与 ICY 曲名正常。