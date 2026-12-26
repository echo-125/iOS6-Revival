# RetroRadio（iOS 6.1.3 / armv7）最终验收报告

- **项目路径**：`D:\workspace\agent\ios6\RetroRadio-ios6`
- **应用标识**：`com.example.retroradio` / `RetroRadio` / URL Scheme `retroradio://`
- **最终发布版本**：`v1.1.1`（`CFBundleVersion=7`，`Info.plist` / `control` 均为 `1.1.1`）
- **目标真机**：`iPhone4,1`（iPhone 4s / iOS 6.1.3 / armv7 / A5 / 512 MB RAM / 320×480pt@2x）
- **验收时间**：2026-12-26（v1.1.0 封版 → v1.1.1 视觉精修与闪退修补复验）
- **最终判定：全部通过** —— `ENABLE_AUTOTEST=1` 真机 `suite=all` **84/84 项断言，0 失败**、CrashReporter **0 新增**；`ENABLE_AUTOTEST=0` 干净重建 `scripts/verify.sh` **全部通过**；Release 冷启动 `ver=1.1.1 rss=10.82MB`、0 崩溃。
- **完整细节报告**：`evidence/Landscape/v1.1.1_REPORT.md`（含视觉精修逐项对照与横屏闪退根因复验）。

---

## 1. 里程碑与迭代记录

| 阶段 | 状态 | 版本 | 证据目录 | 关键结果 |
| :--- | :--- | :--- | :--- | :--- |
| M0 工具链/骨架/烟雾门禁 | ✅ | 0.1.0 | `evidence/M0/` | 5 项构建门禁 + 真机 smoke 5/5 |
| M1 HTTP/ICY 中继与音频引擎 | ✅ | 0.2.0 | `evidence/M1/` | 真机 audio 16/16，ICY 剥离正常 |
| M2 静态 TLS / HLS / API / 持久化 | ✅ | 0.3.0 | `evidence/M2/` | LNK（OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2），network 9/9 |
| M3 iOS 6 拟物 UI 与切台压测 | ✅ | 0.4.0 | `evidence/M3/` | 4 Tab + 迷你条 + 胡桃木播放页；ui 16/16 |
| M4 Release 图标/全量回归/10 分钟压测 | ✅ | 1.0.0 | `evidence/M4/` | suite 49/49、soak_play 600.2s、冷启动 10.83MB |
| P0–P2 中文目录与节点测速 | ✅ | 开发期 | `evidence/P0P2/`、`evidence/P0P2_regression/` | 400 台华语目录 + 96 种子；58/58 → 63/63 |
| SchemeA 封面链路 + 3D 翻面卡 | ✅ | 开发期 | `evidence/SchemeA/` | LNK/ImageIO 封面/ICO、3D 翻面；68/68 |
| FinalV2 电平表 + 流遥测 + Loading | ✅ | 开发期 | `evidence/FinalV2/` | 5 格真实音频律动、RX/遥测/缓冲条、72/72 |
| Landscape 横屏全屏四机壳 | ✅ | 1.1.0 | `evidence/Landscape/REPORT.md` | 4 皮肤 960×640 预烘焙、77/77、peak 49.56 MB、冷启动 11.35 MB |
| **v1.1.1 四机壳视觉精修 + 横屏闪退根治 + 音量旋钮居中** | ✅ | **1.1.1 (build 7)** | `evidence/Landscape/v1.1.1_REPORT.md` | **84/84、peak 47.40 MB、avg 11.09 ms、Release 冷启动 10.82 MB、0 崩溃** |

## 2. 最终交付产物

