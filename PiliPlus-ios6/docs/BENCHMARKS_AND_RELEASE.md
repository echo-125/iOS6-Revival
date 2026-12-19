# BENCHMARKS_AND_RELEASE — 版本演进与真机实测基线

> 设备：iPhone 4s / iOS 6.1.3 / armv7 / 512MB / 320×480@2x。以下数据均为真机实测，**不含任何账号隐私信息**（证据截图在本地 `.theos/evidence/` 按开发期约定保留原始昵称/UID）。

## 0A. v1.4.3 图标圆角修复封版（数据分区安装 + 软链）
- 版本 **1.4.3** / `CFBundleVersion=12`；正式包 `packages/com.piliplus.ios6_1.4.3_iphoneos-arm.deb`，**2,406,330 B**，SHA-256 `0028d0f71b3ab1ede3f6d6af912c23409cfc4c9bd3f106524a9f596b70db9015`。
- **完整根因**：`UIPrerenderedIcon=true` 会禁用圆角遮罩；但 v1.4.2 移除该键后图标仍为正方形。真机截图与缓存 alpha 证实：真实 App 包直接位于 `/Applications` 时，iOS 6 SpringBoard 把它当系统 App，不套标准圆角遮罩。
- **修复**：`Makefile` 设 `PiliPlusIOS6_INSTALL_PATH = /var/mobile/LegacyApps`；`postinst` 建 `/Applications/PiliPlusIOS6.app -> /var/mobile/LegacyApps/PiliPlusIOS6.app` 软链；`Info.plist` 仅保留 `CFBundleIconFiles` + `CFBundleIconFile`；`deb_pack.sh` 扫描 staging 中所有 `*.app` 设置可执行位；`verify.sh` 校验数据分区布局与 postinst 软链。
- **实测**：数据分区安装后缓存键为 `com.piliplus.ios6_defaultRole-Icon.png_Icon@2x.png_Icon-Small.png_Icon-Small@2x.png-15`，alpha 对角为 0×7 → 1 → 166 → 255，与 MorningHub/Lumone 标准圆角一致。
- **验证/部署**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`；已覆盖安装真机 1.4.2 → 1.4.3，`/Applications/PiliPlusIOS6.app` 为软链，设备 `Info.plist` 为 1.4.3/12。

## 0B. v1.4.2 图标圆角修复封版（历史，已由 v1.4.3 补全）
- 版本 **1.4.2** / `CFBundleVersion=11`；正式包 `packages/com.piliplus.ios6_1.4.2_iphoneos-arm.deb`，**2,405,954 B**，SHA-256 `3a8a2a9428f5576f044e5cc5b42b644ebb54c9226d39436fae1b15667c22a172`。
- **根因与修复**：`UIPrerenderedIcon=true` 在 iOS 6 上会让 SpringBoard 跳过圆角遮罩，桌面显示正方形；删除顶层与 `CFBundleIcons/CFBundlePrimaryIcon` 内的该键，保留满幅不透明 RGB 方形图标，由 SpringBoard 套标准圆角。
- **门禁/自测**：`verify.sh` 断言 `UIPrerenderedIcon=true` 计数为 0；`v132` 自测的 `v132_icon_plist_prerendered_version` 改为 `!prerendered`，版本/构建号 `1.4.2/11`。
- **验证/部署**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`（`UIPrerenderedIconTrue=0`）；已覆盖安装真机 1.4.1 → 1.4.2，设备 `Info.plist` 无该键，SpringBoard 图标缓存重建为 `com.piliplus.ios6_CFBundleIcon[15]`。

