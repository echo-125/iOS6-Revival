# RetroRadio 方案 A 验收报告（封面链路 + 3D 翻面封面卡）

> 本报告对应工作区未发布构建（`CFBundleShortVersionString` 仍为 `1.0.0`，build 5）；性能数字以 `evidence/SchemeA/autotest.log` 原始日志为准。

## 一、封面加载链路
- **RRImageCache 重构**：100% 经 `RRHTTPClient`（LegacyNetworkKit 静态 OpenSSL 3.5 + libcurl 8.23）下载；常规移动 Safari 风格 User-Agent；LNK 自动跟随 301/302；超时 8s。
- **格式与降采样**：ImageIO `CGImageSourceCreateThumbnailAtIndex` 按目标像素直出（列表 80px、播放页 240px）；新增 `.ico` 解析（ICONDIR/ICONDIRENTRY 取最大帧，内嵌 PNG 或 DIB 包装为 BMP 后 ImageIO 解码）；SVG/WebP/HTML 直接降级字母徽章。
- **缓存与统计**：内存 NSCache 6 MB；磁盘 `favicons/` 与 `favicons/artworks/`（artworks 上限 15 MB，按修改时间淘汰）；新增 `hit / decoded / failed / httpsDecoded / ico` 统计并逐条写日志。
- **台标补全**：`scripts/enrich_favicons.py` + `scripts/fix_favicons_direct.py` 从 Radio Browser 与站点直链补全 `seed_stations.json`（39/96）与 `chinese_catalog.json`（174/400）；主流种子（101 Smooth Jazz / NPR / Radio Paradise / YourClassical / Radio 24 / CNR / CCTV-13 / 怀旧音乐）全部为直连 PNG/JPG/ICO。
- **RRArtworkResolver**：ICY `StreamTitle` 含 ` - ` 时 1.0s 防抖 → iTunes Search API → `artworkUrl100` 替换 `300x300bb.jpg` → RRImageCache 240px 缩略 + 圆角玻璃高光预烘焙；严格校验 `stationUUID` 与 `streamTitle` 防串图；封面就绪立即更新 `MPNowPlayingInfoCenter`（`MPMediaItemArtwork initWithImage:`）。封面优先级：单曲专辑 > 电台台标 > 预烘焙黑胶默认图。

## 二、全屏播放页方案 A（胡桃木收音机 3D 翻面封面卡）
- **正面**：横向 272×160 胡桃木柜体、琥珀背光 FM 刻度窗、拖拽红针、嵌入式 5 格 LED 电平表、声学格栅与同心金属旋钮；`108 MHz` 拆分为 `108`，小号 `MHz` 移至刻度窗左下角；右下角新增自绘双箭头翻面角标（真实封面加载后琥珀点亮）。
- **3D 翻转**：`cabinetContainerView` 内 `frontRadioView` 与 `backCoverCardView` 同尺寸叠放；点击机身非刻度窗区域或角标触发 `UIViewAnimationOptionTransitionFlipFromLeft`（0.55s）翻至背面，翻回使用 `TransitionFlipFromRight`；刻度窗拖拽调台不受影响。
- **背面**：同款胡桃木外框 + 黄铜内框 + 暖灰丝绒信息板；左侧 124×124 圆角封面相框（5pt 圆角 + 对角线玻璃反光 + 内凹暗边，默认黑胶唱片）；右侧 `ALBUM ART / STATION COVER / RETRO VINYL` 来源标签、曲名、电台名 + `国家 · 编码 码率`、底部「轻点翻回调谐盘」。
- **设置页**：`仅显示已验证电台` 冷启动默认 ON，并在 04 屏保持开启（自测结束恢复原始偏好）。

## 三、真机回归（evidence/SchemeA/）
- `autotest.log`：`suite=all` **68 项断言 / 0 失败**，`summary rss=41.95MB`，CrashReporter 0 新增。
  - `image_cache_https_decoded`：`hit=142 decoded=3 failed=0 httpsDecoded=3 ico=0 stationArt=yes albumArt=yes`（该断言时刻 `ico=0`，整轮结束累计 ICO 解码 `ico=8`）
  - `icy_album_artwork_resolved`：`icy=yes resolved=YES degraded=no attempts=3 successes=3 failures=0 source=ALBUM ART infoArtwork=yes uuidMatch=yes title=The Jazzmasters - New Dawn`
  - `now_playing_3d_flip_cover`：`back=visible inNP={{24, 76}, {272, 160}} overflow=0 shadow=0 labelsOK=yes source=ALBUM ART backToFront=ok`
  - `settings_verified_only_on`：`switch=ON pref=YES`
  - 性能：20 次切台 **`avg=9.41 ms`**、**`max=12.21 ms`**，峰值 RSS **`43.41 MB`**，`rss5=41.28 MB → rss20=41.94 MB`（`delta=+0.66 MB`），无单调泄漏。
- `verify.txt`：Release（ENABLE_AUTOTEST=0）5 项硬门禁 + 静态 TLS + 图标/目录/节点页/LF 全通过，`RRAutotestRunner strings=0`。
- Release 冷启动：`rss=11.30MB`，无崩溃。
- `screenshots_composite.png`：3×3 九屏总览（01 发现 / 08 华语 / 02 收藏 / 03 搜索 / 05 迷你条 / 06a 正面 / 06b 3D 翻面封面卡 / 04 设置 / 07 节点测速）。
