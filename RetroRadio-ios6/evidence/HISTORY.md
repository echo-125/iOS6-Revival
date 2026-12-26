# RetroRadio（iOS 6.1.3 / armv7）证据归档与关键记录

> 本文档归档 `RetroRadio-ios6` 自 `M0` 至 **`v1.2.1` 封版**的全部真机验收关键记录。早期中间阶段零散目录（`Landscape/`、`M1/`、`M2/`、`M3/`）已在 `v1.2.1` 封版清理时移除以瘦身仓库，当前完整保留：
> - `evidence/HISTORY.md`（本全里程碑汇总）
> - `evidence/v1.2.1/`（**当前终版封版证据**：`FINAL_ACCEPTANCE_REPORT.md`、`sheet_3states_composite.png`、`v121_ui_composite.png`、`landscape_skins_composite.png`、`verify_release.txt`、`autotest.log`、`release_launch.log`、`release_crash_check.txt` 与全部 `@2x` 原图）

---

## 一、全里程碑演进总表（iPhone 4s / `iPhone4,1` / iOS 6.1.3 / 512 MB RAM）

| 阶段 | 版本 | 真机断言 | 峰值 RSS / 切台均值 | 冷启动 RSS | 崩溃差量 | 核心交付与结论 |
| :--- | :--- | :---: | :---: | :---: | :---: | :--- |
| **M0**（2026-12-25） | `0.1.0` | smoke `5/5` | `9.68 MB` | — | 0 | 工具链/骨架/5 项构建门禁打通 |
| **M1**（2026-12-25） | `0.2.0` | audio `16/16` | — | — | 0 | HTTP/ICY 回环中继与 `RRAudioEngine`（ICY 剥离正常） |
| **M2**（2026-12-25） | `0.3.0` | network `9/9` | `16.12 MB` | — | 0 | 静态 LNK（OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2）、HTTPS HLS 重写（`CNR-1` 29.99s `pl=2 seg=1`）、收藏去重持久化、离线回退 |
| **M3**（2026-12-25） | `0.4.0` | ui `16/16` | `42.95 MB` | — | 0 | 4 Tab + 迷你播放条 + 胡桃木播放页 + 定时停播 + 图片缓存重建 |
| **M4**（2026-12-25） | `1.0.0` | suite `49/49` | `46.37 MB` / `9.48 ms` | `10.83 MB` | 0 | Release 图标、全量回归；独立 10 分钟连续直播 **`soak_play` 600.2s 全绿** |
| **P0–P2**（开发期） | `1.0.0` | suite `58/58` | `35.71 MB` / `8.70 ms` | `10.87 MB` | 0 | 中文种子 96 + 华语目录 400 + 节点测速页 + 调谐盘/电平表 |
| **P0–P2 回归**（开发期） | `1.0.0` | suite `63/63` | `38.00 MB` / `12.53 ms` | `11.30 MB` | 0 | 节点越界/迷你条台标串台/三处状态同步/纯文字收藏/胡桃木 06 重构 |
| **SchemeA**（开发期） | `1.0.0` | suite `68/68` | `43.41 MB` / `9.41 ms` | `11.30 MB` | 0 | LNK+ImageIO 封面/ICO 解析、`RRArtworkResolver`（iTunes 封面）、3D 翻面封面卡 |
| **FinalV2**（开发期） | `1.0.0` | suite `72/72` | `43.27 MB` / `20.15 ms` | `11.31 MB` | 0 | 5 格真实音频能量律动（MP3/AAC/TS）、RX/遥测/2.5pt 缓冲微条、全链路 Loading |
| **Landscape**（2026-12-26） | `1.1.0 (6)` | suite `77/77` | 横屏 `49.56 MB` / `10.61 ms` | `11.35 MB` | 0 | 4 款 480×320 横屏拟物机壳（蓝光/胆机/博朗/短波）、单活 960×640 缓存、方向隔离 |
| **v1.1.1**（2026-12-26） | `1.1.1 (7)` | suite `84/84` | 横屏 `47.40 MB` / `11.09 ms` | `10.82–11.32 MB` | 0 | 四机壳精修、HLS 4s 滑动平滑防 `0 KB/s`、博朗曲名修复、广告封面过滤、横屏闪退根治、音量旋钮居中 |
| **v1.2.0 M1**（2026-12-27） | 施工中 | suite **`89/89`** | 横屏 **`48.96 MB`** / `11.67 ms`；竖屏 **`47.02 MB`** / `19.61 ms` | — | 0 | 统一 34 省短键目录（1,481 台）、世界库懒加载（23 国/20 精选）、拼音台降权、缓存收紧至 `4MB/64`、队列联动修复、`triggerMKey:` 保留当前队列、17 项禁用 API/OpenGL ES 三路全 `0` |
| **v1.2.0 M2**（2026-12-27） | 施工中 | suite **`85/85`** | 横屏 **`48.10 MB`** | — | 0 | 4-Tab 架构落地（地图/盲盒/收藏/搜索）、二级页 MiniBar 贴底 `y=434`、胡桃木电波滚轮 `292×168` + 3D 翻面封面卡、跨页内存互斥 |
| **v1.2.0 M3**（2026-12-27） | `1.2.0 (8)` | suite **`87/87`** | 横屏 **`48.96 MB`** / `9.64 ms`；竖屏 `soak_20` `46.09 MB` / `19.60 ms` | **`10.85 MB`** | 0 | 3× 超采样地图 + Robinson 投影 + `1:1` 矢量聚焦图、法属圭亚那飞地修复（欧洲 `6.44×`）、竖屏跑马灯/HLS 速率平滑、剔除 `live.fm891.net`（401）、网址型 ICY 过滤 |
| **`v1.2.1` 封版**（2026-12-27） | **`1.2.1 (9)`** | suite **`90/90`** | 横屏 **`49.20 MB`** / `10.37 ms`；竖屏 `soak_20` `47.29 MB` / `19.85 ms` | **`10.88 MB`** | 0 | `320×321 pt` 全幅地图 + 三档可拖拽滑盖抽屉（`Minimized/Half/Full`，零 `shadowOpacity`、双向智能联动）、博朗曲名 `NSLineBreakByTruncatingTail` 修复、**18/18** 禁用符号（新增 `usingSpringWithDamping`）三路全 `0` |