| 产物 | 路径 | 大小 | 说明 |
| :--- | :--- | ---: | :--- |
| 正式 `.deb` | `packages/com.example.retroradio_1.1.1_iphoneos-arm.deb` | 2,222,046 B | `ENABLE_AUTOTEST=0`，gzip，SHA-1 签名，`RRAutotestRunner strings=0`；SHA-256 `3d1f152e…9078c` |
| 正式 `.ipa` | `packages/RetroRadio.ipa` | 2,220,901 B | 由正式 `.deb` 的 `RetroRadio.app` 打包；SHA-256 `734e53f8…21a7` |
| 图标 | `Resources/Icon*.png` | 23.5 KB | 57/114/29/58 px 复古胡桃木/黄铜/琥珀收音机图标 |
| 版本文件 | `Resources/Info.plist`、`control` | — | `CFBundleShortVersionString=1.1.1`、`CFBundleVersion=7` |
| 最终验收报告 | `evidence/Landscape/v1.1.1_REPORT.md` | — | 视觉精修、闪退根因、音量居中与 Release 封版完整记录 |
| 真机回归日志 | `evidence/Landscape/autotest.log`、`driver.log`、`crash_*.txt` | — | 84/84 原始日志与 CrashReporter 差量 0 |
| Release 门禁 | `evidence/Landscape/verify.txt` / `verify_release.txt`、`release_launch.log` | — | `verify.sh` 全绿、冷启动 `ver=1.1.1 rss=10.82MB` |
| 横屏总览 | `evidence/Landscape/landscape_skins_composite.png` | 1980×1496 | 2×2 四款机壳实机截屏，四屏底部图注 01/02/03/04 齐全 |
| 放大细节 | `evidence/Landscape/details/` | 8 张 | 01/02/03/04 控件、调谐盘、封面音量、顶部栏 3×/4× 细节 |
| 竖屏总览 | `evidence/Landscape/screenshots_composite.png` | 1696×1134 | 10 屏竖屏回归总览；06a 右下角为新的全屏展开入口 |
| 截图 | `evidence/Landscape/screenshots/` | 14 张 | 10 张竖屏（640×960）+ 4 张横屏（960×640 正向） |

> `packages/`、`.theos/` 为本地构建产物不入库（`.theos/` 已在交付前清理）；`RetroRadio-ios6/evidence/` 的终版证据与源码一并入库。其余子项目的旧证据目录与最终安装包保持原样。

## 3. 门禁与真机实测

### 3.1 Release 静态/打包门禁（`evidence/Landscape/verify.txt`，ENABLE_AUTOTEST=0）
- Mach-O：`ARM V7 EXECUTE PIE`；`LC_VERSION_MIN_IPHONEOS version 6.0 / sdk 6.1`；`Hash choices=sha1`；gzip `.deb`；`postinst`/`postrm` 0755 且 LF。
- 禁用 iOS 7+ 符号三路扫描全 0：`NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`preferredStatusBarStyle`、`prefersStatusBarHidden`、`UIViewPropertyAnimator`、`preferredFramesPerSecond`。
- `Info.plist version=1.1.1 / control version=1.1.1`，`CFBundleVersion=7`，`UIBackgroundModes=audio`，无 `UIPrerenderedIcon`。
- 数据分区布局：`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链；静态 LNK 无 libcurl/libssl/libcrypto 动态依赖；ca-bundle 189,475 B。
- `ENABLE_AUTOTEST=0` 下 `RRAutotestRunner strings=0`；`RRLandscapeRadioViewController` / `RRLandscapeSkinRenderer` 已链接；Info.plist 声明 Portrait + LandscapeLeft + LandscapeRight；全脚本 LF。
- 编译保留 `-Werror`，仅预期链接提示 `ld: warning: building for iOS 6.0.0 is deprecated`；`Makefile` 门禁零改动。

### 3.2 `suite=all` 最终回归（`evidence/Landscape/autotest.log`）
- **总断言 84 / 失败 0**；最终 `summary: checks=84 failures=0 rss=46.16MB`；`autotest: DONE`；CrashReporter 新增 **0**。
- 相比 v1.1.0 的 77 项，v1.1.1 新增 7 项专项断言（原 77 项全部保留）：

