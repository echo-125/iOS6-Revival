# RetroRadio（iOS 6.1.3 / armv7）最终验收报告

- **项目路径**：`D:\workspace\agent\ios6\RetroRadio-ios6`
- **应用标识**：`com.example.retroradio` / `RetroRadio` / URL Scheme `retroradio://`
- **最终版本**：`v1.0.0`（`CFBundleVersion=5`）
- **目标真机**：`iPhone4,1`（iPhone 4s / iOS 6.1.3 / armv7 / A5 / 512 MB RAM / 320×480 pt@2x）
- **验收时间**：2026-12-25
- **最终判定**：**全部里程碑（M0 → M4）通过，Release 正式包已装机并完成冷启动自检，零崩溃**

---

## 1. 里程碑执行与提交记录

| 阶段 | 状态 | 版本 | Commit | 证据目录 | 关键结果 |
| :--- | :--- | :--- | :--- | :--- | :--- |
| **M0** 工具链、骨架与烟雾门禁 | ✅ 通过 | `0.1.0` | `9aafe21` | `evidence/M0/` | 5 项构建门禁全绿，真机 `smoke` 5/5，RSS `9.67 MB`，0 崩溃 |
| **M1** HTTP/ICY 中继与音频引擎 | ✅ 通过 | `0.2.0` | `47708f0` | `evidence/M1/` | 真机 `audio` 16/16，实播 `metaint=8192` 与 `metaint=100`，ICY 曲目无爆音剥离，RSS `11.67 MB`，0 崩溃 |
| **M2** 静态 TLS 1.2/1.3、HLS 改写与持久化 | ✅ 通过 | `0.3.0` | `28d826d` | `evidence/M2/` | 静态链接 `LegacyNetworkKit`（OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2），真机 `network` 9/9，Radio Browser HTTPS + HTTPS MP3 + HTTPS HLS 全通，RSS `16.12 MB`，0 崩溃 |
| **M3** iOS 6 拟物 UI、烘焙缓存与切台压测 | ✅ 通过 | `0.4.0` | `9b6a6d2` | `evidence/M3/` | 4 Tab + 46pt 迷你播放条 + 复古胡桃木收音机播放页；6 张 `@2x` 真机截屏视觉审查并精修 2 处细节；`ui` 16/16，`soak_switch` 3/3（20 次均值 `8.35ms`），0 崩溃 |
| **M4** 正式图标、全量回归、10 分钟压测与封版 | ✅ 通过 | `1.0.0` | *(本次封版提交)* | `evidence/M4/` | `suite=all` **49/49**、`soak_play` **600.2s（4/4）**、Release 纯净包 `ENABLE_AUTOTEST=0` 全部门禁通过，装机冷启动 `10.83 MB`，0 崩溃 |

---

## 2. 最终交付产物

| 产物 | 完整路径 | 体积 | 说明 |
| :--- | :--- | ---: | :--- |
| `.deb` 正式包 | `D:\workspace\agent\ios6\RetroRadio-ios6\packages\com.example.retroradio_1.0.0_iphoneos-arm.deb` | `2.0 MB` | `ENABLE_AUTOTEST=0`，gzip 压缩，SHA-1 签名，`RRAutotestRunner` 符号计数 `0` |
| `.ipa` 正式包 | `D:\workspace\agent\ios6\RetroRadio-ios6\packages\RetroRadio.ipa` | `2.0 MB` | 由正式 `.deb` 的 `RetroRadio.app` 打包 |
| 图标资源 | `Resources/Icon.png` (57×57) · `Icon@2x.png` (114×114) · `Icon-Small.png` (29×29) · `Icon-Small@2x.png` (58×58) | 23.5 KB | 纯 Python 4× 超采样胡桃木/黄铜/琥珀频段复古收音机图标，满幅不透明 RGB 方形 |
| 变更记录 | `CHANGELOG.md` | — | `v0.1.0` → `v1.0.0` |
| 最终截屏 | `evidence/M4/screenshots/`（6 张 `@2x` PNG） | — | 发现页、收藏页、搜索页、设置页、带迷你条列表、全屏拟物播放页 |

---

## 3. 核心门禁与实测指标

