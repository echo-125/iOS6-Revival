# RetroRadio v1.2.1 最终验收报告

- **版本**：`1.2.1`（`CFBundleVersion=9`，`com.example.retroradio`）
- **目标设备**：iPhone 4s（iOS 6.1.3 / armv7 / 320×480pt @2x）
- **日期**：2026-12-27
- **结论**：**通过封版**（`suite=all` **90/90 PASS**，0 失败，0 新崩溃；Release 门禁 **18/18** 全绿）

---

## 一、核心升级摘要

### 1. 全幅电波地图（`320×321 pt`）
- `scripts/generate_wavemap_assets.py` 画布从 `320×202 pt` 扩展为 **`320×321 pt`**，在 `1920×1926 px`（3× 超采样）下绘制并通过 `Image.LANCZOS` 下采样输出：
  - `Resources/map_china_base@2x.png`：`155,274 B`（`640×642 px`）
  - `Resources/map_china.json`：`49,824 B`（34 省、7 大区、南沙远海环已剔除）
  - `Resources/map_world_base@2x.png`：`171,089 B`（`640×642 px`，Robinson 投影无 ±180° 撕裂）
  - `Resources/map_world.json`：`47,033 B`（6 大洲、23 国、175 `bgRings`、欧洲 6 国精细环无海外飞地污染）
- 底部软过渡融合至深海兜底色 `#0A111A`，`MiniPlayerBar` 隐藏（总高 `367 pt`）时无缝不露白边。
- 放大态改用 `360×321 pt @2x`（`720×642 px ≈ 1.85 MB`）1:1 抗锯齿 `CGContext` 矢量聚焦烘焙（`@autoreleasepool`、单活位图约束），拖动纯 GPU 位移零重绘；跨页互斥与 `viewWillAppear:` 自愈已实测通过。

### 2. 三档物理滑盖抽屉（`RRMapBottomSheetView`）与双向智能联动
以有 MiniBar 时 `H = 321 pt` 计：
| 档位 | 顶边 `y` | 抽屉高 | 地图可视高 | 列表高 / 内容 |
| :--- | :---: | :---: | :---: | :--- |
| `Minimized` | `287 pt` | `34 pt` | **`287 pt`** | 仅露拉丝枪灰把手栏 + 内凹防滑抓手 |
| `Half` | `165 pt` | `156 pt` | **`165 pt`** | 把手栏 + `26 pt` 独立筛选条（4 等宽胶囊）+ **`96 pt`（精确 2 行 48pt 电台）** |
| `Full` | `28 pt` | `293 pt` | `28 pt` 顶露边 | 顶部 `28 pt` 半透明暗色露边 + 把手栏 + 筛选条 + **`233 pt`（约 5 行电台）** |

- 零 `layer.shadowOpacity` 离屏阴影：顶沿悬浮阴影为预烘焙 `320×8 pt @2x` 透明→黑 `alpha 0.42` 渐变图。
- 手势跟手拖拽 + 速度吸附（`vy < -260` 升档、`vy > 260` 降档，纯 iOS 6 `UIViewAnimationOptionCurveEaseOut`，零 `usingSpringWithDamping`）。
- 智能联动：冷启动/退回全景/进入大区保持 `Minimized`；点选具体省/国自动弹至 `Half` 且锚点精准居中上半可视带（`广东 y=82.5`、`英国 y=82.5`）；`Half` 态拖动地图自动沉回 `Minimized`；`Full` 态点顶部 `28 pt` 露边收起至 `Half`。

### 3. `03 博朗` 横屏曲名硬截断修复
- `RRLandscapeMarqueeView` 新增 `truncateWithEllipsis` 模式，`03 博朗` 曲名标签显式启用 `NSLineBreakByTruncatingTail`（枚举值 `4`）并限制于左侧象牙面板安全区内（`maxX=226.0`，与右侧控制区隔离，与下方遥测行右对齐），消除超长曲名无省略号硬切。

---

## 二、门禁与真机验收结果

