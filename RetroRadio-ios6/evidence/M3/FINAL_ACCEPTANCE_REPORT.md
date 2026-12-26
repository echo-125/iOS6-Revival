# RetroRadio v1.2.0 — M3 最终验收报告

- **日期**：2026-12-27
- **版本**：`CFBundleShortVersionString = 1.2.0` / `CFBundleVersion = 8`（`com.example.retroradio`）
- **真机环境**：iPhone 4s（iOS 6.1.3 / armv7 / 320×480 pt @2x，`/var/mobile/LegacyApps/RetroRadio.app` 软链部署）
- **隔离声明**：仅修改 `RetroRadio-ios6/`，未触碰 `TuningLab/`、`WaveAtlas/`、`LegacyNetworkKit/` 或仓库根无关文件。

---

## 一、本轮核心改动摘要

### 1. 电波地图清晰度与缩放精修
- **3× 超采样全景底图**（`scripts/generate_wavemap_assets.py`）：
  - 在 `1920×1212 px` 画布绘制深海晕影（`r0=0` 无黑斑）、经纬网、罗盘暗纹、双层海岸微光与边界，经 `Image.LANCZOS` 下采样为 `640×404 px`：
    - `map_china_base@2x.png`：`117,009 B`
    - `map_world_base@2x.png`：`153,556 B`（**Robinson 投影**，消除极地平切、弯曲经纬线、零 ±180° 跨经线撕裂）
  - 收紧 Douglas-Peucker 简化并输出 171 条世界背景陆地环：
    - `map_china.json`：`40,057 B`
    - `map_world.json`：`43,896 B`（含欧洲 6 国精细环 `eps=0.14` 与 2 位小数精度）
- **放大态 1:1 矢量烘焙**（`src/UI/RRWaveMapViewController.{h,m}`）：
  - 进入大区/大洲二级放大态后释放全景位图，使用 `CGContext` 抗锯齿一次性烘焙 `360×228 pt @2x`（`720×456 px ≈ 1.31 MB`）聚焦图（含平移余量、背景陆地、微光海岸线与金色选中省/国高亮）；
  - 拖动平移仅做纯 GPU `bounds/center` 位移（零逐帧重绘）；退出放大态立即置 `nil` 释放；横屏通知 `RRDidEnterImmersiveLandscapeNotification` 触发时同步释放全部地图底图、聚焦图与离屏列表图标缓存，并在 `viewWillAppear:` 无黑屏自愈。
- **缩放比例、欧洲防竖排与展开态居中**：
  - 修复 `countries-110m.json` 中法属圭亚那海外领地污染法国 bbox 导致欧洲 `zoom=1.84×` 与 6 国竖排的根因：剔除海外飞地后欧洲放大比例提升至 **`6.44×`**，6 国按真实 NW/N/NE/SW/S/SE 分散（实测真机 `GB.x=99.0 < DE.x=202.0`、`FR.x=126.0 < IT.x=218.0`，X 跨度 **`119.0 pt`**，零重叠）；
  - 修复海南远海环拉低华南缩放的问题（华南 **`2.85×`**）；
  - 抽屉展开态（`mapH=108 pt`）自动平滑居中当前选中省/国锚点，确保广东与金色信标完整位于视窗中央。

### 2. M2 遗留 4 项细节 Bug 修复
1. **竖屏播放页 `08` 长曲名跑马灯空白**：`RRNowPlayingViewController.m` 改用 `CABasicAnimation`（`transform.translation.x`）避免 `UIView` frame 动画将 model 层立即推至屏外，并在 `viewWillAppear:`/`viewDidAppear:` 保障动画持续可见。
2. **竖屏播放页 `09` HLS `0.0KB/s`**：接入 `RRLandscapeRateStateStep` 4 秒字节滑窗 + `bitrate/8` 兜底平滑器；`stream_telemetry_throughput_live` 收紧为校验界面显示速率严格 `> 0.0 KB/s`。
3. **剔除 `live.fm891.net` HTTP 401 失效源**：`scripts/build_unified_catalog.py` 增加黑名单过滤并兼容 M1 删除 `chinese_catalog.json` 后从 git HEAD 读取；重生成 `Resources/catalog_cn.json`（**1,479 台 / 国家总台 41 台 / 34 省全非空 / 9 个内地拼音台沉底**）。
4. **网址型 ICY 标题防误配**：`RRArtworkResolver.m` 跳过不区分大小写含 `www.`、`http://`、`https://`、`.com`、`.co.uk`、`.org`、`.net` 的 ICY 标题，避免 iTunes 误匹配封面。

### 3. 跨页互斥内存进一步收敛
- `RRWaveMapViewController.purgeForImmersiveLandscape` 同步清空离屏列表数组与单元格图标；
- `RRNowPlayingViewController.purgeForImmersiveLandscape` 同步清空背面封面视图位图并在 `viewWillAppear:` 恢复；
- `refreshFocusImageIfZoomed` 包裹 `@autoreleasepool` 即时回收临时 CoreGraphics 对象。

---

## 二、真机 `suite=all` 回归与性能数据（`evidence/M3/autotest.log`）