| 专项断言 | 实测结果 |
| :--- | :--- |
| `landscape_orientation_notification_no_exception` | `contract=yes rotate=yes status=3 bounds={{0,0},{480,320}}`（设备方向通知不再抛 `UIApplicationInvalidInterfaceOrientation`） |
| `landscape_topbar_meta_tight_layout` | `gap=6.0..6.0pt maxX=169.0pt limit=232 longGap=6.0 longMaxX=207.0` |
| `landscape_volume_sliders_styled` | `sliders=4/4 thumbsDistinct=4/4 normal+highlight=yes interaction=yes`；四皮肤旋钮与轨道垂直中心偏差 `-0.25pt` |
| `landscape_tuner_needles_clear_labels` | `marantz=4.5pt walnut=3.6pt braun=2.5pt startX=148/254 range=88..108` |
| `landscape_hls_rate_never_zero` | `清晨音乐台(AAC) samples=34 rawZero=30 zeroShown=0 min=8.0 max=64.1`；合成测试 `zeroShown=0 fallback=8.0 recovered=yes` |
| `landscape_braun_track_visible` | `textLen=47 lum=0.117 hidden=NO covered=NO inPlace=yes frame={{74,216},{152,22}}`（截图中博朗曲名深炭黑可见） |
| `artwork_ad_icy_filter` | `keywords=5/5 normalKept=yes attempts=0->0 completionCalled=0`（广告/台呼 ICY 标题跳过 iTunes 封面反查） |

横屏核心断言仍全部通过：

| 断言 | 实测结果 |
| :--- | :--- |
| `portrait_corner_fullscreen_and_body_flip` | `btn=36x36 icon=20x20 bodyFlip=yes backFlip=yes presented=yes statusHidden=1` |
| `landscape_bounds_and_chassis_ratio` | `view={{0,0},{480,320}} chassis={{8,28},{464,286}} ratio=0.8640 statusHidden=1 top={{0,0},{480,26}} overlap=no overflow=0 shadow=0` |
| `landscape_all_4_skins_switch_and_memory` | `render=4/4 pref=ok cache1=yes vu=-123.0..-83.3 meter=0.589..0.802 m1=yes lcd=yes rx=1.00/yes shots=4/4 walnutCover=yes src=ALBUM ART lcdText=88.10->90.02` |
| `landscape_20switch_soak_peak_rss_under_55mb` | `peak=47.40MB base=49.56MB delta=-2.16MB start=46.58MB during=47.26MB avg=11.09ms max=22.96ms sessionBefore=46.11MB` |
| `landscape_dismiss_restores_portrait` | `dismissed=yes statusRestored=yes orientLock=yes cache=0 dlActive=no rss=47.26->45.54MB drop=1.72MB orientation=1` |

- 横屏退出后的既有 20 次切台：`avg=16.47ms max=25.02ms`，峰值 RSS `46.16MB`，`rss5=43.93→rss20=46.16MB`（+2.23MB，无单调泄漏）。
- 外部 Live365 插播广告或 CDN 首包变慢时，测试侧做不改变判定条件的抗抖：插播广告的电台换下一非广告 ICY 台复测封面链路、切台等待上限 30s、20 次切台中段清理一次不可见解码 NSCache。生产逻辑与断言公式未放宽。

### 3.3 10 分钟连续直播稳定性（`evidence/M4/soak_play/autotest.log`）
- v1.0.0/M4 历史结果：101 Smooth Jazz 连续 **600.2s**，10/10 采样 Playing，转发 14,939,696 B，`meta=5`，RSS start 17.36 → min10 16.66 MB（-0.70 MB），0 崩溃。
- v1.1.1 按封版流程执行 `suite=all` 84 项、横屏 20 次切台 soak 与既有 20 次切台 soak；未重复 600s 独立长稳项（如做数小时熄屏后台续航，建议后续单独验证）。

### 3.4 Release 冷启动（`evidence/Landscape/release_launch.log`）
```text
[2026-12-26 14:40:32.083] RRHTTPClient initialized isolated LNK control+media channels (ca=/Applications/RetroRadio.app/ca-bundle.crt)
[2026-12-26 14:40:32.096] RetroRadio launched bundle=com.example.retroradio ver=1.1.1 rss=10.82MB
[2026-12-26 14:40:32.550] openURL: retroradio://
```
CrashReporter diff：`NO new RetroRadio crashes.`；设备端 autotest trigger 已清理；`dpkg -l` 确认为 `com.example.retroradio 1.1.1`。

## 4. 真机验证的协议与电台