## 0. v1.3.2 封版（搜索页打磨 + iOS 6 拟物玻璃图标；已合回 `main`）
- 代码提交：`e11f9bac53f9436965d54b1d0c5c1717c928bf40`（`perf/v1.3.0` 上，接在 `4ec2ffa` v1.3.1 后）；合并提交：`c732de912e8612efc0985f957df5ebf8b383fcaa`（`main`，父 `1e01b99` + `e11f9ba`）。**基线偏差**：动手时 `main` 已有 `1e01b99`（logo.png 图标），合并保留 `logo.png`，图标冲突按任务书采用新玻璃图标设计；`perf/v1.3.0` 已删；未 push。`LegacyNetworkKit` 对 `eb85009` 零改动。
- 正式包：`packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb`，**2,312,716 B**，SHA-256 `4f6f87b4f14081fda1bbfdbfe8ef8f3122f0453da3f8ffa5d91aa272199e8f20`；归档副本 `.theos/evidence/v1.3.2/PiliPlusIOS6_1.3.2_release.deb`（同哈希）。`CFBundleVersion=8`。自测包 SHA-256 `51005f83…a9539`（归档仅保留哈希，不保留 autotest.deb）。
- 双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`：正式 `build_mode=0 PPAutotestRunner=0 trigger=0`；自测 `build_mode=1 PPAutotestRunner=2 trigger=1`；8 类禁用符号全 0；图标 57/114/29/58 像素 PASS；`UIPrerenderedIcon=true`、4 项 `CFBundleIconFiles`、12 组搜索资源 PASS。
- 真机回归（v1.3.2 最终自测包）：`v132` **20/20**（15 专项 + 5 基础）、`v121` 34/34、`bugfix` **19/19**（`drops=0 unrecovered=0 max_main_wait=2ms peak_rss=62.8MB`）、`switch5` **9/9**（`first=30.3 second=39.6 last=47.8 peak=47.8 delta2to5=8.1 depth=2→1 active=0`）、`v120` 41/41、`screens` 7/7（24 张）。CrashReporter 各模式前后 82/82、新增 **0**；正式装机后新增 0。
- 搜索专项关键数据：搜索栏 `48pt@y0`、按钮 `58x44`、中心偏差 0.00；卡片头 `54 pt`×3、画布 `#F4F4F4`；历史 `132 pt / 3 行 / 7 枚`（含超长尾部省略，44 pt 触控、`#333` 13 pt）；发现 `2` 格等宽、列距 `10`、`换一换` 44 pt + 图标可命中；热搜 `1热 2热 3热 4- … 10热`、微标右边界 `x=270`；入口 `296×44`；榜单 `51` 条、置顶 1、微标 `x=256`、箭头 `x=288`；**零离屏 `cornerRadius+masksToBounds=0`（459 视图）**；包内图标 `57x57/114x114/29x29/58x58`。
- 正式装机：`dpkg` 版本 1.3.2、`uicache rc=0`、trigger 已清、`UIKitApplication:com.piliplus.ios6[0x4c3a]`（PID 31563）前台；设备 IP 图标与 `Resources/` SHA-256 一致、设备 plist 版本 1.3.2/build 8/`UIPrerenderedIcon=True`；`PPAccounts.plist` 1392 B / MD5 `220a53f23b0e1efe0c1cb17f1a925745` 安装前后不变。证据：`.theos/evidence/v1.3.2/`（合成图 2788×2396、30 张单屏原图、`V1_3_2_REPORT.md`、`mode_*`、`verify_*.txt`、`device_*`）。
- **清理统计**：清理前 `.theos` 151.55 MB / 871 files（158,909,190 B）+ `packages` 15.77 MB / 7 files（16,534,940 B）= **167.32 MB / 175,444,130 B**；清理后 `.theos` 15.49 MB / 83 files（16,244,670 B）+ `packages` 2.21 MB / 1 file（2,312,716 B）= **17.70 MB / 18,557,386 B**；释放 **156,886,744 B（≈149.62 MiB，-89.42%）**。保留文件清单见 `HANDOFF.md` §5 与 `V1_3_2_REPORT.md` §6。
- 本轮搜索页/图标规范与取舍见 `FEATURE_SCOPE.md` §5.2、`ARCHITECTURE.md` §2.5/§2.7、`LESSONS_AND_GUARDRAILS.md` §8；v132 测试说明见 `DEV_AND_TESTING.md`。