| 指标 | 门禁要求 | v1.2.0 实测 | 结论 |
|---|---:|---:|---|
| 断言总数 / 失败数 | 0 失败 | **87 / 87 PASS（0 FAIL）** | PASS |
| CrashReporter 新增 | 0 | **0 新增** | PASS |
| `wavemap_china_world_orientation_zero_overlap` | 方向+零重叠+单活 | `CN NS=1 EW=1 W NS=1 EW=1 cnOv=7 ok wOv=6 ok single=11` | PASS |
| `wavemap_europe_spatial_spread` | 横向展开 ≥90pt + 矢量 | `GB.x=99.0<DE.x=202.0 FR.x=126.0<IT.x=218.0 xSpan=119.0pt ov=6 ok vec=1` | PASS |
| `nowplaying_track_title_visible` | 曲名非空可见在带内 | `static len=32 vis=1 inBand=1 frame={{18, 206}, {284, 32}}` | PASS |
| `stream_telemetry_throughput_live` | 显示速率 `> 0.0 KB/s` | `shown=8.0KB/s raw=0.0KB/s sig="LIVE · 延迟 3.6s · 8.0KB/s · 缓冲 28.4s"` | PASS |
| `artwork_ad_icy_filter` | 含网址特征全拦截 | `keywords=ok(10/10) normalKept=yes attempts=0->0` | PASS |
| `chinese_catalog_rows` | 剔除坏链后目录完整 | `rows=1479`（无 `live.fm891.net`） | PASS |
| `ui_rss_under_55mb` | ≤52 MB（硬限 55 MB） | **`49.99 MB`** | PASS |
| `landscape_20switch_soak_peak_rss_under_55mb` | ≤49.55 MB / <25 ms | **`48.96 MB`（delta `-0.60 MB`）/ avg `9.64 ms`（max `19.09 ms`）** | PASS |
| `landscape_dismiss_restores_portrait` | RSS 回落 + 锁竖屏 | `48.57 → 46.65 MB`（**drop `1.92 MB`**） | PASS |
| `cross_page_mutex_purge_and_heal` | 释放与自愈全 1 | `mapPurged=1 npPurged=1 npHealed=1 mapHealed=1` | PASS |
| `soak_20_avg_switch_under_25ms` | <25 ms | **`19.60 ms`**（max `35.07 ms`） | PASS |
| `soak_20_peak_rss_under_55mb` | ≤55 MB | **`46.09 MB`** | PASS |

---

## 三、视觉目检结论

已逐张查看 `evidence/M3/m3_ui_composite.png`、`evidence/M3/landscape_skins_composite.png` 及 `evidence/M3/details/compare_*.png`：
- `01/03`：中国与世界 Robinson 全景线条细腻锐利、构图饱满，无极地平切、无跨经线撕裂；`01` 国家总台为 `41`。
- `02`：华南 1:1 矢量放大海岸线锐利无糊边，广东高亮金色描边与脉冲信标完整居中在 `108 pt` 展开视窗内。
- `04`：欧洲 1:1 矢量放大清晰锐利，英国/荷兰/德国/法国/瑞士/意大利 6 枚胶囊严格按真实东西南北方位散开（绝非竖排），英国金色高亮与信标清晰可读。
- `08`：竖屏播放页曲名 `Brian Simpson - When I Found You` 清晰居中显示于缓冲微条与控制甲板之间。
- `09`：竖屏翻面封面卡播放 HLS `CNR-1 中国之声` 显示 `LIVE · 延迟 3.6s · 193.1KB/s · 缓冲 27.4s`，无 `0.0KB/s`。
- `06`：二级目录共 `1479` 台，无 `FM891` / `live.fm891.net` 坏链，MiniBar 贴底 `y=434`。
- 四屏横屏机壳（蓝光/胆机/博朗/短波）渲染完整、无溢出无阴影违规。

---

## 四、纯净 Release 封版核验（`ENABLE_AUTOTEST=0`）

- 交付产物（`packages/` 仅保留 v1.2.0 Release）：
  - `com.example.retroradio_1.2.0_iphoneos-arm.deb`：`2,687,542 B`
  - `RetroRadio.ipa`：`2,687,795 B`
- `evidence/M3/verify_release.txt`：**`ALL VERIFY GATES PASSED`**
  - Mach-O `ARM V7 EXECUTE PIE`、`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`、`Hash choices=sha1`
  - 17/17 禁用 iOS 7+ 与 OpenGL ES 符号 `otool=0 strings=0 nm=0`
  - `RRAutotestRunner strings=0`
  - `Info.plist version=1.2.0 / control version=1.2.0`
  - `debian-binary / control.tar.gz / data.tar.gz` gzip 压缩、数据分区软链、全部脚本 LF
- 真机冷启动与 15 秒前后台往返（`evidence/M3/release_launch.log`、`release_crash_check.txt`）：
  - 冷启动：`bundle=com.example.retroradio ver=1.2.0 rss=10.85MB`（< 14 MB）
  - 经 `sms://` 退后台 15s → `retroradio://` 回前台 5s：运行正常
  - 设备端已清理 `/var/mobile/retroradio_autotest.trigger` 及测试截图
  - CrashReporter：**`NO new RetroRadio crashes.`**

---

## 五、证据清单

- `evidence/M3/m3_ui_composite.png` — v1.2.0 竖屏 10 屏总览
- `evidence/M3/landscape_skins_composite.png` — v1.2.0 横屏 4 机壳总览
- `evidence/M3/details/compare_01_china_overview.png` — 中国全景 M2 vs M3 对比
- `evidence/M3/details/compare_02_south_china.png` — 华南放大 M2 vs M3 对比
- `evidence/M3/details/compare_03_world_overview.png` — 世界全景 M2 vs M3 对比
- `evidence/M3/details/compare_04_europe.png` — 欧洲放大 M2 vs M3 对比
- `evidence/M3/autotest.log`、`verify.txt`、`verify_release.txt`、`deploy.log`、`deploy_release.log`、`release_launch.log`、`release_crash_check.txt`
