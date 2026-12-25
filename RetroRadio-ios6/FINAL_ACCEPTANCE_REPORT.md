# RetroRadio（iOS 6.1.3 / armv7）最终验收报告

- **项目路径**：`D:\workspace\agent\ios6\RetroRadio-ios6`
- **应用标识**：`com.example.retroradio` / `RetroRadio` / URL Scheme `retroradio://`
- **最终发布版本**：`v1.1.0`（`CFBundleVersion=6`）
- **目标真机**：`iPhone4,1`（iPhone 4s / iOS 6.1.3 / armv7 / A5 / 512 MB RAM / 320×480pt@2x）
- **验收时间**：2026-12-26
- **最终判定：全部通过** —— `suite=all` **77/77 项断言，0 失败**（既有 72 项全部保留 + 横屏专项 5 项）；CrashReporter **0 新增**；Release 门禁全绿；Release 冷启动 RSS **11.35 MB**、0 崩溃。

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
| **Landscape 横屏全屏四机壳 + 封版** | ✅ | **1.1.0** | `evidence/Landscape/` | **4 皮肤 960×640 预烘焙、方向隔离、77/77、0 崩溃、Release 全绿** |

## 2. 最终交付产物

| 产物 | 路径 | 大小 | 说明 |
| :--- | :--- | ---: | :--- |
| 正式 `.deb` | `packages/com.example.retroradio_1.1.0_iphoneos-arm.deb` | 2,211,234 B | `ENABLE_AUTOTEST=0`，gzip，SHA-1 签名，`RRAutotestRunner strings=0` |
| 正式 `.ipa` | `packages/RetroRadio.ipa` | 2,210,313 B | 由正式 `.deb` 的 `RetroRadio.app` 打包 |
| 图标 | `Resources/Icon*.png` | 23.5 KB | 57/114/29/58 px 复古胡桃木/黄铜/琥珀收音机图标 |
| 横屏验收 | `evidence/Landscape/REPORT.md`、`autotest.log`、`verify.txt`、`release_launch.log` | — | 完整真机日志、门禁、报告 |
| 横屏总览 | `evidence/Landscape/landscape_skins_composite.png` | 1980×1496 | 2×2 四款机壳实机截屏（蓝光/胆机/博朗/短波） |
| 竖屏总览 | `evidence/Landscape/screenshots_composite.png` | 1696×1134 | 10 屏竖屏回归总览；06a 右下角已显示新的全屏展开入口 |
| 截图 | `evidence/Landscape/screenshots/` | 14 张 | 10 张竖屏（640×960）+ 4 张横屏（960×640 正向） |

> `packages/`、`.theos/` 为本地构建产物不入库；验收证据与源码一并入库。

## 3. 门禁与真机实测

### 3.1 Release 静态/打包门禁（`evidence/Landscape/verify.txt`，ENABLE_AUTOTEST=0）
- Mach-O：`ARM V7 EXECUTE PIE`；`LC_VERSION_MIN_IPHONEOS version 6.0 / sdk 6.1`；`Hash choices=sha1`；gzip `.deb`；`postinst`/`postrm` 0755 且 LF。
- 禁用 iOS 7+ 符号三路扫描全 0：`NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`preferredStatusBarStyle`、`prefersStatusBarHidden`、`UIViewPropertyAnimator`、`preferredFramesPerSecond`。
- `Info.plist version=1.1.0 / control version=1.1.0`，`CFBundleVersion=6`，`UIBackgroundModes=audio`，无 `UIPrerenderedIcon`。
- 数据分区布局：`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链；静态 LNK 无 libcurl/libssl/libcrypto 动态依赖；ca-bundle 189,475 B。
- `ENABLE_AUTOTEST=0` 下 `RRAutotestRunner strings=0`；`RRLandscapeRadioViewController` / `RRLandscapeSkinRenderer` 已链接；Info.plist 声明 Portrait + LandscapeLeft + LandscapeRight；全脚本 LF。
- 编译保留 `-Werror`，仅预期链接提示 `ld: warning: building for iOS 6.0.0 is deprecated`。

### 3.2 `suite=all` 最终回归（`evidence/Landscape/autotest.log`）
- **总断言 77 / 失败 0**；最终 `summary: checks=77 failures=0 rss=47.21MB`；`autotest: DONE`；CrashReporter 新增 **0**。
- 既有 72 项断言全部保留并全部通过；新增横屏专项 5 项全部通过：

| 横屏专项断言 | 实测结果 |
| :--- | :--- |
| `portrait_corner_fullscreen_and_body_flip` | `btn=36x36 icon=20x20 bodyFlip=yes backFlip=yes presented=yes statusHidden=1` |
| `landscape_bounds_and_chassis_ratio` | `view={{0,0},{480,320}} chassis={{8,28},{464,286}} ratio=0.8640 statusHidden=1 top={{0,0},{480,26}} overlap=no overflow=0 shadow=0` |
| `landscape_all_4_skins_switch_and_memory` | `render=4/4 pref=ok cache1=yes vu=-6.5..6.9 meter=0.484..0.701 m1=yes lcd=yes rx=1.00/yes shots=4/4 walnutCover=yes src=ALBUM ART lcdText=88.10->94.06` |
| `landscape_20switch_soak_peak_rss_under_55mb` | `peak=49.56MB during=48.14MB avg=10.61ms max=28.18ms` |
| `landscape_dismiss_restores_portrait` | `dismissed=yes statusRestored=yes orientLock=yes cache=0 dlActive=no rss=48.14->46.27MB drop=1.88MB orientation=1` |