## 0A. v1.3.1 性能封版（3 轮中位数，`49caac48` → v1.3.1）
- 正式包：`packages/com.piliplus.ios6_1.3.1_iphoneos-arm.deb`，**2,275,462 B**，SHA-256 `cf870a52b7ca634514dd66c0ffc9852e4166f604d9089eb7205c2c48bc528aa1`。
- 自测：最终 `final3/run{1,2,3}` 各 17/17；基线 `baseline3/run{1,2,3}` 各 17/17。

| 指标 | v1.3.0 基线 | v1.3.1 | 变化 |
|---|---:|---:|---:|
| 图片冷首张 | 673.8 ms | 641.5 ms | -4.8% |
| 图片冷前 6 | 1032.2 ms | **745.2 ms** | **-27.8%** |
| 图片冷全部 30 张 | 1728.8 ms | 1660.7 ms | -3.9% |
| 图片冷 P50 / P90 | 1032.2 / 1243.5 ms | 964.9 / 1267.6 ms | -6.5% / +1.9% |
| 磁盘热全部 30 张 | 174.2 ms | 184.4 ms | 基本持平 |
| 体感双列首页首屏 6 张 | 1685.8 ms | **1459.3 ms** | **-13.4%** |
| 360P 冷起播 | 1889.5 ms | **1627.7 ms** | **-13.9%** |
| 360P 热起播 | 961.2 ms | 1062.9 ms | +10.6%（CDN 波动） |
| 720P 冷起播 | 1554.1 ms | 2450.2 ms | +57.6%（本轮 CDN 变慢） |
| 720P 热起播 | 898.7 ms | 1212.6 ms | +34.9%（同轮 CDN） |
| 原生立即切集 | 3650.6 ms | 4743.8 ms | 未提升（无预取窗口+CDN） |
| 观看 4 秒后预测切集 | 3975.6 ms | **1825.2 ms** | **-54.1%** |
| Seek 37s | 1044.2 ms | 1102.5 ms | 基本持平 |
| 内存警告前→后 RSS | 57.0→56.8 MB | **62.9→55.9 MB（-7.0）** | 图片 8.6MB+视频 RAM 6.3MB 清零 |
| `bugfix` 峰值 RSS / max wait | 44.6 MB / 5 ms | 61.9 MB / 7 ms | 新预算内（<=135MB / <=16ms，drops=0） |
| `switch5` 峰值 / Δ2→5 | 34.9 / 1.3 MB | 48.1 / 9.1 MB | 新预算内，active=0 |

> 视频 720P 与原生立即切集在该轮 CDN 波动下未稳定领先；完整 trace、实验取舍与原始 3 轮见 `.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`。

