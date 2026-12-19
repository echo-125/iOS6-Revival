# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-19 · 版本 **v1.4.3（iOS 6 图标圆角：数据分区安装 + 软链）** · 当前分支 **`main`** · 工作区干净。
> 依赖：`LegacyNetworkKit` 冻结 **`eb85009`**（v1.3.0 → v1.4.3 全程零改动）。

## 0. v1.4.3 速览（最近一轮）
- 版本 **1.4.3** / `CFBundleVersion=12`；正式包 `packages/com.piliplus.ios6_1.4.3_iphoneos-arm.deb`，**2,406,330 B**，SHA-256 `0028d0f71b3ab1ede3f6d6af912c23409cfc4c9bd3f106524a9f596b70db9015`。
- **完整根因**：`UIPrerenderedIcon=true` 会禁用圆角遮罩；但移除后仍为正方形，真机截图与图标缓存 alpha 证实：**真实 App 包直接位于 `/Applications` 时，iOS 6 SpringBoard 把它当系统 App，不套标准圆角遮罩**。
- **修复**：`PiliPlusIOS6_INSTALL_PATH = /var/mobile/LegacyApps`；`postinst` 创建 `/Applications/PiliPlusIOS6.app -> /var/mobile/LegacyApps/PiliPlusIOS6.app` 软链；`Info.plist` 仅保留 `CFBundleIconFiles` + `CFBundleIconFile`（无 `UIPrerenderedIcon`、无 `CFBundleIcons`）；`deb_pack.sh` 扫描全部 `*.app` 设置可执行位；`verify.sh` 断言数据分区布局与 postinst 软链。
- **实测**：数据分区安装后 SpringBoard 缓存键为 `com.piliplus.ios6_defaultRole-Icon.png_Icon@2x.png_Icon-Small.png_Icon-Small@2x.png-15`，缓存 alpha 通道为与 MorningHub/Lumone 一致的标准圆角（对角 alpha 0×7 → 1 → 166 → 255）。
- **验证/部署**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`；已覆盖安装真机 1.4.2 → 1.4.3，`/Applications/PiliPlusIOS6.app` 为软链，设备 `Info.plist` 为 1.4.3/12。

## 0b. v1.4.2 速览（历史，已由 v1.4.3 补全）
- 版本 **1.4.2** / `CFBundleVersion=11`；正式包 `packages/com.piliplus.ios6_1.4.2_iphoneos-arm.deb`，**2,405,954 B**，SHA-256 `3a8a2a9428f5576f044e5cc5b42b644ebb54c9226d39436fae1b15667c22a172`。
- **根因**：`Info.plist` 的 `UIPrerenderedIcon=true` 会让 iOS 6 SpringBoard 认为图标已预渲染（含形状），跳过标准圆角遮罩，桌面显示为正方形（v1.4.1 桌面截图已复现）。
- **修复**：删除顶层与 `CFBundleIcons/CFBundlePrimaryIcon` 内的 `UIPrerenderedIcon`；图标仍为满幅不透明 RGB 方形，由 SpringBoard 套标准圆角；`verify.sh` 与 `v132` 自测改为断言 `UIPrerenderedIcon=true` 计数为 0。
- **验证**：双模式 `verify.sh` 均 `VERIFY PASSED: five gates green`（`UIPrerenderedIconTrue=0`）；正式版 `build_mode=0 PPAutotestRunner=0 trigger=0`。
- **真机部署**：已覆盖安装到设备（1.4.1 → 1.4.2）；设备 `/Applications/PiliPlusIOS6.app/Info.plist` 无 `UIPrerenderedIcon`，`CFBundleShortVersionString=1.4.2` / `CFBundleVersion=11`；SpringBoard 图标缓存重建为 `com.piliplus.ios6_CFBundleIcon[15]`。

## 0c. v1.4.1 速览（历史）
- 版本 **1.4.1** / `CFBundleVersion=10`；正式包 **2,405,950 B**，SHA-256 `c800cd0cac34c2768f5accc395dc72df58741217d9f13ff2d6866be40efe7093`。
- **图标刷新**：SpringBoard 缓存以「bundle id + 图标列表」为键，重装不清缓存 → 旧图长期驻留。已在 `Info.plist` 增补 `CFBundleIconFile`/`CFBundleIcons`，并让 `deploy.sh` 清 `com.apple.IconsCache/com.piliplus.ios6*` + `uicache` + `sbreload`，部署即生效；真机桌面截图与缓存位图解码验证通过。
- **直播独立 `LNKClient`**：A/B 各 3 轮，`ReadyToPlay` 中位数 9910→7214 ms（−27.2%），区间收窄，稳态卡顿 2→0，RSS 增量 ≤1.8 MB，零崩溃 → 保留；`/var/mobile/piliplus_liveclient.off` 为回退开关。
- **Review 收口**：P1-02（图片条件等待）、P1-03（二级页底部遮挡）、P1-06（线程栈）、P2-01…P2-16 全部落实；明确未做 P1-04/P1-05。
- 回归 9 模式全绿（`live_home` 已扩到 32 项），CrashReporter 新增 0；`.theos` 实测 16 MB（此前的 <10 MB 口径已修正）。

## 0d. v1.4.0 速览（历史）
- 版本 **1.4.0**：`control` / `Resources/Info.plist` 同步，`CFBundleShortVersionString=1.4.0`、`CFBundleVersion=9`。
- 正式包 `packages/com.piliplus.ios6_1.4.0_iphoneos-arm.deb`，**2,397,262 B**，SHA-256 `bcf0d0cdd381c7e7b0a09c9e03d111c99c98f69eadbff62f41dfe7bf4aa859eb`；归档副本 `.theos/evidence/v1.4.0/com.piliplus.ios6_1.4.0_iphoneos-arm.deb`（同哈希）。
- 装机校验：设备 `/Applications/PiliPlusIOS6.app/PiliPlusIOS6` SHA-256 `a795c339…89ad5`（4,158,688 B）= 正式 deb 内二进制。
- 双模式 `verify.sh` 均 PASS（`build_mode=0 PPAutotestRunner=0 trigger=0` / `build_mode=1 PPAutotestRunner=2 trigger=1`），新增直播 4 组预渲染位图门禁与 1.4.0 版本一致性门禁。
- 真机验收：`live_home 30/30`、`live_poc 16/16`、`live_ui 16/16`、`live_settings 8/8`、`bugfix 19/19`、`switch5 9/9`、`v132 20/20`、`v121 34/34`、`v120 41/41`；CrashReporter 新增 **0**（本轮修复了自测脚本 KVC 缺陷造成的 3 次崩溃，之后全绿）。
- 直播默认画质：**最低画质（推荐）**（`liveDefaultQuality = 0`，取 `accept_qn` 最小可用档；实测服务端只给 250/400/10000）。
- 冷起播（3 房 ReadyToPlay）：**中位数 13.3 s → 7.9 s**（本轮实测 2.9 / 7.9 / 12.1 s），60 s 稳态 `stalls=0`、主线程 ≤3.1 ms、RSS 40–44 MB 走平。
- 本轮 4 个用户问题已修复：默认最低画质 + 设置项、冷起播加速（并发 + 3 s 多 CDN 切换）、点标签进错房（cell 复用闭包）、直播延音（seed 一次性 + 单 AVPlayer 强约束 + MEDIA-SEQUENCE 监控）。
- 未 push；`.theos/obj`、`_`、`artifacts`、`live-poc`、`live-v140-preview` 已清理，仅保留 `.theos/evidence/v1.4.0/` 与历史报告。


> 更新：2026-12-18 · 版本 **v1.3.2（搜索页打磨 + iOS 6 拟物玻璃图标，正式封版并合回 `main`）** · 当前分支 **`main`** · 工作区干净。
> 依赖：`LegacyNetworkKit` 冻结 **`eb85009`**（v1.3.0/v1.3.1/v1.3.2 均零改动）。

## 1. v1.3.2 历史状态（已被 v1.4.0 取代，留档）
- 版本：**1.3.2**；`control` / `Resources/Info.plist` 同步，`CFBundleShortVersionString=1.3.2`，`CFBundleVersion=8`，`UIPrerenderedIcon=<true/>`，4 个 `CFBundleIconFiles`。
- 正式包：`packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb`，**2,312,716 B**，SHA-256 `4f6f87b4f14081fda1bbfdbfe8ef8f3122f0453da3f8ffa5d91aa272199e8f20`（**历史值**；该版本 deb 与 evidence 归档副本已在 v1.4.0/v1.4.1 清理中删除，仅保留文字报告）。
- 自测包：最终 1.3.2 自测版已跑完全部回归；SHA-256 记录于 `.theos/evidence/v1.3.2/autotest.sha256`（`51005f83…a9539`），**未长期保留 autotest `.deb`**（可随时重编）。
- 双模式 `verify.sh`：**均 PASS**，`five gates green`；正式 `build_mode=0 PPAutotestRunner=0 trigger=0`；自测 `build_mode=1 PPAutotestRunner=2 trigger=1`。新增 4 尺寸图标像素校验（57/114/29/58）、`UIPrerenderedIcon`/4 项 `CFBundleIconFiles`/`CFBundleVersion=8`、12 组搜索资源检查全部 PASS。
- 真机 `192.168.1.101`：正式版 **1.3.2** 已安装；`su mobile -c /usr/bin/uicache` 已执行（rc=0）；trigger 已清；`uiopen 'piliplus://'` 拉起前台：`UIKitApplication:com.piliplus.ios6[0x4c3a]`（PID 31563），设备日志 19:29:49 `launch` / `becameActive`。
- 账号：`PPAccounts.plist` 1392 B，安装前后 MD5 `220a53f23b0e1efe0c1cb17f1a925745` 不变（仅核对元数据/哈希）。
- CrashReporter：全部模式及正式装机后新增 **0**。未 `git push`；未关机。

## 2. Git 交付
- `perf/v1.3.0` 上的 v1.3.2 提交：**`e11f9bac53f9436965d54b1d0c5c1717c928bf40`**（*PiliPlus-ios6: release v1.3.2 with polished search pages and iOS 6 glass icon*）。提交链：`a9edea9` → `49caac4`（v1.3.0）→ `4ec2ffa`（v1.3.1）→ `e11f9ba`（v1.3.2）。
- 合并提交：**`c732de912e8612efc0985f957df5ebf8b383fcaa`**（*Merge perf/v1.3.0 (v1.3.0 -> v1.3.2) into main*，父提交 `1e01b99` + `e11f9ba`）。
- **基线偏差**：动手时 `main` 已在 `a9edea9` 之上有本地提交 `1e01b99`（*use logo.png as the app icon*，MorningHub Dev）；采用 `--no-ff` 合并保留它，**保留 `PiliPlus-ios6/logo.png`**；4 个图标 PNG 与 `scripts/make_assets.py` 的冲突按本轮任务书采用新的 v1.3.2 玻璃图标设计（新 `make_assets.py` 不引用 logo）。合并后 `main` 相对 `perf/v1.3.0` 仅多 `logo.png`。
- 本地分支：`perf/v1.3.0` 已删除；`git branch` 仅剩 `main`（当前）与两笔与本轮无关的既有分支 `feat/v1.1-native-ui-alarm-fix`、`ui/ios6-native-polish`（未动）。`git worktree list` 仅主工作区。文档提交见 `git log -1`（`main` 最新提交）。
- 说明：`origin/main` 仅作跟踪引用；本地 `main` 领先若干提交，**未 push**。

## 3. v1.3.2 落地内容
### 3.1 搜索页（`PPSearchViewController` / `PPHotSearchRankViewController`）
1. **顶部 48 pt 白色搜索栏**（y=0，底部 1 物理像素 `#E5E5E5`）：保留 `UISearchBar` 实例与全部 delegate/返回键/占位符契约；`search_bar_bg.png` 白底、`search_field_bg.png` `#F2F3F5` 可拉伸胶囊、`search_icon.png` 放大镜；右侧 `搜索` 58×44 pt 粉色粗体，与输入框中心偏差 0。空输入默认词搜索不变。
2. **卡片化初始页**（页面 `#F4F4F4`）：每块 = 54 pt header（顶部 10 pt 透明间隔 + 44 pt 白卡标题行）+ 白卡内容（左右内缩 12 pt，1 物理像素 `#E5E5E5` 直角边线）。**区块 footer 高度为 0**：iOS 6 plain table 的 footer 会吸底/错位出灰条；10 pt 间距由下一块 header 的透明顶条形成。标题行粉色 3×14 pt 细竖条 + 14.5 pt 粗体标题。
3. **搜索历史**：`_history` 非空才出现；`清空` 72×44 pt；内容为流式换行胶囊 `PPSearchHistoryTagsCell`：可拉伸 `search_tag_bg.png`（`#F4F5F7`，视觉 30 pt 胶囊居中于 44 pt 触控按钮），`#333333` 13 pt，超长 `NSLineBreakByTruncatingTail`；最多 **3 行 / 10 条**（`PPSearchHistoryLayout` 同时算出 cell 高度 = 实际行数 × 44 pt）。**swipe-to-delete 已禁用**（一行多标签无法映射单条），`清空` 保留。
4. **搜索发现**：`换一换` 92×44 pt（`search_refresh.png` 图标 + 粉色文字）；`PPSearchDiscoverCell` 2 列等宽（卡内左右 8 pt、列距 10 pt、每格 135×44 pt），按钮底图 `search_discover_bg.png` / 按下 `search_discover_bg_hl.png`，文字 #333 13 pt 左对齐、尾部省略；按钮直接是 `contentView` 子视图（保持 v121 测试约定）。
5. **热搜前 10 + 入口**：`PPHotWordCell` 新增样式枚举 `PPHotWordStyleLanding`（40 pt）/ `PPHotWordStyleRankCard`（44 pt）/ 旧兼容；首页热词 40 pt 紧凑单列卡片行、序号固定 34 pt 列居中（1 `#FB7299`、2 `#FF6B00`、3 `#F5A623` 粗体；4–10 `#999999` 常规；前 3 词条粗体 14 pt，其余 13.5 pt）；右侧 28×18 pt 纯色微标：`热`=`search_badge_hot.png`（粉）、`新`=`search_badge_new.png`（橙）；`recommend_reason` 含“新”→新，非空→热；右边界统一 x=270 pt（rank 页 x=256 pt）；底部 `PPSearchHotEntryCell` 通栏按钮 `查看完整榜单 ›` 296×44 pt（`search_entry_bg.png`/`_hl`）。`完整榜单 ›` 快捷入口在 `热搜` 标题行右侧 92×44 pt。
6. **完整热搜榜单**（`PPHotSearchRankViewController`）：保持粉色导航栏 + `热搜榜单`；背景 `#F4F4F4`，顶部 10 pt inset；51 条数据；`PPHotWordCell` rank-card 样式：44 pt 行、白卡内缩 12 pt、首行上边线/末行下边线/行间细分隔；置顶行 `_rankBadgeView`（`search_badge_top.png` 34×18 pt）+ `_rankLabel` 白色 `置顶`；普通行按同一调色板与固定列；右侧 `›` 箭头 x=288 pt；下拉刷新、Loading、失败可点重试、点词返回并搜索均保留。所有 KVC 入口 `_rankLabel/_wordLabel/_tableView/_items/_loading/_refreshControl` 保持，v121 不回归。
7. **结果态**：分段/综合/时长/双列/`contentInset.bottom=49` 未改；`updateLayoutForState` 在结果态恢复 white/grouped 背景和原生分隔线。
8. **离线渲染断言**：`v132` 遍历 459 个自绘视图，`cornerRadius>0 && masksToBounds==YES` = **0**；胶囊/标签全部用预渲染 PNG。旧筛选按钮 `layer.cornerRadius` 无 `masksToBounds`，不计离屏且保持原样。

