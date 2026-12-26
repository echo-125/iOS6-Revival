# Changelog — RetroRadio (iOS 6.1.3 / armv7)

## v1.2.1 (2026-12-27) — Full-Canvas Wave Map, 3-Detent Bottom Sheet & Braun Ellipsis Fix
- **全幅电波地图（`320×321 pt`）**：
  - `scripts/generate_wavemap_assets.py` 画布扩展至全幅 **`320×321 pt`**（3× 超采样 `1920×1926 px` → `Image.LANCZOS` 下采样 `640×642 px`：`map_china_base@2x.png` 155,274 B、`map_world_base@2x.png` 171,089 B），同步更新 `map_china.json`（49,824 B）与 `map_world.json`（47,033 B）；底部软过渡无缝衔接深海色 `#0A111A`（`MiniPlayerBar` 隐藏时 `367 pt` 无白边）。
  - 放大态改为 `360×321 pt @2x`（`720×642 px ≈ 1.85 MB`）1:1 抗锯齿 `CGContext` 矢量聚焦烘焙（单活位图 + `@autoreleasepool`），拖动纯 GPU 位移零重绘；跨页互斥与 `viewWillAppear:` 自愈保持通过。
- **三档物理滑盖抽屉（`RRMapBottomSheetView`）与双向智能联动**：
  - 新增 `RRMapSheetDetent` 三档停靠（以有 MiniBar 时 `H=321 pt` 计）：`Minimized`（`y=287`, `mapVis=287 pt`, `34 pt` 拉丝枪灰把手栏 + 内凹防滑抓手）、`Half`（`y=165`, `mapVis=165 pt`, `26 pt` 独立 4 等宽筛选副条 + `96 pt` 精确显示 2 行 48pt 电台）、`Full`（`y=28`, 顶部 `28 pt` 半透明暗色露边点按收起 + `233 pt` 约 5 行电台）。
  - 顶沿悬浮阴影改用预烘焙 `320×8 pt @2x` 渐变过渡图（`layer.shadowOpacity = 0`，零离屏阴影）；绑定把手栏与筛选条 `UIPanGestureRecognizer` 跟手拖拽 + 速度吸附（`vy < -260` 升档 / `vy > 260` 降档，纯 iOS 6 `UIViewAnimationOptionCurveEaseOut`，严禁 `usingSpringWithDamping`）。
  - 双向智能联动：冷启动/退回全景/进入大区保持 `Minimized`；点选具体省/国自动弹至 `Half` 并将选中锚点精准居中于上半可视带（`广东 y=82.5`、`英国 y=82.5`）；`Half` 态拖动地图自动沉回 `Minimized`；`Full` 态轻点顶部 `28 pt` 露边收起至 `Half`。
- **修复 `03 博朗` 横屏曲名硬截断**：`RRLandscapeMarqueeView` 新增 `truncateWithEllipsis` 模式，在 `03 博朗` 开启 `NSLineBreakByTruncatingTail`（枚举值 `4`）并保持安全区内对齐（`maxX=226.0`），消除超长曲名无省略号硬切。
- **门禁升级**：`scripts/verify.sh` 新增 `usingSpringWithDamping` 三路扫描（**18/18** 禁用符号全 `0`）。
- **真机全量回归与封版（`evidence/v1.2.1/`）**：`ENABLE_AUTOTEST=1` 真机 `suite=all` **90/90 PASS**（0 失败，0 新崩溃，新增 `wavemap_sheet_3detents_and_snap`、`wavemap_sheet_smart_linking`、`landscape_braun_track_truncation`）；横屏 20 次切台峰值 RSS **`49.20 MB`**（`avg=10.37 ms`），`soak_20` 峰值 **`47.29 MB`**（`avg=19.85 ms`）；Release（`ENABLE_AUTOTEST=0`）`verify.sh` 全绿（`RRAutotestRunner strings=0`，`Info.plist=1.2.1 / control=1.2.1`），真机冷启动 **`ver=1.2.1 rss=10.88 MB`**，15s 前后台往返 0 崩溃。

