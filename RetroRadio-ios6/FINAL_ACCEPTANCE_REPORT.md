# RetroRadio（iOS 6.1.3 / armv7）最终验收报告

- **项目路径**：`D:\workspace\agent\ios6\RetroRadio-ios6`
- **应用标识**：`com.example.retroradio` / `RetroRadio` / URL Scheme `retroradio://`
- **正式发布版本**：`v1.0.0`（`CFBundleVersion=5`，提交 `29ea7c4`）
- **当前工作区**：`v1.1.0-dev`（未发布；包含 P0–P2、P0P2_regression、SchemeA、FinalV2 四轮迭代；版本号尚未 bump，二进制/元数据仍为 `1.0.0` / build 5）
- **目标真机**：`iPhone4,1`（iPhone 4s / iOS 6.1.3 / armv7 / A5 / 512 MB RAM / 320×480 pt@2x）
- **验收时间**：2026-12-25（最新 FinalV2 证据 22:01–22:04）
- **当前判定**：
  - 正式 `v1.0.0`：M0 → M4 全部通过；
  - 后续四轮：真机回归全部通过，最新 FinalV2 `suite=all` **72/72**、Release `verify.sh` 全绿、CrashReporter 0 新增、冷启动 RSS `11.31 MB`；
  - **尚未完成（发版 `v1.1.0` 前必做）**：版本号提升与 Release 重建、FinalV2 10 分钟 `soak_play` 复测、首次切台 `210 ms` 尾延迟排查。

---

## 1. 里程碑与后续迭代记录

| 阶段 | 状态 | 版本 | 提交 | 证据目录 | 关键结果 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **M0** 工具链、骨架与烟雾门禁 | ✅ 通过 | `0.1.0` | `9aafe21` | `evidence/M0/` | 5 项构建门禁全绿，真机 `smoke` 5/5，RSS `9.67 MB`，0 崩溃 |
| **M1** HTTP/ICY 中继与音频引擎 | ✅ 通过 | `0.2.0` | `47708f0` | `evidence/M1/` | 真机 `audio` 16/16，实播 `metaint=8192` 与 `metaint=100`，ICY 曲目无爆音剥离，RSS `11.67 MB`，0 崩溃 |
| **M2** 静态 TLS 1.2/1.3、HLS 改写与持久化 | ✅ 通过 | `0.3.0` | `28d826d` | `evidence/M2/` | 静态链接 `LegacyNetworkKit`（OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2），真机 `network` 9/9，Radio Browser HTTPS + HTTPS MP3 + HTTPS HLS 全通，RSS `16.12 MB`，0 崩溃 |
| **M3** iOS 6 拟物 UI、烘焙缓存与切台压测 | ✅ 通过 | `0.4.0` | `9b6a6d2` | `evidence/M3/` | 4 Tab + 46pt 迷你播放条 + 复古胡桃木收音机播放页；6 张 `@2x` 真机截屏视觉审查并精修 2 处细节；`ui` 16/16，`soak_switch` 3/3（20 次均值 `8.35ms`），0 崩溃 |
| **M4** 正式图标、全量回归、10 分钟压测与封版 | ✅ 通过 | `1.0.0` | `29ea7c4` | `evidence/M4/` | `suite=all` **49/49**、`soak_play` **600.2s（4/4）**、Release 纯净包 `ENABLE_AUTOTEST=0` 全部门禁通过，装机冷启动 `10.83 MB`，0 崩溃 |
| **P0–P2** 中文目录与节点测速 | ✅ 通过 | 未发布 | 工作区 | `evidence/P0P2/` | 400 台中文目录 + 96 种子；`suite=all` **58/58**、节点页/分类条/调谐盘上线，冷启动 `10.87 MB`，0 崩溃 |
| **P0P2_regression** 回归整改 | ✅ 通过 | 未发布 | 工作区 | `evidence/P0P2_regression/` | `suite=all` **63/63**；修复节点页越界、台标串台、播放状态同步，冷启动 `11.30 MB`，0 崩溃 |
| **SchemeA** 封面链路 + 3D 翻面封面卡 | ✅ 通过 | 未发布 | 工作区 | `evidence/SchemeA/` | `suite=all` **68/68**；iTunes 专辑封面 + ICO/favicon 链路 + 3D 翻面卡，冷启动 `11.30 MB`，0 崩溃 |
| **FinalV2** 音乐律动电平表 + 流遥测 + Loading | ✅ 通过 | 未发布 | 工作区 | `evidence/FinalV2/` | `suite=all` **72/72**、Release `verify` 全绿、10 屏截图、冷启动 `11.31 MB`、0 崩溃；已知首次切台 `210 ms` 尾延迟，10 分钟 soak 待复测 |

---