---

## 二、关键历史数据存档

### 1. M4 10 分钟连续直播稳定性（`soak_play`，2026-12-25）
- 测试电台：`101 Smooth Jazz`（HTTP/ICY，`metaint=8192`）
- 时长与流量：`dt=600.2s`、`dbytes=14,939,696 B`（`playingTicks=10/10`）、ICY `meta=5`
- 内存稳定性：`start=17.36 MB`、`min=16.53 MB`、`end=16.66 MB`、`peak=17.36 MB`、`delta=-0.70 MB`
- 断言：`summary: checks=4 failures=0 rss=16.66MB`

### 2. v1.2.0 M1 最新基线（2026-12-27，见 `evidence/M1/`）
- **静态门禁（`verify.txt`）**：`-Werror` 零警告、`ARM V7 EXECUTE PIE`、`min 6.0 / sdk 6.1`、`Hash choices=sha1`、gzip `.deb`（`data.tar.gz`）、`-DRR_ENABLE_LNK=1`、静态 LNK + `ca-bundle.crt`（`189,475 B`）、数据分区软链布局、全 LF 换行。
- **17 项禁用 API / OpenGL ES 三路扫描全 `0`**：`NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`preferredStatusBarStyle`、`prefersStatusBarHidden`、`UIViewPropertyAnimator`、`preferredFramesPerSecond`、`firstObject`、`scheduledTimerWithTimeInterval:repeats:block:`、`timerWithTimeInterval:repeats:block:`、`OpenGLES`、`EAGLContext`、`CAEAGLLayer`。
- **资源入包**：`catalog_cn.json`（`327,791 B`，全国 43 + 34 省 1,438 = 1,481 台，563 非 HLS）、`world_stations.json`（`226,894 B`，懒加载，23 国/20 精选）、`chinese_catalog.json`（`169,445 B`）。
- **核心新增断言（5/5 PASS）**：
  - `unified_catalog_34_provinces_no_empty`：`provs=34 min=3(西藏) nat=43 total=1481 uniq=yes`
  - `pinyin_mainland_stations_demoted`：`helper=yes order=yes demoted=9`（`Shikiachwang*`、`AmurRiver*`、`Harbin*` 沉底）
  - `world_stations_lazy_load`：`cold=yes loaded=yes unloaded=yes feat=20 countries=23 GB=25`
  - `image_cache_cap_4mb_64`：`cost=4194304 count=64`
  - `queue_sync_dial_pan_keeps_playlist`：`pick=0 landIdx=0 kept=111 stepped=yes fallback=yes`
- **关键性能**：`initial_rss=18.17 MB`；横屏 20 切台 `peak=48.96 MB`（`base=49.56 MB`，`delta=-0.60 MB`，`avg=11.67 ms`）；竖屏 `soak_20` `avg=19.61 ms`、`peak=47.02 MB`、`delta=+2.32 MB`；CrashReporter **0 新增**。

---

## 三、重要根因修复备忘（防止后续 M2/M3 回归）

1. **`RRStreamRelay.touchSession:` 递归自锁**（P0–P2）：全局替换误伤引发真机卡死，已改为局部锁保护。
2. **`captureScreenshotNamed:` 内存暴涨至 `55.38 MB`**（P0–P2）：加 `@autoreleasepool` 后峰值骤降至 `35.71 MB`。
3. **径向渐变 `r0 > 0` 针孔黑斑**（v1.1.1）：`CGContextDrawRadialGradient` 在 `r0>0` 时不填充内圆，须用 `r0=0` 或先填起始色内圆盘。
4. **博朗跑马灯截图消失**（v1.1.1）：`renderInContext:` 读 model 层；滚动动画必须用 `CABasicAnimation(transform.translation.x)`，不要改 model `frame.x`。
5. **横屏切换 `UIApplicationInvalidInterfaceOrientation` 闪退**（v1.1.1）：`AppDelegate supportedInterfaceOrientationsForWindow:` 恒返回 `UIInterfaceOrientationMaskAllButUpsideDown`，严格方向隔离由各控制器 `supportedInterfaceOrientations` 声明执行。
6. **iOS 6 `UISlider` 自定义旋钮偏下**（v1.1.1）：旋钮画布底部需留透明垫片对齐轨道中心（收敛至 `-0.25pt`）。
7. **HLS 1s 窗口瞬时 `0 KB/s`**（v1.1.1）：采用 4s 滑动窗口 + 1.5s 指数平滑 + 6s `bitrate/8` 兜底。
8. **ICY 广告误查专辑封面**（v1.1.1）：`RRArtworkResolver +isNonMusicStreamTitle:` 过滤 `advert/commercial/sponsor/station id`。
9. **横屏 `triggerMKey:` 覆盖调谐队列**（v1.2.0 M1）：若预设台已存在于 `activeTuningPlaylist` 中则保留原队列，避免 LCD 与上一台/下一台跳回 M 键列表索引 0。
10. **iOS 6 环境约束**：手机端无 `ps/top/head/tail/awk/sort/screencapture`；`/` 分区仅剩 ~33 MB 必须装 `/var/mobile/LegacyApps/RetroRadio.app` 并建软链；禁止 `killall -9 SpringBoard`；音频测试前先 `killall -9 'Music~iphone'`。
11. **欧洲竖排根因（v1.2.0）**：`countries-110m.json` 中法属圭亚那把法国 bbox 拉至北美/南美边缘，剔除海外飞地后欧洲放大升至 `6.50×`，`xSpan=119.0pt` 呈真实东西南北分散分布。
12. **全幅抽屉与零离屏阴影（v1.2.1）**：顶沿阴影改为预烘焙 `320×8 pt @2x` 渐变条（`layer.shadowOpacity=0`）；拖拽与吸附统一使用 `UIViewAnimationOptionCurveEaseOut`，严禁 iOS 7+ `usingSpringWithDamping:`。