## v1.2.0 (2026-12-27) — Crisp Wave Map, Cassette BlindBox & Walnut Dial Player
- **电波地图清晰度与缩放彻底重构**：
  - 全景底图 `scripts/generate_wavemap_assets.py` 升级为 **3× 超采样（`1920×1212` → `Image.LANCZOS` 下采样 `640×404`）**；世界地图升级为 **Robinson 投影**（消除极地平切、改善大洲比例、保留弯曲经纬网与航海罗盘暗纹、零 ±180° 撕裂）；收紧 Douglas-Peucker 简化并输出 171 条世界背景陆地环（`map_china.json` 40,057 B / `map_world.json` 43,896 B）。
  - 放大态改用 **`CGContext` 1:1 抗锯齿矢量烘焙**（含平移余量 `360×228 pt @2x = 720×456 px ≈ 1.31 MB`），单指平移纯 GPU 位移（零逐帧重绘），选中省/国金色高亮描边填充；严守单活位图与 `RRDidEnterImmersiveLandscapeNotification` 跨页互斥释放、`viewWillAppear:` 无黑屏自愈。
  - 修复法国海外领地（法属圭亚那）污染欧洲 bbox 导致 `zoom=1.84×` 与 6 国竖排的根因：欧洲放大比例提升至 **`6.44×`**，6 国胶囊按真实地理方位分散排布（`GB.x=99.0 < DE.x=202.0`、`FR.x=126.0 < IT.x=218.0`，X 跨度 **`119.0 pt`**，零重叠）；修复海南远海环拉低华南缩放的问题（华南 `2.85×`），抽屉展开态（`mapH=108 pt`）自动居中当前选中省/国锚点。
- **M2 验收遗留 4 项细节修复**：
  - 修复竖屏播放页超长曲名跑马灯消失 Bug：`RRNowPlayingViewController` 改用 `CABasicAnimation`（`transform.translation.x`），保持 model 层位于裁切框内并在 `viewWillAppear:`/`viewDidAppear:` 自愈动画；新增 `nowplaying_track_title_visible` 断言。
  - 竖屏播放页接入 `RRLandscapeRateStateStep` 4s 字节滑窗 + `bitrate/8` 兜底平滑器，消除 HLS（`CNR-1 中国之声`）Playing 态 `0.0KB/s`；收紧 `stream_telemetry_throughput_live` 校验显示速率严格 `> 0.0 KB/s`。
  - `scripts/build_unified_catalog.py` 加入 `live.fm891.net` 黑名单剔除 HTTP 401 失效源（同步更新 `catalog_cn.json` 为 **1,479 台 / 国家总台 41 台**，并在 `chinese_catalog.json` 移除后自动回退读取 git HEAD）。
  - `RRArtworkResolver` 增加网址型 ICY 标题过滤（`www.` / `http://` / `https://` / `.com` / `.co.uk` / `.org` / `.net`），防止误反查 iTunes 封面；同步扩展 `artwork_ad_icy_filter` 断言（10/10 样本）。
- **跨页互斥内存再收紧**：横屏通知触发时同步清理 `WaveMap` 离屏列表单元格引用及 `NowPlaying` 背面封面位图，并给 `bakeFocusImageForRegion:` 加 `@autoreleasepool`；横屏 20 次切台峰值 RSS 降至 **`48.96 MB`**（较 v1.1.0 基线 `-0.60 MB`，均值 `9.64 ms`），退出横屏释放 **`1.92 MB`**。
- **M3 真机全量验收与封版（`evidence/M3/`）**：`suite=all` **87/87 PASS**（0 失败，0 新崩溃）；`ENABLE_AUTOTEST=0` 纯净 Release `verify.sh` 全绿（`RRAutotestRunner strings=0`，17/17 禁用符号三路全 `0`，`Info.plist=1.2.0 / control=1.2.0`）；真机冷启动 **`ver=1.2.0 rss=10.85 MB`**，15s 系统应用前后台往返 0 崩溃。
- **正式 Release 包**：`com.example.retroradio_1.2.0_iphoneos-arm.deb`（2,687,542 B）、`RetroRadio.ipa`（2,687,795 B），`CFBundleShortVersionString=1.2.0` / `CFBundleVersion=8`。