## 1. 版本里程碑
| 版本 | 里程碑 |
|---|---|
| v0.2.0 | Phase 0 PoC：720P MP4 硬解 / 协议冒烟。 |
| v0.3.x–v0.4.0 | 播放内核、详情、评论、空间、多账号、TV 扫码、动态、我的、云端心跳。 |
| v1.0.0 | 封版闭环；登录后修复播放卡顿/动态崩溃/按钮手势。 |
| v1.1.0 | CURLSH DNS 共享、起播提速、原地复用、清晰度浮层、紧凑评论头栏、9 类设置+CDN 测速。 |
| v1.1.1 | 稳定性止血：stream 强引用环、测速主线程、切号隔离、日志串行化。 |
| v1.2.0 Stage 1（`04a12ae`） | 无顶栏高屏效重构；`LegacyNetworkKit` 升至 `eb85009`。 |
| **v1.2.0**（`1bed92c`） | 竖屏视频详情/正向全屏、HUD 白块与全屏图标、去倍速/未读、按频道排版、新默认值、缓存无锁 I/O、表情回退、头像预裁剪。 |
| **v1.2.1** | 点播交互与搜索体验精修：清晰度切换修复、播控去底块、评论去表情码、稍后再看修复、UP 空间排序、搜索默认词一键搜索、完整热搜榜单二级页、搜索发现。 |
| **v1.3.0** | 真机数据驱动性能优化：列表 aid+cid 并行取流、10 分钟热 playurl 缓存、场景化 75q 图片、ImageIO 后台位图解码、图片 operation 复用取消。 |
| **v1.3.1** | 以空间换时间：48MB 图片池、下载/解码双队列与 JSON/滚动预取、24MB 视频 RAM LRU、2MB 首部预取与代理无缝续流、Ready 后预测下一集、全控制器内存警告释放。 |
| **v1.3.2** | 搜索页打磨（卡片化初始页、流式历史胶囊、2 列发现网格、热搜分层配色+微标、完整榜单精修）+ 4× 超采样 iOS 6 拟物玻璃图标（57/114/29/58）+ 图标/资源门禁；合回 `main` 并清理 `.theos`/`packages`（167.32→17.70 MB）。 |

## 1A. v1.3.0 性能封版（3 轮中位数）
- 基线：`a9edea9` 隔离 worktree，仅移植同一 perf 驱动，旧产品仍串行 `/view → playurl` 且使用 320×200 默认 JPEG；优化版为同一最终候选二进制。每轮均为 30 张真实图片 + 4 次起播 + Seek + 原地切集。
- 正式包：`packages/com.piliplus.ios6_1.3.0_iphoneos-arm.deb`，**2,262,222 B**，SHA-256 `3d41979d8d46f49074e45b0326aa1fb7a1d44851b31c02b6e162ae4e2f17659a`；自测包归档 `.theos/evidence/v1.3.0/PiliPlusIOS6_1.3.0_autotest.deb`。
- 双模式 verify、包内资源、8 类禁用符号、正式版无 autotest/trigger 的结果见 `.theos/evidence/v1.3.0/verify_release.txt` 与 `verify_autotest.txt`。

### 图片 A/B
| 指标（ms，除注明） | a9edea9 | v1.3.0 | 变化 |
|---|---:|---:|---:|
| 冷首张 | 611.9 | 714.1 | +16.7%（网络波动，未提升） |
| 冷前 6 张 | 1539.9 | 1160.3 | **-24.6%** |
| 冷全部 30 张 | 1625.5 | 1627.8 | 基本持平 |
| 冷单张 P50 | 1452.6 | 1035.4 | **-28.7%** |
| 冷单张 P90 | 1571.3 | 1205.4 | **-23.3%** |
| 平均单张字节 | 10,964 B | 9,631 B | **-12.2%**（真实推荐流逐轮变化） |
| 冷主线程累计 | 145.5 | 22.8 | **-84.3%** |
| 磁盘热全部 | 175.9 | 176.0 | 基本持平 |
| 磁盘热 P50 / P90 | 127.1 / 171.4 | 116.1 / 170.1 | **-8.7% / -0.8%** |
| 磁盘热主线程累计 | 159.4 | 23.6 | **-85.2%** |
| 冷 / 热峰值 RSS | 29.8 / 29.6 MB | 24.2 / 23.2 MB | **-18.8% / -21.6%** |

### 视频 A/B
| 指标 | a9edea9 | v1.3.0 | 变化 |
|---|---:|---:|---:|
| 360P 冷起播 | 1789.4 ms | 1906.0 ms | +6.5%（媒体网络波动，未提升） |
| 360P 热起播 | 1253.6 ms | **834.3 ms** | **-33.4%** |
| 720P 冷起播 | 1515.5 ms | 1698.7 ms | +12.1%（媒体网络波动，未提升） |
| 720P 热起播 | 938.7 ms | **877.3 ms** | **-6.5%** |
| 原地切集 | 3638.1 ms | 3637.9 ms | 持平 |
| Seek | 912.0 ms（2 次有效） | 872.5 ms | -4.3% |

