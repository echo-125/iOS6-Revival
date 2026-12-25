# Changelog — RetroRadio (iOS 6.1.3 / armv7)

## Unreleased (v1.1.0-dev) — 中文目录、3D 封面卡、音乐律动电平表与流遥测
> 工作区迭代，尚未正式发布。以下四轮真机验收所用构建的 `CFBundleShortVersionString` 仍为 `1.0.0`（build 5）；正式发版前需统一提升版本号、重建 Release 包，并重跑 10 分钟 `soak_play`。

### FinalV2 — 音乐律动电平表、流遥测与切台 Loading（evidence/FinalV2/）
- 5 格电平表重构：72×12pt 刻度窗内嵌 5 根 10.4pt 等宽柱（左右 4pt / 上下 3pt 内边距，`clipsToBounds = YES`）；`RRStreamRelay` 对 MP3（MPEG-1 Layer III 帧头 / Side Info `global_gain`）与 AAC/HLS（ADTS 帧体、TS 窗口能量变化）做真实音频能量分析，128 槽带时间戳环形缓冲；播放页以 `CADisplayLink`（`frameInterval = 3`，约 20 FPS）快起慢落驱动 5 组差异化柱形，Pause/Idle、3D 背面、页面消失、退入后台即暂停并归零。
- 新增 RX 脉冲灯、实时遥测行（起播延迟 / 吞吐 / 缓冲 / ICY）、2.5pt 缓冲微条；吞吐由 relay 1 秒滑动窗口统计，缓冲由 `loadedTimeRanges` 计算。
- 切台 Loading 全链路：解析电台地址 → 建立连接 → 缓冲音频（KB · s）→ 网络波动重连 (n/3)；全屏播放页寻台扫描 / 背光呼吸 / 菊花，迷你播放条与列表行同步显示加载态。
- 真机验收：`suite=all` **72/72**、CrashReporter 0 新增、Release 冷启动 RSS 11.31 MB；`verify.txt` 全通过（禁用符号扫描新增 `preferredFramesPerSecond` 三路计数 0）。
- 已知遗留：20 次切台 `avg=20.15 ms`（门禁 `<25 ms` 通过），但第 1 次切台 `max=210.00 ms` 存在可感知尾延迟；本构建尚未重跑 10 分钟 `soak_play`。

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
