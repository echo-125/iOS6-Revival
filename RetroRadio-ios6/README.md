# RetroRadio — iOS 6 拟物网络收音机（v1.2.0）

面向已越狱 **iPhone 4s（iOS 6.1.3 / armv7 / 320×480pt @2x）** 的原生 Objective-C 网络收音机：
竖屏 4-Tab 拟物界面（电波地图 / 卡带盲盒 / 收藏 / 搜索）+ `292×168` 胡桃木电波滚轮竖屏播放页 + 横屏全屏四机壳拟物收音机，原生 `MPVolumeView` 音量交互、ICY 曲名/封面、现代 TLS 中继与 HLS 支持。

- **当前正式版本**：`v1.2.0`（`CFBundleVersion=8`，`com.example.retroradio`）
- **最终验收**：真机 `suite=all` **87/87**、0 失败、CrashReporter **0 新增**；横屏 20 次切台峰值 RSS **`48.96 MB`** / 均值 **`9.64 ms`**；Release `verify.sh` 全绿（`RRAutotestRunner strings=0`）；冷启动 `ver=1.2.0 rss=10.85MB`、15s 前后台往返 0 崩溃。
- **验收报告**：[evidence/M3/FINAL_ACCEPTANCE_REPORT.md](evidence/M3/FINAL_ACCEPTANCE_REPORT.md) · [CHANGELOG.md](CHANGELOG.md)

![v1.2.0 真机 10 屏验收总览](evidence/M3/m3_ui_composite.png)

![v1.2.0 横屏四机壳总览](evidence/M3/landscape_skins_composite.png)

## 功能概览

- **竖屏**：发现/华语分类目录（441 台）、收藏、搜索、设置；胡桃木拟物播放页（06a/06b）带 3D 翻面封面卡、VU 电平表、RX/吞吐/缓冲遥测与 Loading 状态；右下角自绘 20×20pt 全屏展开按钮进入横屏。
- **横屏四机壳**（固定 480×320pt 画布，顶部 26pt 操控栏，主收音机 464×286pt）：实时切换四款 `CGContext` 预烘焙 `@2x` 机壳——
  - **01 蓝光 Marantz**：胡桃木侧板、拉丝香槟铝面板、真实音频驱动 VU 摆针、可拖拽 FM 调谐针、四枚拉丝铝胶囊键、车削音量钮与滚花飞轮；
  - **02 胆机 WalnutTube**：胡桃木箱体 + 黄铜倒角内框、麻布网罩、黄铜双模视窗（封面/双真空管灯丝辉光）、琥珀调谐盘 + 圆周拖拽、三键主控；
  - **03 博朗 Braun**：象牙白磨砂机身、圆点矩阵网罩、纯黑调谐窗 + 橘红指针、鹅黄/橘红块状律动、凹面浅灰大圆盘、六枚机械图标键、深炭黑 `#1E1E1C` 曲名跑马灯；
  - **04 短波 Shortwave**：炭黑阳极氧化机身 + 四角内六角螺丝、黄绿 LCD 反显状态块 + 七段数码管频率 + 10 段 LCD 频谱、点阵跑马灯、M1–M6 收藏直达键、JOG 指窝调谐盘。
- **音频/网络**：HTTP/ICY MP3、HTTPS 经 LegacyNetworkKit 静态 LNK（OpenSSL 3.5.8）回环中继、HLS `.m3u8` 改写；iTunes 封面反查带 1.0s 防抖与防串台校验，广告/台呼 ICY 标题（`advert`/`advertisement`/`commercial`/`sponsor`/`station id`）跳过反查保持台标。
- **内存/性能铁律**：单活皮肤位图缓存（退出/内存警告即释放）、横竖屏 CADisplayLink 互斥（横屏 `frameInterval=3`）、纯 Frame + `autoresizingMask`、零在线阴影/圆角离屏叠加。

## v1.2.0 核心特性（M1–M3 汇总）

1. **统一目录与懒加载世界库**：`catalog_cn.json`（34 省短键 / **1,479 台** / 国家总台 41 台，已剔除 `live.fm891.net` 401 坏链并将 9 个内地拼音台沉底）；`world_stations.json`（23 国 / 20 精选）按需懒加载并在切回中国或横屏时释放。
2. **高清电波地图（3× 超采样全景 + 1:1 矢量聚焦烘焙）**：
   - 中国 Albers / 世界 Robinson 投影（3× 超采样 `1920×1212 → 640×404 px`）；
   - 点击大区/大洲进入 `CGContext` 1:1 抗锯齿矢量聚焦图（`360×228 pt @2x`，含平移余量与金色选中高亮），纯 GPU 平移零重绘；
   - 修复法属圭亚那污染欧洲 bbox 导致的竖排布局（欧洲 `6.44×`、`xSpan=119.0pt` 真实地理分布）及海南远海环拉低华南缩放的问题；展开抽屉（`mapH=108pt`）自动居中选中省/国。