### 起播关键阶段
| 场景 / 阶段 | a9edea9 | v1.3.0 |
|---|---:|---:|
| 360P 冷：T0→playurl 完成 | 540.0 ms | 315.5 ms |
| 360P 冷：T0→prepare | 544.9 ms | 394.6 ms |
| 360P 热：playurl 完成/缓存命中 | 331.1 ms | 28.2 ms |
| 360P 热：T0→prepare | 333.2 ms | 167.5 ms |
| 720P 冷：T0→playurl 完成 | 286.8 ms | 229.5 ms |
| 720P 热：playurl 完成/缓存命中 | 261.9 ms | 27.0 ms |
| 720P 热：T0→prepare | 263.5 ms | 141.2 ms |

### 最终防回归
- `bugfix` 19/19：`drops=0 unrecovered=0 max_main_wait_ms=5 peak_rss_mb=44.6`。
- `switch5` 9/9：`first=28.7 second=33.6 last=34.9 peak=34.9 delta2to5=1.3 depth_last=2 depth_after=1 active=0`。
- `v121` 34/34、`v120` 41/41、`v111` 12/12、`hotstart` 7/7（2283/948ms）、`failover` 6/6、`screens` 7/7（24 张截图，清晰度已核对）。
- 上述模式及 3+3 perf 轮次 CrashReporter 新增均为 **0**。

完整分段、TLS 微基准和负收益实验见 `.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`。

## 2. 包与门禁（v1.2.1）
- **正式包**：`packages/com.piliplus.ios6_1.2.1_iphoneos-arm.deb`（`ENABLE_AUTOTEST=0`），**2,257,818 B**，SHA-256 `97e9561fcda7a13e95ed5fef0b5a1ffea14758d47095d67101a942f6e82daae1`。归档：`.theos/evidence/v1.2.1/PiliPlusIOS6_1.2.1_release.deb`。
- 自测包：`.theos/evidence/v1.2.1/PiliPlusIOS6_1.2.1_autotest.deb`（`ENABLE_AUTOTEST=1`），2,429,412 B，SHA-256 `4886488221a6955d244c160449e699b8a00d83d6adccb1b824cdb7460cc18e7d`。
- 双模式 `verify.sh`：`ENABLE_AUTOTEST=1` → `VERIFY PASSED: five gates green`，`build_mode=1 PPAutotestRunner=2 trigger=1`；`ENABLE_AUTOTEST=0` → 同样 PASS，`build_mode=0 PPAutotestRunner=0 trigger=0`；两者 `control Version=1.2.1  Info.plist CFBundleShortVersionString=1.2.1`。
- 8 类禁用符号 `NSURLSession/MPRemoteCommandCenter/UIVisualEffectView/NSLayoutConstraint/CIQRCodeGenerator/UIAlertController/WKWebView/NSProgress` otool/strings/nm 计数全 0；player icons + scrims + placeholder/broken + tab selection + ca-bundle 随包；LegacyNetworkKit 静态链接。
- 回归门禁：全屏图标像素校验通过（同 v1.2.0），真机 `v120` 41/41。

