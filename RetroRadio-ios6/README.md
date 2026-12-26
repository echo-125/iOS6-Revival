# RetroRadio — iOS 6 拟物网络收音机（v1.2.1）

面向已越狱 **iPhone 4s（iOS 6.1.3 / armv7 / 512 MB RAM / 320×480pt @2x）** 的原生 Objective-C 网络收音机：
竖屏 4-Tab 拟物架构（**全幅电波地图 + 三档物理滑盖抽屉** / **独立卡带盲盒** / **收藏与 M3U 订阅** / **全球搜索**）、`292×168` 胡桃木电波滚轮竖屏播放页、以及 **4 款经典横屏拟物收音机皮肤**；内置静态编译 **OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2** 现代 TLS & HLS 回环中继，统一 **1,479 台华语目录 + 580 台全球懒加载目录**。

- **当前封版版本**：`v1.2.1`（`CFBundleVersion=9`，`com.example.retroradio`，tag `retroradio-ios6-v1.2.1-sealed`）
- **终版真机验收**：`suite=all` **90/90 PASS**（0 失败，CrashReporter **0 新增**）· 冷启动 RSS **`10.88 MB`** · 横屏 20 次切台峰值 RSS **`49.20 MB`**（均值 **`10.37 ms`**）· 竖屏 `soak_20` 峰值 **`47.29 MB`**（均值 **`19.85 ms`**）· Release `verify.sh` **18/18** 禁用符号三路全 **`0`**、`RRAutotestRunner strings=0`
- **终版报告与日志**：[evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md](evidence/v1.2.1/FINAL_ACCEPTANCE_REPORT.md) · [evidence/HISTORY.md](evidence/HISTORY.md) · [CHANGELOG.md](CHANGELOG.md)

![v1.2.1 全幅电波地图与三档滑盖抽屉](evidence/v1.2.1/sheet_3states_composite.png)

![v1.2.1 真机 10 屏竖屏总览](evidence/v1.2.1/v121_ui_composite.png)

![v1.2.1 四款横屏拟物机壳总览](evidence/v1.2.1/landscape_skins_composite.png)

---

## 核心特性

1. **全幅电波地图 + 三档可拖拽滑盖抽屉（Tab 0 `地图`）**
   - `320×321 pt` 全幅画布（3× 超采样 `1920×1926 px` → `Image.LANCZOS` 下采样 `640×642 px`）；中国 Albers / 世界 Robinson 投影（无 ±180° 撕裂、无极地平切、底部渐变融入深海色 `#0A111A`）。
   - 放大态使用 `CGContext` 1:1 抗锯齿矢量聚焦烘焙（`360×321 pt @2x ≈ 1.85 MB`，`@autoreleasepool`、单活位图），拖动纯 GPU 位移零逐帧重绘。
   - 浮于地图上的 **`RRMapBottomSheetView`** 三档停靠（有 MiniBar 时 `H=321 pt`）：
     - `Minimized`（`y=287`, `mapVis=287 pt`）：`34 pt` 拉丝枪灰把手栏 + 内凹防滑抓手；
     - `Half`（`y=165`, `mapVis=165 pt`）：把手栏 + `26 pt` 独立四等宽筛选条（`全 | 音 | 新 | 交`）+ `96 pt`（精确 2 行 48pt 电台）；
     - `Full`（`y=28`, 顶部 `28 pt` 暗色露边点按收起）：把手栏 + 筛选条 + `233 pt`（约 5 行电台）。
   - 顶沿预烘焙 `320×8 pt @2x` 渐变悬浮阴影（零 `layer.shadowOpacity`）；纯 iOS 6 速度吸附（无 `usingSpringWithDamping`）；与地图缩放、选区居中（`广东 y=82.5`、`英国 y=82.5`）及拖动让路双向智能联动。
   - 右上 `[列表]` 推入统一 `1,479` 台华语目录页，左上 `[⚙]` 推入设置与节点测速页，二级页均 `hidesBottomBarWhenPushed=YES`（`RRMiniPlayerBar` 自动贴底 `y=434`，根页归位 `y=385`）。
2. **独立卡带盲盒（Tab 1 `盲盒`）**
   - 多场景拟物磁带卡墙（复用池 ≤ 5 张）、双卷盘 `CADisplayLink`（`frameInterval=3`）转动动画与「抽一盘磁带」随机减速抽取；滑动浏览不中断当前播放，切页/退后台自动停帧。
3. **收藏与 M3U 订阅 / 全球搜索（Tab 2 `收藏` / Tab 3 `搜索`）**
   - 支持星标电台、最近播放、URL 去重持久化、手动添加/导入自定义 M3U、多节点 Radio Browser HTTPS 并发测速与 `0.5s` 防抖分页搜索。
4. **竖屏 `292×168` 胡桃木电波滚轮播放页**
   - 惯性调谐滚轮（拖动过程 0 切台、停稳锁定 1 次切台）、5 格真实音频能量电平表、RX 脉冲灯、`RRLandscapeRateStateStep` 4s 滑动窗口 HLS 速率平滑、`CABasicAnimation` 长曲名跑马灯、3D 翻面封面卡与右下角横屏全屏入口。