## v1.1.1 (2026-12-26) — Landscape Four-Skin Visual Refinement & HLS Rate Smoothing
- 横屏闪退根治：`AppDelegate supportedInterfaceOrientationsForWindow:` 恒返回 `AllButUpsideDown`，补齐 `RRLandscapeRadioViewController` 方向声明（Landscape / LandscapeRight），消除竖屏控制器与 Landscape-only 窗口掩码交集为空导致的 `UIApplicationInvalidInterfaceOrientation`；新增真机方向通知回归断言，`main.m` 增加未捕获异常同步落盘日志。四皮肤音量旋钮底部增加 5.5pt 透明垫片使按钮与轨道严格居中。最终真机 `suite=all` **84/84**，横屏 20 次切台峰值 **47.40 MB**、均值 **11.09 ms**。
- 封版前修补：`RRLandscapeMarqueeView` 改用 `CABasicAnimation` 平移变换保留 model 可见位置，修复博朗左下曲名在截图中消失；博朗曲名固定 `#1E1E1C` 并补充可见性断言；`RRArtworkResolver` 跳过 `advert`/`commercial`/`sponsor`/`station id` 等广告 ICY 封面误查；修复 `make_composites.py` 图注循环缩进使四屏图注完整。最终真机 `suite=all` **83/83**，横屏峰值 RSS **47.90 MB**，Release 冷启动 RSS **11.32 MB**。
- 原生 `MPVolumeView` 内置 `UISlider` 四皮肤定制轨道与旋钮（冰蓝玻璃/暖铜滚花/石墨象牙橘红芯/琥珀黑金），公开 API 覆盖 Normal/Highlighted/Disabled/Selected，保留原生音量交互、无系统亮蓝残留。
- 顶部栏台名与 `· 编码 码率` 按实测字宽动态排版，恒距 6pt、右侧安全线 `x≤232`。
- 指针与标签彻底分层：01 调谐红针移至刻度下方、VU 物理行程修正为与刻度一致的 `-128°..-50°` 并缩短针长；02 短红标缩至中心钮外沿、109 根精细分度；03 下指标置于刻度线以下并理顺律动/缓冲间距。
- 材质精修与根因清理：修复 `RRDrawRadial3/2` 在 `r0>0` 时内圆未填充导致的各处针孔黑斑；01 内缩四角螺丝完整可见、立体拉丝铝胶囊键、车削 VOLUME 钮与滚花 GYRO 飞轮；02 黄铜相框倒角、薄玻璃反光与钨丝光收光；03 磨砂陶瓷盘、重绘六枚按键图标、暂停去灰凸点、封面浅灰细描边；04 JOG 上移与受光凹面指窝、`M1–M6` 中文留白优化；上下曲徽章消除方形底。
- 短波 HLS 速率改为 4s 字节滑动平均（基线 ≥2.5s）+ 1.5s 平滑 + 6s 无进度码率 `bitrate/8` 兜底；进入横屏释放竖屏不再引用的解码缓存，横屏 20 次切台峰值 RSS **49.56 → 49.06 MB**、均值 **19.02 ms**。
- 真机 `suite=all` **81/81**（新增 4 项专项断言），CrashReporter 0 新增；Release `ENABLE_AUTOTEST=0` `verify.sh` 全绿（`RRAutotestRunner strings=0`），冷启动 `ver=1.1.1` RSS **11.30 MB**。