### 3.1 静态与打包门禁（`evidence/M4/verify.txt`）
- **Mach-O**：`ARM V7 EXECUTE PIE`（PASS）
- **系统版本 / SDK**：`LC_VERSION_MIN_IPHONEOS version 6.0 / sdk 6.1`（PASS）
- **代码签名**：`ldid -h` 输出 `Hash choices=sha1`（PASS）
- **禁用 iOS 7+ 符号（三路扫描）**：`NSURLSession` / `MPRemoteCommandCenter` / `UIVisualEffectView` / `NSLayoutConstraint` / `CIQRCodeGenerator` / `UIAlertController` / `WKWebView` / `preferredStatusBarStyle` / `UIViewPropertyAnimator` 计数全 `0`（PASS）
- **包压缩与脚本权限**：`control.tar.gz` + `data.tar.gz`（gzip），`postinst`/`postrm` 均为 `-rwxr-xr-x` 且 LF 换行（PASS）
- **TLS 与静态链接**：`ca-bundle.crt`（189,475 B）随包，无动态 `libcurl`/`libssl`/`libcrypto` 依赖（PASS）
- **构建隔离**：`ENABLE_AUTOTEST=0` 下 `RRAutotestRunner strings=0`（PASS）
- **图标尺寸**：`57×57`、`114×114`、`29×29`、`58×58` 全部校验通过（PASS）
- **数据分区安装**：实际 bundle 安装于 `/var/mobile/LegacyApps/RetroRadio.app`，`/Applications/RetroRadio.app` 为软链；`/` 分区装前 `33988 KB` → 装后 `33988 KB`（增量 **0 KB**，仅首次创建软链占用 4 KB）
- **编译警告**：全程保留 `-Werror`，未启用 `-w`；仅存在预期内链接提示 `ld: warning: building for iOS 6.0.0 is deprecated`

### 3.2 `suite=all` 全量回归（`evidence/M4/autotest.log`）
- **总断言数**：**49**
- **失败数**：**0**（`summary: checks=49 failures=0 rss=46.37MB` + `autotest: DONE`）
- **CrashReporter 新增**：**0**
- **UI 几何与性能**：
  - `discover_table_fixed_row_height`: `rowHeight=56.0`
  - `discover_zero_offscreen`: `corner+mask+shadow=0`
  - `mini_bar_visible_and_docked`: `mini={{0, 385}, {320, 46}} tab={{0, 431}, {320, 49}}`（零缝隙、零重叠）
  - `discover_bottom_inset_avoids_mini`: `insetBottom=46.0`
- **20 次跨协议连切压测（`soak_switch`）**：
  - **主线程平均耗时**：**`9.48 ms`**（目标 `< 25 ms`），最大 `23.55 ms`
  - **峰值 RSS**：**`46.37 MB`**（含 6 张 `@2x` PNG 截屏渲染缓冲，目标 `≤ 55 MB`）
  - **内存漂移**：`rss5=45.94 MB → rss20=46.37 MB`（`delta=+0.43 MB`，无单调泄漏）
  - *(注：M3 独立运行 `soak_switch` 时峰值 RSS 为 `20.24 MB`、均值 `8.35 ms`)*

### 3.3 10 分钟连续直播稳定性测试（`evidence/M4/soak_play/autotest.log`）
- **测试电台**：`101 Smooth Jazz`（HTTP/ICY MP3）
- **持续时长**：**`600.2 s`（10 分钟）**，采样 `10/10` 全程处于 `Playing`
- **累计转发音频**：**`14,939,696 B`（约 14.25 MB）**
- **ICY 曲目自动切换**：`meta=5`，实时识别 `Brian Simpson (featuring Peter White) - Lost In Love` → `Stan Berger - Easy Chair` → `Advert: - Live365 - Advertisement`
- **RSS 曲线**：`start=17.36 MB → min1=16.53 MB → min5=16.57 MB → min10=16.66 MB`（`delta=-0.70 MB`，完全走平无泄漏）
- **CrashReporter 新增**：**0**

### 3.4 Release 纯净包冷启动自检（`evidence/M4/release_launch.log`）
```text
[2026-12-25 09:35:50.584] RRHTTPClient initialized isolated LNK control+media channels (ca=/Applications/RetroRadio.app/ca-bundle.crt)
[2026-12-25 09:35:50.598] RetroRadio launched bundle=com.example.retroradio ver=1.0.0 rss=10.83MB
[2026-12-25 09:35:50.852] openURL: retroradio://
```
- 设备端 `/var/mobile/retroradio_autotest.trigger` 与临时截屏已全部清理。