## 2. 交付产物

| 产物 | 完整路径 | 体积 / 时间 | 说明 |
| :--- | :--- | ---: | :--- |
| `.deb` 最新构建 | `D:\workspace\agent\ios6\RetroRadio-ios6\packages\com.example.retroradio_1.0.0_iphoneos-arm.deb` | `2.1 MB` / 22:03 | FinalV2 代码构建，`ENABLE_AUTOTEST=0`，gzip 压缩，SHA-1 签名，`RRAutotestRunner` 符号计数 `0` |
| `.ipa` 最新构建 | `D:\workspace\agent\ios6\RetroRadio-ios6\packages\RetroRadio.ipa` | `2.1 MB` / 22:03 | 由同一 `.deb` 的 `RetroRadio.app` 打包 |
| 图标资源 | `Resources/Icon.png` (57×57) · `Icon@2x.png` (114×114) · `Icon-Small.png` (29×29) · `Icon-Small@2x.png` (58×58) | 23.5 KB | 纯 Python 4× 超采样胡桃木/黄铜/琥珀频段复古收音机图标，满幅不透明 RGB 方形 |
| 变更记录 | `CHANGELOG.md` | — | `v0.1.0` → `v1.0.0`，并新增 `Unreleased (v1.1.0-dev)` 四轮迭代记录 |
| 最终截屏 | `evidence/FinalV2/screenshots_composite.png` 与 `evidence/FinalV2/screenshots/`（10 张 `@2x` PNG） | — | 发现、华语、收藏、搜索、迷你条、播放页正面/3D 背面封面/加载态、设置、节点测速 |
| 真机证据 | `evidence/M0` … `M4`、`P0P2`、`P0P2_regression`、`SchemeA`、`FinalV2` | — | `verify` / `autotest.log` / CrashReporter diff / Release 冷启动日志；`.theos/` 与 `packages/` 为本地构建产物不入库 |

> 说明：最新包仍以 `1.0.0` 命名，是因其元数据尚未 bump；FinalV2 的 72 项真机断言即针对该 Release 构建。正式发布 `v1.1.0` 时应重新打包并更新包名。

---

## 3. 核心门禁与实测指标

### 3.1 静态与打包门禁（`evidence/FinalV2/verify.txt`，ENABLE_AUTOTEST=0 Release）
- **Mach-O**：`ARM V7 EXECUTE PIE`（PASS）
- **系统版本 / SDK**：`LC_VERSION_MIN_IPHONEOS version 6.0 / sdk 6.1`（PASS）
- **代码签名**：`ldid -h` 输出 `Hash choices=sha1`（PASS）
- **禁用 iOS 7+ 符号（三路扫描）**：`NSURLSession` / `MPRemoteCommandCenter` / `UIVisualEffectView` / `NSLayoutConstraint` / `CIQRCodeGenerator` / `UIAlertController` / `WKWebView` / `preferredStatusBarStyle` / `UIViewPropertyAnimator` / `preferredFramesPerSecond` 的 `otool` / `strings` / `nm` 计数全 `0`（PASS）
- **包压缩与脚本权限**：`control.tar.gz` + `data.tar.gz`（gzip），`postinst`/`postrm` 均为 `-rwxr-xr-x` 且 LF 换行（PASS）
- **TLS 与静态链接**：`ca-bundle.crt`（189,475 B）随包，无动态 `libcurl`/`libssl`/`libcrypto` 依赖（PASS）
- **构建隔离**：`ENABLE_AUTOTEST=0` 下 `RRAutotestRunner strings=0`（PASS）
- **图标尺寸**：`57×57`、`114×114`、`29×29`、`58×58` 全部校验通过（PASS）
- **数据分区安装**：实际 bundle 安装于 `/var/mobile/LegacyApps/RetroRadio.app`，`/Applications/RetroRadio.app` 为软链；`/` 分区增量 `0 KB`（PASS）
- **身份与资源**：`Info.plist` / `control` 版本一致 `1.0.0`，`UIBackgroundModes=audio` 存在，无 `UIPrerenderedIcon`；`chinese_catalog.json`（169,445 B）与 `RRNodeProbeViewController` 已链接（PASS）
- **编译警告**：保留 `-Werror`，仅存在预期内链接提示 `ld: warning: building for iOS 6.0.0 is deprecated`

### 3.2 `suite=all` 四轮回归汇总（均以各轮 `autotest.log` 原始日志为准）