### 3.2 iOS 6 拟物玻璃图标（`scripts/make_assets.py`）
- `render_app_icon(size)`：按目标尺寸 4× 超采样（512 预览 = 2048²）→ LANCZOS；层序为三停渐变 `#FF85A9/#FB7299/#E04E7B` → 顶柔光/底暗边 → 圆角内高光镶边 → 悬浮投影 → 圆头斜天线 + 微支脚 → 白色立体机身（顶白到底微冷灰）→ 深粉内凹屏幕（深红边框、顶部内阴影、玻璃 sheen）→ 白色 `^ ^` 眼睛（投影）→ 柔和腮红 → 上半 40% 弧形玻璃高光（避开屏幕/眼睛，克制不透灰）。
- 输出 4 个 **不透明 RGB** 图标：57/114/29/58；另存 `.theos/evidence/v1.3.2/icon_preview_512.png`（圆角预览）与 `icon_preview_512_square.png`。
- `Info.plist` 保持 4 个 `CFBundleIconFiles` 与 `UIPrerenderedIcon=<true/>`；`verify.sh` 新增 IHDR 宽高断言与 plist/资源校验；`make_assets.py` 末尾 `verify_app_icons()` 校验 Resources 内 4 尺寸为 RGB 且像素精确。

### 3.3 搜索预渲染资源（`scripts/make_assets.py - generate_search_assets`）
`search_bar_bg`、`search_field_bg`、`search_tag_bg`、`search_discover_bg`、`search_discover_bg_hl`、`search_badge_hot`、`search_badge_new`、`search_badge_top`、`search_entry_bg`、`search_entry_bg_hl`、`search_refresh`、`search_icon`，均 @1x+@2x（24 个 PNG，全部入库 `Resources/`）。