## 3. 性能基线（v1.2.1 最终自测包，真机）
| 指标 | v1.2.0 实测 | **v1.2.1 实测** | 目标 |
|---|---|---|---|
| `bugfix` 峰值 RSS | 74.1 MB | **77.8 MB** | ≤125 MB |
| `bugfix` 20s 监控 drops / unrecovered | 0 / 0 | **0 / 0** | 0 |
| `bugfix` 主线程最大等待 | 2 ms | **2 ms** | ≤16 ms |
| `DETAIL_REBUILD_MS`（首批相关 40 条回填） | 16.5 ms | **37.5 ms**（发生在起播前，不在播放监控期） | 不阻塞主线程 |
| `switch5` RSS 曲线 | 32.3→50.5 MB | **33.1→49.7→54.2 MB**（first 33.1 / second 49.7 / last 54.2） | 峰值 ≤100 MB |
| `switch5` 第2→5 增量 | 3.4 MB | **4.6 MB** | ≤15 MB |
| `switch5` 栈深 / pop 后 active | 2→1 / 0 | **2→1 / 0** | 2→1 / 0 |
| `hotstart` 冷 / 热 ready | 1824 / 1080 ms | **1829 / 1306 ms** | 热 ≤2 s |
| `failover` 首路线失败→备用就绪 | 5142 ms（当次网络波动）/1830 级别 | **1830 ms** route=A attempts=2 | ≤8 s |
| `v111` proxy live | 0 | **created=1 dealloc=1 live=0**，speed stream released | live=0 |
| CrashReporter 新增（最终全部模式） | 0 | **0** | 0 |

> 说明：`failover` 曾出现过一次网络侧 8626 ms 的波动（Route A 首包 7.6 s），随后重跑为 1830 ms 且代码路径未变；报告以最终验收日志（`.theos/evidence/v1.2.1/mode_failover/`）为准。`v121` 开发期曾因测试在 pending seek 完成前读取进度而报 0.0，改为等待 `playbackTime >= before-2` 后稳定通过（产品行为始终是保留进度）。

## 4. v1.2.1 `v121` 专项验收（34/34 PASS，`.theos/evidence/v1.2.1/mode_v121/autotest.log`）
1. **清晰度切换三态**：竖屏详情 360→720（tap=1/ switched=1 / before 23.4 → after 23.6 / label=720P / route=C）；横屏全屏 720→360（overlay 480×320 旋转、hitTest=1、before 23.9 → after 24.2、仍全屏）；竖屏全屏 360→720（overlay 320×480 不旋转、hitTest=1、before 29.8 → after 30.1、仍正向全屏）；每次 `selectedQN` 立即等于目标、`hudShownAfterTap=1`、菜单自行销毁。
2. **播放页按钮**：`V121_BUTTONS_portrait/landscape_fs/portrait_fs count=4 ok=1`（4 个按钮均 clearColor、≥44×44）；`qualityPillViews=0`（`qualitySubviews=1` 为 UIButton 自带 titleLabel）。
3. **评论表情码**：`it1=你好 世界`、`it2=（仅表情）`（labelH=18.0、rowH=66.0）、`it3=太棒了`、`it4=参考 [某资料] 与 [1] 保留`；`PPTheme` 不再响应 `emojiText:`；实测主评论 21 条 + 楼中楼 10 条，表情残余 0。
4. **稍后再看**：`apiCode=0 error=none count=20 hasMore=1`；UI `items=20 bounce=1`；下拉刷新请求 2→3、`refreshingAfter=0`；合成 1 次失败→footer 失败态 retryVisible=1 / hitTest=1 / 点击后请求 4→5、恢复 20 条、footer 回到“点击加载更多”；点击首条进入详情 `BV1dVkXzaEk7` 播放就绪（360P）。
5. **UP 空间排序**：`mid=3066511`；`sortBarH=32`、按钮 44pt、标题“最新发布/最多播放”、`countLabel=投稿 527`；初始 `pubdate:1:0:30`；点“最多播放”：立即清空(0)+overlay 显示，点击后请求 `click:1:0:30`、列表恢复 30 条；再点“最新发布”再发 `pubdate:1:0:30`。请求日志 `pubdate:1:0:30,click:1:0:30,pubdate:1:0:30`。
6. **搜索默认词**：`defaultQuery=铁锈 defaultDisplay=铁锈 hot=10 discover=12 placeholder=大家都在搜：铁锈`；“搜索”按钮 58×44 可点、`UITextField.enablesReturnKeyAutomatically=NO`；空输入点按钮 → active=铁锈、结果 20 条、输入框自动填“铁锈”；空输入调键盘搜索回调 → 同样 active=铁锈、20 条。
7. **热搜前10 + 完整榜单**：`hotWords=10 hotSection=2 hotRows=11 tableViewFooterNil=1 entryFound=1 entry44=1`；点“完整榜单 ›”推入 `PPHotSearchRankViewController`：`pushed=1 navBarShown=1 title=热搜榜单 count=51`；行内容 `row0=[置顶] 四次会晤看中美大国相处之道`、`row2=[3] RTX3070TI重新生产后有何变化`；点第 3 行 → 返回 `PPSearchViewController`、active=该词、结果 20 条。
8. **搜索发现**：`words=12 section=1 headerOK=1 first=喵仙人OVO`（2 列文本标签，“搜索发现”+“换一换”44pt 头栏）；点“换一换”：refresh 0→1、req 1→2、首词 喵仙人OVO→白银之城；点首词 → active=白银之城、结果 20 条。
9. **回归断言**：`v121_watch_later...`、`v121_live_comments_and_replies_clean main=21 residual=0 replies=10 replyResidual=0`、`v121_theme_emoji_mapper_removed` 等全 PASS。