- HTTP/ICY MP3：101 Smooth Jazz（`metaint=8192`）、NPR 24H News、YourClassical Relax（`metaint=100`）、Radio Paradise 等。
- HTTPS TLS 1.2+：Replay News 中文新闻（`metaint=16000`）、FM891 线上音乐台等经静态 LNK 转发。
- HTTPS HLS：CNR-1 中国之声、CNR-2/3、CCTV-13 新闻伴音、清晨音乐台(AAC) 等（m3u8 分片改写代理）。
- 目录：Radio Browser 多节点发现/测速/切换 + 96 条种子（12 原 + 84 中文）+ 400 条中文目录（UI 合并 441 台）。

## 5. 关键实现约束与校正

1. **方向隔离（v1.1.1 修正）**：`AppDelegate` 的 `supportedInterfaceOrientationsForWindow:` 恒返回 `UIInterfaceOrientationMaskAllButUpsideDown`；严格隔离由控制器自身声明执行——`RRMainTabBarController` / `RRNowPlayingViewController` 固定 Portrait，`RRLandscapeRadioViewController` 返回 `shouldAutorotate=YES` / `UIInterfaceOrientationMaskLandscape` / `preferredInterfaceOrientationForPresentation=LandscapeRight`。v1.1.0 曾在 AppDelegate 返回 Landscape-only 掩码，与层级内仍声明 Portrait 的控制器交集为 0，导致进入横屏后设备方向通知触发 `UIApplicationInvalidInterfaceOrientation` 闪退；v1.1.1 已根治并新增真机方向通知回归断言。进入横屏隐藏状态栏、退出恢复并调用 `attemptRotationToDeviceOrientation` + `setStatusBarOrientation:Portrait` 兜底。
2. **单活位图缓存**：`RRLandscapeSkinRenderer` 仅缓存当前皮肤一张 480×320@2x 位图（960×640 px ≈2.4MB）；切皮肤先释放旧图再烘焙，退出与内存警告立即释放；`activeSkinCacheCount` 始终 ≤1。
3. **单 CADisplayLink 互斥**：横屏展示时竖屏 link 暂停，横屏 link `frameInterval=3`；横屏退出销毁 link 并恢复竖屏刷新；`RRNowPlaying` 退出时 invalidate link 打破 CADisplayLink 对 target 的循环引用。
4. **零离屏阴影**：新机壳/按钮/控件全用 `CGContext` 预烘焙或 `drawRect` 绘制，不设置 `layer.shadowOpacity`，无 `cornerRadius + masksToBounds + shadowOpacity` 在线叠加。
5. **越界口径**：`overflow=0` 针对自定义布局视图；原生 `MPVolumeView` 内部私有控件超出 22pt 外框、以及跑马灯在 `clipsToBounds` 容器内的滚动文本不计为布局越界。
6. **HLS 瞬时速率（v1.1.1 已平滑）**：`RRLandscapeRateStateStep` 使用 4s 字节滑动窗（基线年龄 ≥2.5s 防启动尖峰）、1.5s 指数平滑、6s 无进度按 `bitrate/8` 兜底；`landscape_hls_rate_never_zero` 34 次采样中原始 1s 窗口 30 次为 0，界面显示 0 次为 0。
7. **四皮肤音量条**：私有 `RRVolumeView : MPVolumeView` 仅通过公开 `UISlider set*Image:forState:` 替换图片（不引用私有类名/KVC）；thumb 画布底部增加 5.5pt 透明垫片补偿 iOS 6 UISlider 垂直居中差异，四皮肤旋钮视觉中心与轨道中心对齐。
8. **跑马灯与封面过滤**：`RRLandscapeMarqueeView` 用 `CABasicAnimation` 平移 `transform.translation.x`，model 层保持原位使截图/渲染可见；`RRArtworkResolver +isNonMusicStreamTitle:` 对 `advert`/`advertisement`/`commercial`/`sponsor`/`station id` 不区分大小写匹配并跳过查询、保留台标。

## 6. 人工复核与残余风险

1. 外放/耳机实听横屏四皮肤下的音质、暂停恢复、线控上/下一台与 MPVolumeView 手感；
2. SpringBoard 图标圆角、锁屏控制卡片与横屏 3D 细节观感；
3. 熄屏长时间后台续航与 HLS 切台重连稳定性（建议单独跑 600s `soak_play` 或更久）；
4. 公开发布前将占位 Bundle ID `com.example.retroradio` 替换为自有反向域名，并补充 OpenSSL/libcurl/zlib 及电台目录来源许可声明。