## 4. 真机回归（v1.3.2 最终自测包）
| 模式 | 结果 | 关键数据 |
|---|---|---|
| `v132`（新增） | **20/20 PASS** | 15 项专项 + 5 项基础；覆盖搜索栏 48 pt/按钮 58×44/居中/粉色/粗体、#F4F4F4 画布与 3 个卡片头、历史胶囊（7 枚/3 行/44 pt 可点/长词省略/无圆角 layer）、历史点击搜索、发现 2 列等宽 + 刷新按钮/图标/点击搜索、热搜 1–10 配色/粗体/微标/右对齐、入口 296×44、榜单 51 条/置顶微标/统一配色/箭头对齐/下拉刷新、零离屏 0/459、包内图标 57/114/29/58 与 plist 版本/预渲染标记。 |
| `v121` | 34/34 PASS | 清晰度三态、播控、评论、稍后再看、空间排序、搜索默认词/发现/热搜全部通过。 |
| `bugfix` | 19/19 PASS | `samples=50 drops=0 unrecovered=0 max_main_wait_ms=2 peak_rss_mb=62.8`；`actual_rate=1.00`。 |
| `switch5` | 9/9 PASS | `first=30.3 second=39.6 last=47.8 peak=47.8 delta2to5=8.1 depth_last=2 depth_after=1 active=0`。 |
| `v120` | 41/41 PASS | 竖屏、HUD、图标、按频道排版、默认值、缓存记账等全部通过。 |
| `screens` | 7/7 PASS | 24 张真机截图。 |
| CrashReporter | **新增 0** | 各模式 before=82/after=82/new=0；正式装机后仍为 0。 |