| 迭代 | 断言 / 失败 | 20 次切台 avg / max | 峰值 RSS | `rss5 → rss20`（delta） | 结束 RSS |
| :--- | :--- | :--- | ---: | :--- | ---: |
| P0–P2 | **58 / 0** | `8.70 ms` / `12.32 ms` | `35.71 MB` | `35.32 → 35.55 MB` (`+0.23 MB`) | `35.55 MB` |
| P0P2_regression | **63 / 0** | `12.53 ms` / `52.39 ms` | `38.00 MB` | `37.54 → 38.00 MB` (`+0.46 MB`) | `38.00 MB` |
| SchemeA | **68 / 0** | `9.41 ms` / `12.21 ms` | `43.41 MB` | `41.28 → 41.94 MB` (`+0.66 MB`) | `41.95 MB` |
| **FinalV2（最新）** | **72 / 0** | `20.15 ms` / `210.00 ms` | `43.27 MB` | `41.50 → 43.27 MB` (`+1.77 MB`) | `43.27 MB` |

> **口径修正**：`evidence/FinalV2/REPORT.md` 与 `evidence/SchemeA/REPORT.md` 早期版本中的性能数字与各自 `autotest.log` 不一致，现已按原始日志修正；本表与 `autotest.log` 一致。
>
> **性能备注**：FinalV2 的 20 次切台均值 `20.15 ms` 仍通过 `<25 ms` 门禁，但第 1 次切台 `main=210.00 ms` 为明显尾延迟（单次最大），当前门禁未约束 max/p95，已列为发版前待办。

FinalV2 关键真机断言（摘自 `evidence/FinalV2/autotest.log`）：
- `meter_bars_strictly_inside_bezel`：`bezel={{0, 0}, {72, 12}} clips=1 barsInside=5`
- `stream_telemetry_throughput_live`：`rate=2.9KB/s bufferBar=44.9px rxPulse=56->62 energy=0.459..0.587 bars=3.00..4.71`
- `audio_meter_reacts_and_pauses`：`energy=0.459..0.587 bars=3.00..4.71 pausedDL=paused pausedBars=0.00 resumedDL=running`
- `now_playing_3d_flip_cover`：`back=visible inNP={{24, 76}, {272, 160}} overflow=0 shadow=0 labelsOK=yes source=ALBUM ART backToFront=ok displayLinkPausedOnBack=yes resumed=yes`
- `loading_state_ui_verified`：`state=Buffering stage=正在建立连接… miniSpin=yes npSpin=yes cellSpin=yes shot=yes`
- `icy_album_artwork_resolved`：`icy=yes resolved=YES degraded=no attempts=3 successes=3 failures=0 source=ALBUM ART infoArtwork=yes uuidMatch=yes`
- `image_cache_https_decoded`：`hit=800 decoded=3 failed=0 httpsDecoded=3 ico=0 stationArt=yes albumArt=yes`（整轮结束累计 `ico=8`）
- `ui_rss_under_55mb`：`40.32MB`；CrashReporter 新增 **0**

### 3.3 10 分钟连续直播稳定性测试（`evidence/M4/soak_play/autotest.log`）
- **测试电台**：`101 Smooth Jazz`（HTTP/ICY MP3）
- **持续时长**：**`600.2 s`（10 分钟）**，采样 `10/10` 全程处于 `Playing`
- **累计转发音频**：**`14,939,696 B`（约 14.25 MB）**
- **ICY 曲目自动切换**：`meta=5`，实时识别 `Brian Simpson (featuring Peter White) - Lost In Love` → `Stan Berger - Easy Chair` → `Advert: - Live365 - Advertisement`
- **RSS 曲线**：`start=17.36 MB → min1=16.53 MB → min5=16.57 MB → min10=16.66 MB`（`delta=-0.70 MB`，完全走平无泄漏）
- **CrashReporter 新增**：**0**
- **状态说明**：该 10 分钟 soak 仅在 `v1.0.0`（M4）构建上执行；FinalV2 修改了 `RRStreamRelay` 能量分析并新增 `CADisplayLink`，**尚未重跑 600 s soak**，需在 `v1.1.0` 发版前补测。

### 3.4 Release 纯净包冷启动自检（ENABLE_AUTOTEST=0）
- `evidence/M4/release_launch.log`：`ver=1.0.0 rss=10.83MB`，0 崩溃；
- `evidence/FinalV2/release_launch.log`：`ver=1.0.0 rss=11.31MB`，0 崩溃：
```text
[2026-12-25 22:03:51.747] RRHTTPClient initialized isolated LNK control+media channels (ca=/Applications/RetroRadio.app/ca-bundle.crt)
[2026-12-25 22:03:51.759] RetroRadio launched bundle=com.example.retroradio ver=1.0.0 rss=11.31MB
[2026-12-25 22:03:52.169] IMG disk-hit hit=1 decoded=0 failed=0 httpsDecoded=0 ico=0 http://101smoothjazz.com/favicon.ico
[2026-12-25 22:03:52.208] openURL: retroradio://
```
- 设备端 `/var/mobile/retroradio_autotest.trigger` 与临时截屏已清理。