### 4.1 其余回归模式（同一最终自测包）
- `bugfix` 19/19：`BUGFIX_MONITOR samples=50 drops=0 unrecovered=0 max_main_wait_ms=2 peak_rss_mb=77.8`；`BUGFIX_SPEED_REMOVED button=1 selector=0 longPress=0 titles=360P actual_rate=1.00`。
- `switch5` 9/9：`first=33.1 second=49.7 last=54.2 peak=54.2 delta2to5=4.6 depth_last=2 depth_after=1 active=0`。
- `v120` 41/41：竖屏视频、HUD、图标、按频道排版、360P/256MB/128MB 默认、缓存 7 项记账等全部通过（emoji 断言已按 v1.2.1 去表情码口径更新）。
- `p1` 21/21；`v111` 12/12；`hotstart` 7/7（1829/1306 ms）；`failover` 6/6（1830 ms）；`screens` 7/7（24 张原图）。
- CrashReporter 新增 **0**（`.theos/evidence/v1.2.1/` 最终各模式 `crash-before.txt`/`crash-after.txt` 一致）。

## 5. 证据索引（gitignored，`.theos/evidence/v1.2.1/`）
- `PiliPlusIOS6_v1.2.1_contact_sheet.png`（3341×1054，10 格：播控无底块 360P / 360→720 后 / 横屏全屏 / 评论区无表情码 / 稍后再看 / UP空间排序 / 搜索首页（大家都在搜+搜索/搜索发现/换一换）/ 热搜前10+完整榜单 / 热搜榜单二级页 / 竖屏正向全屏）
- `screens/` 24 张真机原图（`01…18`，含 `04c_video_720p_nopill`、`15_watch_later`、`16_search_home_landing_top`、`16b_search_home_hot_top10`、`17_hot_rank`、`18_space_sort_click`）
- `mode_{v121,bugfix,switch5,v120,p1,v111,hotstart,failover,screens}/{autotest.log,autotest.result,host.txt,crash-*.txt}`
- `verify_release.txt`、`verify_autotest.txt`、`release.sha256`、`autotest.sha256`
- `PiliPlusIOS6_1.2.1_release.deb`、`PiliPlusIOS6_1.2.1_autotest.deb`
- `device_accounts_before.txt`、`device_after_release.txt`
- `V1_2_1_REPORT.md`

## 12. v1.4.0 直播实测与发布数据（iPhone 4s / iOS 6.1.3）