---

## 4. 真机实测验证的电台与协议清单

| 协议类型 | 电台名称 | 流地址 | 真机验证结果 |
| :--- | :--- | :--- | :--- |
| **HTTP/ICY (MP3)** | 101 Smooth Jazz | `http://jking.cdnstream1.com/b22139_128mp3` | ✅ 起播 ~3.1s，`metaint=8192`，连续 10 分钟稳定播放 |
| **HTTP/ICY (MP3)** | NPR 24H News | `http://npr-ice.streamguys1.com/live.mp3` | ✅ 切台即播，状态推进正常 |
| **HTTP/ICY (MP3)** | YourClassical Relax | `http://relax.stream.publicradio.org/relax.mp3` | ✅ 高频 `metaint=100` ICY 剥离无误，曲目中文/西文标题准确 |
| **HTTPS TLS 1.2+ (MP3)** | Replay News 中文新闻 | `https://replaynewszh.ice.infomaniak.ch/replaynewszh-128.mp3` | ✅ 经 `LegacyNetworkKit` 转发，`metaint=16000`，`178 KB+` 正常播放 |
| **HTTPS HLS (`.m3u8`)** | CNR-1 中国之声 | `https://ngcdn001.cnr.cn/live/zgzs/index.m3u8` | ✅ `RRStreamRelay` 改写分片，`elapsed=923ms`，`pl=2 seg=1`，`156 KB+` 正常播放 |
| **HTTPS Directory API** | Radio Browser (`de1`) | `https://de1.api.radio-browser.info` | ✅ 全球热门 10 条 + 华语 15 条正常解析 |

*(内置 `Resources/seed_stations.json` 共收录 12 条经宿主机探针确认可达的 HTTP/HTTPS/HLS 电台，包括 Radio Paradise AAC 320k、Classic Vinyl HD、FM891 AAC、CNR-3 音乐之声、CCTV-13 新闻伴音、喜马拉雅怀旧音乐等。)*

---

## 5. 与原计划文档的有意校正（基于本机/真机实测经验）

1. **安装路径改为数据分区软链**：设备 `/` 仅剩 `33 MB` 可用，且 iOS 6 会把直接放在 `/Applications` 的实体 bundle 视为系统应用而跳过图标圆角遮罩。故采用 `/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链（`postrm` 带 `$1=remove|purge` 守卫）。
2. **移除 `UIPrerenderedIcon = true`**：iOS 6 上设置该键会禁用 SpringBoard 圆角遮罩导致图标变方角。现仅保留 `CFBundleIconFile` + `CFBundleIconFiles`，素材为满幅不透明 RGB 方形。
3. **直接复用冻结的 `LegacyNetworkKit`**：未重复交叉编译 mbedTLS/OpenSSL，而是通过 `../LegacyNetworkKit/LegacyNetworkKit.mk` 静态接入 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2，并按控制面/媒体面拆分为两个独立 `LNKClient` 线程。

---

## 6. 建议醒来后人工复核项（非阻塞）

1. **外放音质与 ICY 切换听感**：自动化已验证字节转发与 `metaint=100/8192/16000` 准确剥离，醒来后可实际戴耳机/外放听几分钟确认无杂音、体验 `MPVolumeView` 旋钮与线控上/下一台。
2. **桌面图标圆角与锁屏界面手感**：已在 `deploy.sh` 清理 `com.apple.IconsCache` 并执行 `uicache`，请在 SpringBoard 目视确认胡桃木复古收音机圆角光泽图标及锁屏控制卡片显示效果。
3. **熄屏长时间后台续航**：本次 `soak_play` 为前台持续 10 分钟实播验证；如日常习惯熄屏听广播数小时，可按实际 Wi-Fi 省电策略观察重连体验。
4. **已知轻微细节**：M3 截图 `01_discover.png` 中 `UITableView` 底部非活跃提示行在无迷你条时露出第 6 行上半截（滚动列表正常现象）；`02_favorites.png` 列表右侧箭头区背景在 iOS 6 原生 `DisclosureIndicator` 容器内与主内容区一致。