3. **卡带盲盒 & `292×168` 胡桃木电波滚轮**：4-Tab 架构（地图 | 盲盒 | 收藏 | 搜索），二级页 `hidesBottomBarWhenPushed = YES`、`RRMiniPlayerBar` 二级页贴底 `y=434` / 根页 `y=385`；竖屏播放页支持惯性滚轮、3D 翻面封面卡、`CABasicAnimation` 跑马灯与 `RRLandscapeRateStateStep` HLS 速率平滑。
4. **封面防误配**：`RRArtworkResolver` 拦截广告/台呼及网址特征（`www.` / `http://` / `https://` / `.com` / `.co.uk` / `.org` / `.net`）的 ICY 标题，避免错误反查 iTunes 封面。
5. **跨页互斥与内存收敛**：进入横屏自动释放地图、盲盒、竖屏播放页离屏位图与列表图标缓存，`viewWillAppear:` 无黑屏自愈；横屏 20 次切台峰值 RSS **`48.96 MB`**。

## v1.1.1 关键修补

1. **横屏闪退根治**：真机 4 份 CrashReporter 均为 UIKit 内部未捕获 `UIApplicationInvalidInterfaceOrientation`（“Supported orientations has no common orientation with the application, and shouldAutorotate is returning YES”）。根因是 AppDelegate 此前在横屏激活时把窗口掩码收窄为 Landscape-only，而层级内竖屏控制器仍声明 Portrait，交集为 0；设备方向通知稍后到达即崩溃。现 `AppDelegate supportedInterfaceOrientationsForWindow:` 恒返回 `AllButUpsideDown`，由控制器声明严格隔离（竖屏控制器 Portrait、横屏控制器 Landscape / LandscapeRight）；并新增真机方向通知回归断言 `landscape_orientation_notification_no_exception`。
2. **四皮肤音量条旋钮居中**：iOS 6 `UISlider` 将 thumb 图居中于 bounds，而轨道中心约高 4pt；在 `volumeThumbForSkin:` 画布底部增加 5.5pt 透明垫片，实测旋钮与轨道垂直中心偏差由 `+3.0pt` 收敛至 `-0.25pt`。
3. **博朗曲名消失**：`RRLandscapeMarqueeView` 改用 `CABasicAnimation` 平移动画，model 层保持 `x=0` 可见；新增 `landscape_braun_track_visible` 断言（`lum=0.117 hidden=NO covered=NO inPlace=yes`）。
4. **短波 HLS 速率平滑**：4s 字节滑动窗 + 1.5s 平滑 + 6s 无进度按 `bitrate/8` 兜底，界面零次显示 `0.0 KB/s`。
5. **合成图图注修复**：`scripts/make_composites.py` 循环缩进修正，四屏底部图注 `01/02/03/04` 全部显示。

## 构建、验证与真机测试

需在 WSL 中通过 Theos（`/root/theos`）构建，建议始终开启 `pipefail`：

```bash
cd RetroRadio-ios6

# 1. 自测版构建、部署并跑全量真机回归（输出目录落在 gitignored 构建缓存内）
ENABLE_AUTOTEST=1 make -j2 package FINALPACKAGE=1 ENABLE_AUTOTEST=1
bash scripts/deploy.sh
bash scripts/run_autotest.sh all 420 tmp/autotest

# 2. 正式版干净重建 + 全部门禁
ENABLE_AUTOTEST=0 CLEAN=1 bash scripts/build.sh
bash scripts/verify.sh

# 3. 正式包部署真机 + 冷启动/CrashReporter 复核
bash scripts/deploy.sh
bash scripts/release_check.sh
```

说明：
- 真机地址与凭据由脚本从本地 `.mh_secrets` 读取（不入库，文档只写占位符）；构建产物落在 gitignored 的 `.theos/`、`packages/`。
- `scripts/build.sh` 自动维护 `.theos/last_build_mode`；`verify.sh` 校验 ARMv7 PIE、iOS 6.0/sdk 6.1、SHA-1 签名、禁用 iOS 7+ 符号三路全 0、gzip `.deb`、版本一致性、数据分区软链、LF 等。
- `ENABLE_AUTOTEST=0` 的 Release 物理剥离 `RRAutotestRunner`；`scripts/run_autotest.sh` 通过 `/var/mobile/retroradio_autotest.trigger` 拉起 `suite=all`。

## 目录结构

```text
RetroRadio-ios6/
├── Makefile / control / Resources/       Theos 工程、版本清单、种子/中文目录与图标
├── src/
│   ├── main.m / AppDelegate.m            入口、LNK 接入、未捕获异常落盘、方向委托
│   ├── Audio/  Network/  Core/           音频引擎、回环中继、HLS/ICY、封面解析、日志等
│   └── UI/                               竖屏拟物界面 + RRLandscape* 横屏四机壳
├── scripts/                              build / verify / deploy / run_autotest / 合成图
├── evidence/                             入库的真机终版证据（Landscape/v1.1.1_REPORT.md 等）
├── docs/                                 视觉精修需求记录
├── CHANGELOG.md                          版本记录
├── FINAL_ACCEPTANCE_REPORT.md            最终验收报告（v1.1.1）
└── DEVELOPMENT_PLAN.md                   原始开发流程与里程碑规范
```

## 已知边界

- 只支持 iOS 6（`armv7`）；Bundle ID 仍为占位 `com.example.retroradio`，公开发布前应替换并补充第三方组件/电台来源许可声明。
- 实时流可用性依赖外部电台/CDN；广告插播期间按设计保留台标而不反查封面。
- 长时间熄屏后台续航与 600s 连续直播长稳未在 v1.1.1 重复，建议作为独立专项验证。
- `packages/` 中的正式 `.deb`/`.ipa` 为本地最终交付包（不入库，交付前已保留）；`.theos/` 构建缓存已在交付清理时移除，可随时重新生成。