### 1. 构建与静态安全门禁（`verify_release.txt`）
- `ENABLE_AUTOTEST=0 CLEAN=1` 干净重建：`com.example.retroradio_1.2.1_iphoneos-arm.deb`（`2,752,540 B`）、`RetroRadio.ipa`（`2,752,864 B`）。
- Mach-O：`ARM V7 EXECUTE PIE`，`LC_VERSION_MIN_IPHONEOS version 6.0 / sdk 6.1`，签名 `Hash choices=sha1`。
- 禁用符号扫描：**18/18**（新增 `usingSpringWithDamping`）`otool=0 strings=0 nm=0`。
- `RRAutotestRunner strings=0`，`Info.plist version=1.2.1 / control version=1.2.1`，gzip `.deb`，`/var/mobile/LegacyApps/RetroRadio.app` 软链布局，全脚本 LF 换行。

### 2. `ENABLE_AUTOTEST=1` 全量真机回归（`autotest.log`）
- **总计**：`checks=90 failures=0`（0 失败，CrashReporter **0 新增**）
- **新增 3 项专项断言**：
  - `wavemap_sheet_3detents_and_snap`：PASS（`H=321 minY=287/vis=287 halfY=165/vis=165/tbl=96 fullY=28/tbl=233 snap=11111 shadow0=1`）
  - `wavemap_sheet_smart_linking`：PASS（`ovMin=1 cnZMin=1 gdHalf=1 gdY=82.5 euZMin=1 gbHalf=1 gbY=82.5 peek->Half=1 pan->Min=1`）
  - `landscape_braun_track_truncation`：PASS（`lineBreak=4 textLen=19 maxX=226.0 lblW=152.0 boxW=152.0`）
- **核心性能与内存指标**：
  - `wavemap_europe_spatial_spread`：PASS（`GB.x=119.0<DE.x=222.0 FR.x=146.0<IT.x=238.0 xSpan=119.0pt ov=pills=6 ok vec=1`）
  - `ui_rss_under_55mb`：PASS（`51.82 MB` ≤ 52 MB）
  - `landscape_20switch_soak_peak_rss_under_55mb`：PASS（`peak=49.20 MB` ≤ 49.55 MB，`delta=-0.36 MB` 较 v1.1.0，`avg=10.37 ms`，`max=18.66 ms`）
  - `landscape_dismiss_restores_portrait`：PASS（`49.20 -> 47.57 MB`，释放 `1.62 MB`）
  - `cross_page_mutex_purge_and_heal`：PASS（`mapPurged=1 npPurged=1 npHealed=1 mapHealed=1`）
  - `soak_20`：PASS（`avg=19.85 ms`，`max=34.39 ms`，`peak=47.29 MB`，`delta=2.18 MB`）

### 3. Release 部署、冷启动与前后台往返
- `release_launch.log`：`RetroRadio launched bundle=com.example.retroradio ver=1.2.1 rss=10.88MB`（`< 14 MB`）
- 15 秒系统应用（`sms://`）后台 → 5 秒切回前台（`retroradio://`）：`release_crash_check.txt` 显示 **`NO new RetroRadio crashes.`**

---

## 三、交付证据清单（`evidence/v1.2.1/`）
- `sheet_3states_composite.png`：全幅地图 + 三档滑盖抽屉 3×1 对比图（已逐张目检确认）
- `v121_ui_composite.png`：10 屏竖屏总览图（已逐张目检确认）
- `landscape_skins_composite.png`：4 屏横屏机壳总览图（已逐张目检确认）
- `verify_release.txt`：Release 构建 `verify.sh` 完整输出（18/18 全绿）
- `autotest.log` / `crash_check.txt`：真机 `suite=all` 90/90 日志与崩溃对比
- `release_launch.log` / `release_crash_check.txt`：Release 冷启动与前后台往返日志
- `screenshots/`：全部原始 `@2x` 截图（含 `sheet_01_min.png` ~ `sheet_03_full.png`）