## v1.1.0 (2026-12-26) — 4-Skin Landscape Receiver & Release Seal
- 新增横屏全屏拟物收音机 `RRLandscapeRadioViewController` + `RRLandscapeSkinRenderer` + `RRLandscapeWidgets`：固定 480×320pt 画布、顶部 26pt 操控栏、主收音机机身 `{8,28,464,286}`（占全屏 86.4%，黄金比例 1.62:1）、纯暗哑光黑 `#090A0C`。
- 4 款 `CGContext` 预烘焙 `@2x` 经典机壳实时切换：**蓝光**（Marantz：胡桃木侧板、香槟银拉丝面板、深黑蓝光玻璃窗、真实音频驱动 VU 摆针、青蓝 FM 调谐窗 + 可拖拽橘红竖针、荧光信息槽、4 枚银色胶囊键、VOLUME 铝钮、原生 MPVolumeView、Gyro-Tuning 滚花飞轮）；**胆机**（WalnutTube：整机胡桃木圆角箱体 + 2pt 黄铜内框、麻布声学网罩、156×156 黄铜双模视窗〔146 封面 / 双真空管灯丝辉光〕、7 格暖绿/琥珀律动 + RX + 缓冲条 + 跑马灯、136 圆形琥珀调谐盘 + 圆周拖拽、黄铜主控三键 + 三胶囊键）；**博朗**（Braun：象牙白磨砂机身、16×13 圆点矩阵网罩、纯黑调谐窗 + 博朗橘红指针 + 10 格鹅黄/橘红块状律动、92 凹面浅灰大圆盘、2×3 红/黄/绿/灰/白机械小键）；**短波**（Shortwave：炭黑阳极氧化机身 + 四角内六角螺丝、水平/斜向格栅、复古黄绿 LCD 反显状态块 + 矢量 7 段数码管频率 + 10 段 LCD 频谱 + 点阵跑马灯 + 分段缓冲条、M1–M6 收藏直达键 + 三战术键 + 橘红边播放键 + 金属指窝 Jog Dial）。
- 竖屏 06a 右下角「翻转双箭头」替换为 `CGContext` 自绘 20×20pt 全屏展开图标（36×36pt 点击热区），点击弹出横屏全屏收音机；机身其余非刻度窗区域仍保持原 3D 封面卡翻转手势。
- iOS 6 严格方向隔离：`Info.plist` 声明 Portrait + LandscapeLeft/Right；`AppDelegate` 的 `supportedInterfaceOrientationsForWindow:` 仅当横屏控制器处于展示状态时返回 Landscape，其余时刻固定 Portrait；`RRMainTabBarController` / `RRNowPlayingViewController` 固定 Portrait；`RRLandscapeRadioViewController` 返回 `shouldAutorotate=YES` / Landscape / LandscapeRight；进入横屏调用 `setStatusBarHidden:YES withAnimation:`，退出恢复 `NO` 并回到竖屏。全项目零 `prefersStatusBarHidden` / `preferredFramesPerSecond`。（v1.1.1 修正：窗口掩码恒为 `AllButUpsideDown`，由控制器声明做隔离，消除方向通知交集为空的闪退，见上）
- 内存与帧率铁律：`RRLandscapeSkinRenderer` 只缓存当前 1 款皮肤底图（480×320@2x = 960×640px ≈2.4MB），切换先置 nil 再烘焙、退出与内存警告立即释放；横屏 `CADisplayLink`（`frameInterval=3`，约 20FPS）与竖屏互斥，退出销毁并恢复竖屏刷新；`MPVolumeView` 均使用原生控件。
- 真机封版回归（`evidence/Landscape/`）：`suite=all` **77/77**（既有 72 项全部保留 + 横屏专项 5 项）、CrashReporter **0 新增**；20 次横屏切台压测峰值 RSS **49.56 MB**（≤55MB），退出横屏 **48.14 → 46.27 MB**；最终 `soak_20` 均值 **20.03 ms**（max 31.41ms）、峰值 47.21 MB；Release `ENABLE_AUTOTEST=0` `verify.sh` 全绿、冷启动 RSS **11.35 MB**、0 崩溃。
- 正式 Release 包：`com.example.retroradio_1.1.0_iphoneos-arm.deb`（2,211,234 B）、`RetroRadio.ipa`（2,210,313 B），`CFBundleShortVersionString=1.1.0` / `CFBundleVersion=6`。交付截图：`landscape_skins_composite.png`（2×2 四机壳）与更新后的 `screenshots_composite.png`（10 屏竖屏总览）。

> 以下 P0–P2 / SchemeA / FinalV2 为 v1.1.0 的开发期迭代记录；最终以 v1.1.0 build 6 重新完成全量真机回归。10 分钟 `soak_play` 仍为独立长稳项，本轮按封版要求执行 `suite=all`（77 项）与横屏 20 次切台 soak，未重复 600s。