## 5. 证据、清理与文档
- 合成图：`.theos/evidence/v1.3.2/PiliPlusIOS6_v1.3.2_contact_sheet.png`（2788×2396，8 格：搜索初始页 / 搜索发现 / 热搜 1–8 / 搜索结果 / 完整榜单 / 热搜 6–10+入口 / 图标 512 预览 / 验收摘要含真实 4 尺寸图标）。
- 单屏原图：`.theos/evidence/v1.3.2/screens/`（v132 6 张 + screens 回归 24 张 = 30 张）。
- 完整验收报告：`.theos/evidence/v1.3.2/V1_3_2_REPORT.md`；日志 `mode_*`、`verify_*.txt`、`device_*`、`device_app/`、`icon_preview_*`、`release.sha256`、`autotest.sha256`。
- 历史性能基线文字报告（仅保留两份）：`.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`、`.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`。
- **清理前后**：`.theos` 151.55 MB / 871 files + `packages` 15.77 MB / 7 files = **167.32 MB / 175,444,130 B** → `.theos` 15.49 MB / 83 files + `packages` 2.21 MB / 1 file = **17.70 MB / 18,557,386 B**（释放 156,886,744 B ≈ 149.62 MiB，-89.42%）。
- 保留 `.deb` 仅 2 个副本：`packages/com.piliplus.ios6_1.3.2_iphoneos-arm.deb` 与 `.theos/evidence/v1.3.2/PiliPlusIOS6_1.3.2_release.deb`（同哈希）；无 autotest.deb。旧版本 evidence 目录、v1.3.0/v1.3.1 下的 `optimized3/`、`baseline/`、`regression/` 等历史子目录、`.theos/{obj,_,_tmp,swift,LegacyNetworkKit,fakeroot}`、全部临时脚本/日志/预览图、根残留 `.theos/`、`PiliPlus-ios6/evidence/` 均删除。
- 文档：本轮同时更新 `README.md`、`HANDOFF.md`、`docs/{ARCHITECTURE,FEATURE_SCOPE,LESSONS_AND_GUARDRAILS,BENCHMARKS_AND_RELEASE,DEV_AND_TESTING}.md`；已提交到 `main`（最新提交见 `git log -1`）。`git status --short` 为空。

## 6. 红线（继续保持）
- 直播 PoC 延后；不改播放器/代理/缓存核心；`LegacyNetworkKit` 冻结 `eb85009`；不动其他子项目、根 `scripts/`、根 `docs/`、`templates/`、`/mnt/d/workspace/flutter/`。
- 不读取/输出账号内容、Cookie/Token；不覆盖 `PPAccounts.plist`；不 `git push`；不关机。
- 不重新引入已证伪实验（共享 X509_STORE、SSL_SESSION 跨 CTX、HTTP/2、Host 归一、回环 Keep-Alive、全局 4/6 限流、4 MB/起播前预取、图片 mapped I/O、ShouldCache 直接解码）。
- 搜索页新红线：标签/胶囊/微标一律用 `make_assets.py` 预渲染 PNG；列表与标签按钮禁止 `layer.cornerRadius + masksToBounds`；iOS 6 plain table 不要返回 footer 高度（用 header 顶条做间隔）；`UISearchBar` 实例、`_searchButton`、热词 `_rankLabel/_wordLabel`、11 行热词区（10+入口）、`v121` 发现/热搜 KVC 契约不得破坏。