### 12.1 冷起播（默认最低画质，qn=250 实际档）
| 房间 | PoC（v1.3.2 阶段） | v1.4.0 首轮 | v1.4.0 终轮 |
|---|---:|---:|---:|
| #1 | 10436 ms | 4892 ms | 2906 ms |
| #2 | 13304 ms | 6704 ms | 7897 ms |
| #3 | 14862 ms | 11973 ms | 12068 ms |
| 中位数 | **13304 ms** | 6704 ms | **7897 ms** |

- 分段（终轮 #1）：`playinfo 67 ms / warm 828 ms / first_m3u8 1383 ms / first_ts 1703 ms / ready 2906 ms`；
- 预热 `warm` 0.8–6.7 s（受 CDN 边缘抖动），`seed` 命中后首个 `.m3u8` 由内存直出；
- 3 s × 最多 3 节点的快速切换把最坏 27.2 s 的单房卡死压到 <13 s；`live_poc` 记录 `failures=0`。

### 12.2 60 s 稳态
`stalls=0 recovered=0 unrecovered=0`、`max_main_wait_ms=3.1`、`rss=[43.6@0s,43.5@20s,43.5@40s,43.6@60s]`、映射表峰值 18（上限 64）、退出 `active=0 live=0 map=0`、点播缓存零增长。

### 12.3 全量回归
`live_home 30/30`、`live_poc 16/16`、`live_ui 16/16`、`live_settings 8/8`、`bugfix 19/19`、`switch5 9/9`、`v132 20/20`、`v121 34/34`、`v120 41/41`；CrashReporter 新增 **0**。

### 12.4 发布物
- `com.piliplus.ios6_1.4.0_iphoneos-arm.deb`，2,397,262 B，SHA-256 `bcf0d0cdd381c7e7b0a09c9e03d111c99c98f69eadbff62f41dfe7bf4aa859eb`；
- 自测包 SHA-256 `0cbe9810e5fbfa1a5b74158f9f362476065ac674e25040087fa4f020f98472ac`（按保留规则不进 v1.4.0 证据目录）；
- 装机二进制 SHA-256 `a795c339a04f2911b023450b844814b6eccdf4a7b83b833d317d286920489ad5`（4,158,688 B）。

## 13. v1.4.1 实测与发布数据

### 13.1 直播独立 LNKClient A/B（各 3 轮 `live_poc` × 3 房）

| 指标 | 基线（共享 media client） | 独立 live client | 变化 |
|---|---:|---:|---:|
| `warm_ms` 中位数 | 6641 | 5254 | −20.9% |
| `first_m3u8` 中位数 | 6944 | 5833 | −16.0% |
| `ReadyToPlay` 中位数 | 9910 | **7214** | **−27.2%** |
| `ReadyToPlay` 区间 | 2452–13778 | 1822–12387 | 收窄 |
| 稳态 `stalls` | 0/0/2 | 0/0/0 | — |
| RSS 起止 | 56.9→56.5 / 53.7→53.5 / 56.2→56.1 | 45.0→56.8 / 56.7→56.5 / 53.5→53.4 | 增量 ≤1.8 MB |

结论：保留独立客户端；`/var/mobile/piliplus_liveclient.off` 可回退。

### 13.2 发布物
- `com.piliplus.ios6_1.4.1_iphoneos-arm.deb`，2,405,950 B，SHA-256 `c800cd0cac34c2768f5accc395dc72df58741217d9f13ff2d6866be40efe7093`，`CFBundleVersion=10`。
- 自测包（未留存）：SHA-256 `769169a046b30d19cad550f7262fd5a3bda54fb8c4b64eb3008ba0c35140fea2`。
- 双模式 `verify.sh`：`build_mode=1/0` 均 `VERIFY PASSED: five gates green`；禁用符号扩至 14 类全 0。

### 13.3 回归
`live_home 32/32`、`live_poc 16/16`、`live_ui 16/16`、`live_settings 8/8`、`bugfix 19/19`、`switch5 9/9`、`v132 20/20`、`v121 34/34`、`v120 41/41`；CrashReporter 新增 0。