### FinalV2 — 音乐律动电平表、流遥测与切台 Loading（evidence/FinalV2/）
- 5 格电平表重构：72×12pt 刻度窗内嵌 5 根 10.4pt 等宽柱（左右 4pt / 上下 3pt 内边距，`clipsToBounds = YES`）；`RRStreamRelay` 对 MP3（MPEG-1 Layer III 帧头 / Side Info `global_gain`）与 AAC/HLS（ADTS 帧体、TS 窗口能量变化）做真实音频能量分析，128 槽带时间戳环形缓冲；播放页以 `CADisplayLink`（`frameInterval = 3`，约 20 FPS）快起慢落驱动 5 组差异化柱形，Pause/Idle、3D 背面、页面消失、退入后台即暂停并归零。
- 新增 RX 脉冲灯、实时遥测行（起播延迟 / 吞吐 / 缓冲 / ICY）、2.5pt 缓冲微条；吞吐由 relay 1 秒滑动窗口统计，缓冲由 `loadedTimeRanges` 计算。
- 切台 Loading 全链路：解析电台地址 → 建立连接 → 缓冲音频（KB · s）→ 网络波动重连 (n/3)；全屏播放页寻台扫描 / 背光呼吸 / 菊花，迷你播放条与列表行同步显示加载态。
- 真机验收：`suite=all` **72/72**、CrashReporter 0 新增、Release 冷启动 RSS 11.31 MB；`verify.txt` 全通过（禁用符号扫描新增 `preferredFramesPerSecond` 三路计数 0）。
- 开发期记录：20 次切台 `avg=20.15 ms`（门禁 `<25 ms` 通过），首切 `max=210.00 ms` 为一次性冷初始化尾延迟；v1.1.0 封版复测 `soak_20` 为 `avg=20.03 ms / max=31.41 ms`。

### SchemeA — 封面链路与 3D 翻面封面卡（evidence/SchemeA/）
- `RRImageCache` 全部改经 `RRHTTPClient`（静态 LNK / OpenSSL 3.5）下载；ImageIO 按目标像素直出缩略图（列表 80px / 播放页 240px）；新增 ICO 解析（PNG / DIB）、内存 6 MB + 磁盘缓存与 `hit / decoded / failed / httpsDecoded / ico` 统计。
- `scripts/enrich_favicons.py`、`scripts/fix_favicons_direct.py` 补全 `seed_stations.json`（39/96）与 `chinese_catalog.json`（174/400）台标。
- 新增 `RRArtworkResolver`：ICY `StreamTitle` 含 ` - ` 时 1.0s 防抖 → iTunes Search API → `artworkUrl100` 替换 `300x300bb.jpg` → 240px 缩略与圆角玻璃高光预烘焙；`stationUUID` 与 `streamTitle` 双重校验防串图，封面就绪立即刷新 `MPNowPlayingInfoCenter`。
- 播放页新增 3D 翻面封面卡（`UIViewAnimationOptionTransitionFlipFromLeft/Right`，0.55s）：正面胡桃木收音机；背面丝绒信息板 + 124×124 封面相框 + 来源标签（`ALBUM ART / STATION COVER / RETRO VINYL`）。设置页 `仅显示已验证电台` 冷启动默认 ON。
- 真机验收：`suite=all` **68/68**、CrashReporter 0 新增、Release 冷启动 RSS 11.30 MB；20 次切台 `avg=9.41 ms / max=12.21 ms`，峰值 RSS 43.41 MB。

### P0–P2 — 中文电台目录、节点测速与播放页拟物重构（evidence/P0P2/、evidence/P0P2_regression/）
- 新增 `Resources/chinese_catalog.json`（400 台 / 10 分类 / 169 KB）与 `scripts/build_chinese_seeds.py`；`seed_stations.json` 扩展为 96 台（原 12 + 中文 84，覆盖 36 省市，23 台带备用 URL），UI 合并去重后展示 441 台华语电台。
- `RRStation` 新增 `province` / `category` / `altURLs`；`RRStationStore` 加载中文目录与自定义 M3U 订阅；`RRRadioBrowserAPI` 增加动态节点发现、并发测速、中文主题查询、POST 点击上报；`RRHTTPClient.POSTEmpty:` 改为真正 POST；播放列表解析改走 LNK 以支持 HTTPS `.m3u`；`RRStreamRelay` 支持 `#EXTVLCOPT:http-referrer`、scheme-relative HLS URL 与锁保护。
- 新增 `RRNodeProbeViewController`（LED 延迟条、并发测速、一键切换 / 自动选最快）；发现页新增华语分类条与 441 台本地目录；播放页新增可拖拽调谐刻度盘、真空管预热、长 ICY 曲名跑马灯与信号电平；回归修复节点页越界、迷你条台标串台、三处播放状态同步、收藏按钮样式与偏好还原。
- 真机验收：P0–P2 **58/58**，回归后 **63/63**，CrashReporter 0 新增；回归后 20 次切台 `avg=12.53 ms / max=52.39 ms`，峰值 RSS 38.00 MB，Release 冷启动 RSS 11.30 MB。