---

## 4. 真机实测验证的电台与协议清单

| 协议类型 | 电台名称 | 流地址 | 真机验证结果 |
| :--- | :--- | :--- | :--- |
| **HTTP/ICY (MP3)** | 101 Smooth Jazz | `http://jking.cdnstream1.com/b22139_128mp3` | ✅ 起播 ~3.1s，`metaint=8192`，连续 10 分钟稳定播放 |
| **HTTP/ICY (MP3)** | NPR 24H News | `http://npr-ice.streamguys1.com/live.mp3` | ✅ 切台即播，状态推进正常 |
| **HTTP/ICY (MP3)** | YourClassical Relax | `http://relax.stream.publicradio.org/relax.mp3` | ✅ 高频 `metaint=100` ICY 剥离无误，曲目中文/西文标题准确 |
| **HTTPS TLS 1.2+ (MP3)** | Replay News 中文新闻 | `https://replaynewszh.ice.infomaniak.ch/replaynewszh-128.mp3` | ✅ 经 `LegacyNetworkKit` 转发，`metaint=16000`，`178 KB+` 正常播放 |
| **HTTPS HLS (`.m3u8`)** | CNR-1 中国之声 | `https://ngcdn001.cnr.cn/live/zgzs/index.m3u8` | ✅ `RRStreamRelay` 改写分片，`elapsed=923ms`，`pl=2 seg=1`，`156 KB+` 正常播放 |
| **HTTPS Directory API** | Radio Browser（`de1` 等） | `https://de1.api.radio-browser.info` | ✅ 全球热门 + 华语目录/主题查询/节点并发测速正常；FinalV2 现场 2/4 节点可用 |

内置 `Resources/seed_stations.json` 共 96 台（原 12 条跨协议种子 + 84 台中文），`Resources/chinese_catalog.json` 400 台；UI 华语目录去重合并后显示 441 台。

---

## 5. 与原计划文档的有意校正（基于真机实测）

1. **安装路径改为数据分区软链**：设备 `/` 仅剩 `33 MB` 可用，且 iOS 6 会把直接放在 `/Applications` 的实体 bundle 视为系统应用而跳过图标圆角遮罩。故采用 `/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链（`postrm` 带 `$1=remove|purge` 守卫）。
2. **移除 `UIPrerenderedIcon = true`**：iOS 6 上设置该键会禁用 SpringBoard 圆角遮罩导致图标变方角。现仅保留 `CFBundleIconFile` + `CFBundleIconFiles`，素材为满幅不透明 RGB 方形。
3. **直接复用冻结的 `LegacyNetworkKit`**：通过 `../LegacyNetworkKit/LegacyNetworkKit.mk` 静态接入 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2，并按控制面/媒体面拆分为两个独立 `LNKClient` 线程。

---

## 6. 建议人工复核项与发布前待办

### 发布前必须完成
1. **版本号提升与重建**：统一修改 `control`、`Resources/Info.plist`（`CFBundleShortVersionString` / `CFBundleVersion`）与 `RRHTTPClient` UA 中的版本号（建议 `1.1.0` / build `6`），重建 Release `.deb`/`.ipa`，重跑 `verify.sh` 与 `suite=all`。
2. **FinalV2 10 分钟 soak 复测**：对最终 `v1.1.0` 包执行 `soak_play` 600 s，确认新增能量分析与 `CADisplayLink` 无泄漏。
3. **首次切台 210 ms 尾延迟**：定位第 1 次 `playStation:` 的主线程阻塞源；同时给 `soak_20_avg_switch_under_25ms` 增加 `max` / `p95` 约束，避免均值掩盖卡顿。

### 人工体验复核（非阻塞）
4. **外放音质与 ICY 切换听感**：自动化已验证字节转发与 `metaint=100/8192/16000` 准确剥离，仍需戴耳机/外放确认无杂音、`MPVolumeView` 旋钮与线控上/下一台手感。
5. **桌面图标圆角与锁屏界面**：确认胡桃木图标圆角光泽与锁屏控制卡片、3D 翻面动画观感。
6. **熄屏长时间后台续航**：本次 10 分钟 soak 为前台实播；日常熄屏听广播数小时需按实际 Wi-Fi 省电观察重连体验。
7. **数据来源与第三方许可**：电台目录来自公开列表与 Radio Browser，分发前补充来源/许可说明及 OpenSSL、libcurl、zlib 许可声明。
8. **已知轻微视觉细节**：列表底部非活跃提示行在无迷你条时可能露出下一行上半截（滚动列表正常现象）；`DisclosureIndicator` 右侧容器背景与主内容区一致。