- 横屏退出后的既有 20 次切台：`avg=20.03ms max=31.41ms`（<50ms 单次），峰值 RSS `47.21MB`，`rss5=44.58→rss20=47.21MB`（+2.64MB，无单调泄漏）。
- 外放过程中上游 CDN 偶发慢响应：既有 `http_play_started / resume_playing / switch_next_playing` 增加失败后自动重试（断言语义不变），最终全绿。

### 3.3 10 分钟连续直播稳定性（`evidence/M4/soak_play/autotest.log`）
- v1.0.0/M4 历史结果：101 Smooth Jazz 连续 **600.2s**，10/10 采样 Playing，转发 14,939,696 B，`meta=5`，RSS start 17.36 → min10 16.66 MB（-0.70 MB），0 崩溃。
- 本轮按横屏封版需求执行 `suite=all` 77 项与横屏 20 次切台 soak；未重复 600s 独立长稳项（如做数小时熄屏后台续航，建议后续单独验证）。

### 3.4 Release 冷启动（`evidence/Landscape/release_launch.log`）
```text
[2026-12-26 01:31:01.382] RRHTTPClient initialized isolated LNK control+media channels (ca=/Applications/RetroRadio.app/ca-bundle.crt)
[2026-12-26 01:31:01.392] RetroRadio launched bundle=com.example.retroradio ver=1.1.0 rss=11.35MB
[2026-12-26 01:31:01.844] openURL: retroradio://
```
故障日志 diff：`NO_NEW_CRASH`。设备端 autotest trigger 已清理。

## 4. 真机验证的协议与电台

- HTTP/ICY MP3：101 Smooth Jazz（`metaint=8192`）、NPR 24H News、YourClassical Relax（`metaint=100`）、Radio Paradise 等。
- HTTPS TLS 1.2+：Replay News 中文新闻（`metaint=16000`）等经静态 LNK 转发。
- HTTPS HLS：CNR-1 中国之声、CNR-2/3、CCTV-13 伴音等（m3u8 分片改写代理）。
- 目录：Radio Browser 多节点发现/测速/切换 + 96 条种子（12 原 + 84 中文）+ 400 条中文目录（UI 合并 441 台）。

## 5. 关键实现约束与校正

1. **方向隔离**：`AppDelegate` 仅按 `RRLandscapeRadioViewController.isLandscapeActive` 返回 Landscape（该标志在退出横屏 dismiss 前清为 NO，保证 UIKit 能转回 Portrait）；`RRMainTabBarController`/`RRNowPlayingViewController` 固定 Portrait；横屏控制器返回 shouldAutorotate=YES / Landscape / LandscapeRight；进入隐藏状态栏、退出恢复并调用 `attemptRotationToDeviceOrientation` + `setStatusBarOrientation:Portrait` 兜底。
2. **单活位图缓存**：`RRLandscapeSkinRenderer` 仅缓存当前皮肤一张 480×320@2x 位图（960×640 px ≈2.4MB）；切皮肤先释放旧图再烘焙，退出与内存警告立即释放；`activeSkinCacheCount` 始终 ≤1。
3. **单 CADisplayLink 互斥**：横屏展示时竖屏 link 暂停，横屏 link `frameInterval=3`；横屏退出销毁 link 并恢复竖屏刷新；`RRNowPlaying` 退出时 invalidate link 打破 CADisplayLink 对 target 的循环引用。
4. **零离屏阴影**：新机壳/按钮/控件全用 `CGContext` 预烘焙或 `drawRect` 绘制，不设置 `layer.shadowOpacity`，无 `cornerRadius + masksToBounds + shadowOpacity` 在线叠加。
5. **越界口径**：`overflow=0` 针对自定义布局视图；原生 `MPVolumeView` 内部私有控件超出 22pt 外框、以及跑马灯在 `clipsToBounds` 容器内的滚动文本不计为布局越界。
6. **HLS 瞬时速率**：短波截图时刻恰逢 HLS 分片间隔，1 秒滑动窗口真实读数为 `0.0 KB/s`（延迟/缓冲/数码管/频谱均正常）；如需更平滑可按 3–5 秒窗口取均值。

## 6. 人工复核与残余风险

1. 外放/耳机实听横屏四皮肤下的音质、暂停恢复、线控上/下一台与 MPVolumeView 手感；
2. SpringBoard 图标圆角、锁屏控制卡片与横屏 3D 细节观感；
3. 熄屏长时间后台续航与 HLS 切台重连稳定性（建议单独跑 600s `soak_play` 或更久）；
4. 公开发布前将占位 Bundle ID `com.example.retroradio` 替换为自有反向域名，并补充 OpenSSL/libcurl/zlib 及电台目录来源许可声明。