5. **横屏 4 款经典拟物收音机皮肤（`480×320 pt`）**
   - **01 蓝光 Marantz** / **02 胡桃木胆机 WalnutTube** / **03 博朗 Braun**（`NSLineBreakByTruncatingTail` 尾部省略号）/ **04 短波军工 Shortwave LCD**（`M1–M6` 预设键保留当前调谐队列）。
   - 单活整屏 `@2x` 位图缓存 + `RRDidEnterImmersiveLandscapeNotification` 跨页互斥释放（地图/盲盒/竖屏播放页/离屏图标缓存同步清理）+ `viewWillAppear:` 无黑屏自愈。
6. **音频、现代 TLS 与目录**
   - 回环 HTTP 代理支持 `ICY 200 OK`、字节级 `icy-metaint` 剥离、HTTPS 音频流（OpenSSL 3.5.8）与 HLS `.m3u8` 改写；`RRArtworkResolver` 拦截广告/台呼与网址特征 ICY 标题，避免误查封面。
   - 统一 34 省短键华语库 `Resources/catalog_cn.json`（**1,479 台** / 国家总台 41 台，已剔除 `live.fm891.net` 401 坏链并将 9 个内地拼音台沉底）+ 懒加载 `Resources/world_stations.json`（**23 国 / 20 精选**，共约 580 台）。

---

## 构建前置、验证与部署

### 环境要求
- WSL / Linux 交叉编译环境，安装 [Theos](https://theos.dev)（默认 `/root/theos`）与 `iPhoneOS6.1.sdk`
- 同级目录存在公共静态网络库 `../LegacyNetworkKit/`（由 `Makefile` 引入 `LegacyNetworkKit.mk`）
- Python 3 + Pillow（仅重新生成地图底图/总览图时需要）
- 真机 SSH 凭据通过环境变量或本地 `.mh_secrets`（已被 `.gitignore` 忽略）提供：`DEVICE_IP`、`DEVICE_PW`

### 常用命令

```bash
cd RetroRadio-ios6

# 1. 构建并校验 ENABLE_AUTOTEST=1 自测版
ENABLE_AUTOTEST=1 ./scripts/build.sh
./scripts/verify.sh

# 2. 部署至 iPhone 4s 并跑全量真机回归（90 项断言）
export DEVICE_IP="<device-ip>" DEVICE_PW="<password>"   # 或写入 .mh_secrets
./scripts/deploy.sh
./scripts/run_autotest.sh all 420 tmp/autotest

# 3. 干净重建纯净 Release（ENABLE_AUTOTEST=0，物理剥离 RRAutotestRunner）并校验 18/18 门禁
ENABLE_AUTOTEST=0 CLEAN=1 ./scripts/build.sh
./scripts/verify.sh

# 4. 部署 Release 并执行冷启动/崩溃检查
./scripts/deploy.sh
./scripts/release_check.sh
```

> **核心门禁**：`TARGET := iphone:clang:6.1:6.0`、`ARCHS := armv7`、`TARGET_CODESIGN_FLAGS := -Hsha1 -S`、gzip `.deb`（`deb_pack.sh`）、`-Werror`、`-DRR_ENABLE_LNK=1`、数据分区安装（`/var/mobile/LegacyApps/RetroRadio.app` + `/Applications/RetroRadio.app` 软链）、`scripts/verify.sh` **18/18 禁用 iOS 7+ / OpenGL ES 符号三路全 `0`**、全脚本 LF 换行。

---

## 目录结构

```text
RetroRadio-ios6/
├── Makefile / control / Resources/     Theos 工程、Info.plist、统一目录与超采样地图资源
├── src/
│   ├── main.m / AppDelegate.m          入口、静态 LNK 接入、异常落盘、方向委托
│   ├── Audio/                          RRAudioEngine、RRStreamRelay（HTTP/ICY/TLS/HLS）
│   ├── Network/                        RRHTTPClient、RadioBrowserAPI、RRImageCache、RRArtworkResolver、RRM3UParser
│   ├── Model/                          RRStation、RRStationStore
│   ├── Core/                           RRPreferences、RRLogger、RRAutotestRunner（仅 ENABLE_AUTOTEST=1）
│   └── UI/                             全幅地图+滑盖抽屉、卡带盲盒、滚轮播放页、横屏四皮肤
├── scripts/                            build / verify / deploy / dev / run_autotest / 资产与合成图脚本
├── layout/DEBIAN/                      postinst / postrm（LegacyApps 软链布局）
├── evidence/
│   ├── v1.2.1/                         终版封版证据（报告、3 张总览图、verify/autotest/launch 日志与原图）
│   └── HISTORY.md                      M0–v1.2.1 全里程碑关键数据与根因修复归档
├── docs/                               历史设计提案与施工单（已标注完成状态）
├── CHANGELOG.md                        v0.1.0–v1.2.1 完整版本日志
├── FINAL_ACCEPTANCE_REPORT.md          v1.2.1 最终验收报告摘要
└── DEVELOPMENT_PLAN.md                 原始 M0–M4 开发流程规范（已完成）
```

## 已知边界与待办
- 仅面向 iOS 6.x（`armv7`）；`CFBundleIdentifier` 目前仍为占位 `com.example.retroradio`，公开发布前应替换并补齐第三方与电台来源许可声明。
- 实时流可用性依赖外部电台/CDN；广告与网址型 ICY 标题按设计保留台标。
- `soak_play` 600s 连续直播已在 v1.0.0 验证通过（`peak=17.36 MB`），后续大版本音频引擎改动时可按需复跑。