## v1.0.0 (2026-12-25) — M4 Final Release
- Full `CFBundleIconFiles` + `CFBundleIconFile` metadata with 4× supersampled walnut/brass/amber-dial skeuomorphic app icons (`Icon.png` 57×57, `Icon@2x.png` 114×114, `Icon-Small.png` 29×29, `Icon-Small@2x.png` 58×58), full-bleed opaque RGB without `UIPrerenderedIcon` so iOS 6 SpringBoard applies its native rounded gloss mask.
- Data-partition install layout (`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` symlink) keeping `/` partition usage delta at `0 KB` (only 4 KB symlink).
- Clean Release build physically strips `RRAutotestRunner` when `ENABLE_AUTOTEST=0`.
- Full `suite=all` regression (49 assertions, 0 failures) + 10-minute continuous live playback stability verification on iPhone 4s (iOS 6.1.3).

## v0.4.0 (2026-12-25) — M3 Skeuomorphic UI & Soak Test
- Classic iOS 6 native skeuomorphic 4-tab UI (`发现` / `收藏` / `搜索` / `设置`) + floating 46pt `RRMiniPlayerBar` + full-screen `RRNowPlayingViewController` with vintage walnut/amber dial artwork, glowing LED signal status, ICY `StreamTitle`, sleep timer countdown, stream info dialog, and native `MPVolumeView`.
- `RRTheme` pre-baked `CGContext` bitmaps (glossy black nav bar, metallic tab bar, pinstripe grouped settings background, circular brushed transport buttons, genre-colored rounded station badges) — zero offscreen rendering in list cells.
- `RRImageCache` with 6 MB `NSCache` bitmap-costed memory pool, disk cache, and directory recreation after clear.
- 6-screen `@2x` PNG screenshot verification and 20-switch soak test (`avg=8.35ms`, peak `20.24 MB`).

## v0.3.0 (2026-12-25) — M2 Modern TLS, API & Persistence
- Statically linked `LegacyNetworkKit` (OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2) with embedded `ca-bundle.crt` and isolated control/media `LNKClient` threads.
- Upgraded `RRStreamRelay` with HTTPS upstream audio streams and HTTPS HLS (`.m3u8`) playlist rewriting proxy (64-entry sliding window).
- Added `RRRadioBrowserAPI` (multi-node failover `de1`/`nl1`/`at1`/`all`, top/CN/tag/search/click reporting), `RRStationStore` (favorites, recents, custom stations, URL dedupe, plist persistence), and `RRPreferences`.

## v0.2.0 (2026-12-25) — M1 HTTP/ICY Relay & Audio Engine
- Implemented `RRStreamRelay` loopback HTTP proxy (`127.0.0.1:<random>`) supporting `ICY 200 OK`, `HTTP/1.0`, `HTTP/1.1`, redirects, and byte-exact `icy-metaint` metadata stripping.
- Implemented `RRAudioEngine` with single-`AVPlayer` reuse, explicit KVO attach tracking, generation guards, 3-step auto-reconnect, `AVAudioSessionCategoryPlayback`, interruption/route handling, `MPNowPlayingInfoCenter`, remote control events, and sleep timer.
- Added `RRM3UParser` (`.m3u`, `.pls`, HLS detection) and verified `Resources/seed_stations.json`.

## v0.1.0 (2026-12-25) — M0 Skeleton & Smoke Gate
- Established Theos project with all 4 mandatory iOS 6 build gates (`armv7`, `6.1:6.0`, `-Hsha1 -S`, `gzip` via `deb_pack.sh`), LF scripts, `verify.sh`, `deploy.sh`, `dev.sh`, `run_autotest.sh`, `RRLogger`, and `RRAutotestRunner`.
