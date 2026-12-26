# iOS6 Revival

> Native Objective-C / C applications, a reusable modern-TLS network library, Theos project templates, and real-device engineering notes for **jailbroken iPhone 4s (`iOS 6.1.3` / `armv7`)**.
>
> 面向 **已越狱 iPhone 4s（`iOS 6.1.3` / `armv7`）** 的原生 Objective-C / C 应用、现代 HTTPS 网络底座、可复用 Theos 脚手架模板与真机工程手册。

[中文说明](#zh) · [English](#en) · [文档索引](docs/README.md) · [Agent 快速接手指南](#agent-guide)

## Screenshots / 真机截图 (640×960)

| KumoneIOS6 — Playlists & 3×2 Grid / 歌单首页与宫格 | KumoneIOS6 — Now Playing / 正在播放与私人 FM |
| :-- | :-- |
| ![KumoneIOS6 Playlists](docs/IMG_0153.PNG) | ![KumoneIOS6 Now Playing](docs/IMG_0154.PNG) |

| KumoneIOS6 — Bilingual Lyrics / 双语滚动歌词 | MyWeather — Live Weather & 24h Curve / 实时天气与 24 小时曲线 |
| :-- | :-- |
| ![KumoneIOS6 Lyrics](docs/IMG_0155.PNG) | ![MyWeather Live](docs/IMG_0156.PNG) |

---

<a id="zh"></a>

## 中文版

本仓库是一个 **iOS 6 复兴 Monorepo**：底层是跨项目复用的现代网络底座、脚手架与工程文档；上层是彼此隔离、可独立构建/部署/封版的原生应用矩阵。当前包含 **6 个已上真机验证的原生应用**（`PiliPlus-ios6`、`MorningHubIOS6`、`lumone-ios6`、`kumone-ios6`、`RetroRadio-ios6`、`WeatherIOS6`），以及 `LegacyNetworkKit` 与 `templates/project`。

> iOS 6 上不存在 Swift / SwiftUI / Flutter / React Native 运行时；本仓库全部采用 Objective-C / C / C++。
> 设备内置 OpenSSL 为 `0.9.8zg`（不支持 TLS 1.2），现代严格 HTTPS 站点在系统栈下会握手失败；[LegacyNetworkKit](LegacyNetworkKit/) 通过静态链接 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2 解决。`PiliPlus-ios6`、`MorningHubIOS6`、`lumone-ios6`、`RetroRadio-ios6`、`WeatherIOS6` 均接入 LNK；`kumone-ios6` 走系统 `NSURLConnection` + 自研 `eapi` 直连。

### Monorepo 架构与定位

#### 1. 底层公共基座（跨项目复用，改动需全量回归）

| 组件 | 角色 | 当前状态 / 约束 |
| :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | 静态 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2 的现代 TLS/HTTP 网络底座；含 TLS 错误细分、手动重定向、断点续传、流式与 SSE | **冻结基线 `eb85009`**；真机 21 项验收（13 核心 + 8 Weather 接入）；静态库合计 6,985 KB，实际二进制净增约 2 MB；**不得在本轮或无关任务中改动** |
| [templates/project](templates/project/) | iOS 6 Theos 工程脚手架模板（`APPNAME` 占位） | 配合 [scripts/new-project.sh](scripts/new-project.sh) 使用；包含四项编译/打包硬门禁 |
| 根 `scripts/` | 通用工程脚本：`new-project.sh`、`remote_diff.py`、`check_md_links.py`、`check_lnk_scripts.sh` | 跨项目共用；不写死设备地址或凭据 |
| 根 `docs/` | 跨项目方法学与老机型工程手册 | [docs/README.md](docs/README.md) 为索引；核心是 [skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) 与 [LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) |

#### 2. 上层独立应用矩阵

| 项目 | 定位 | 当前版本 / 真机状态 | 对 LegacyNetworkKit 的依赖 | 关键说明 |
| :--- | :--- | :--- | :--- | :--- |
| [PiliPlus-ios6](PiliPlus-ios6/) | **旗舰参考实现**：原生 B 站客户端，点播 MP4 + 只读 HLS 直播双回环代理 | **v1.4.3**（tag `v1.4.3`，iOS 6 图标圆角修复：数据分区安装 + 软链）；正式包 2,406,330 B；双模式 verify 全绿；前版 v1.4.1 9 模式 195 项断言全过、CrashReporter 新增 0 | 静态依赖，冻结 `eb85009` | 媒体链路最复杂、A/B 验证最系统、双模式门禁与自动化真机回归最完备；详见下方「标杆意义与反向沉淀」 |
| [MorningHubIOS6](MorningHubIOS6/) | 多源科技早报闹钟 + 资讯阅读 + 云主机监控 + 床头模式 + 锁屏自动播报 | **v1.2.2**（tag `morninghub-ios6-v1.2.2-sealed`）；正式包 4,062,846 B；229 项断言 0 失败；CrashReporter 零新增 | App 与 `mh_alarmd` 链接 LNK；`mh_sync` 仅 Foundation | 后端地址/密钥由本地 `.mh_secrets` 提供，不入库；4-Tab 原生浅色 UI |
| [lumone-ios6](lumone-ios6/) | 网易云音乐客户端 + 本地回环音频代理 + RTC 音乐闹钟 | **v2.0.0 已封版**；正式包 2,365,096 B；`suite=all` 140/140；主线程切歌 8.13 ms；RSS 50.45/52.03 MB | 静态依赖 | Obsidian Studio 暗夜 UI；与 Kumone 同机共存；`LumoneAlarmHook.dylib` |
| [kumone-ios6](kumone-ios6/) | 独立直连网易云音乐客户端 + 熄屏 RTC 音乐闹钟（Lumone 前身） | **v1.3.1**；正式包 398,702 B；已上真机（历史总览记录全量回归 68/68） | 不依赖 LNK；系统 `NSURLConnection` + `eapi` | 双 `AVPlayer` 待命预载、云盘、三层歌词；`KumoneAlarmHook.dylib`；与 Lumone 共存 |
| [RetroRadio-ios6](RetroRadio-ios6/) | iOS 6 拟物网络收音机：竖屏 4-Tab + 横屏全屏四机壳（蓝光/胆机/博朗/短波） | **v1.1.1**；真机 `suite=all` 84/84、0 崩溃；Release 冷启动 `rss=10.82MB` | 静态 LNK（控制面/媒体回环中继、HLS 改写、静态 TLS） | 原生 `MPVolumeView` 四皮肤音量条、ICY 曲名/封面与广告 ICY 过滤、短波 HLS 速率平滑；详见 [FINAL_ACCEPTANCE_REPORT.md](RetroRadio-ios6/FINAL_ACCEPTANCE_REPORT.md) |
| [WeatherIOS6](WeatherIOS6/) | 原生天气 App（`MyWeather`） | **0.0.1**；正式包 2,162,968 B；已上真机（历史记录 62 项自测） | 静态依赖 | 5 个外部 HTTPS 数据源 + 自动切换（设置页 6 个选项）；`WeatherIOS6/evidence/CODE_REVIEW.md` 仍列 21 项待修（含脚本 scheme 不一致等），本轮未改业务代码 |

> **本地保留但不入库**：`DailyNews/`（半成品）、`yozora/`（第三方开源浏览器，自带独立 `.git`）、`AGENT.md`（本机 Agent 规范）、`kumone-ios6/Kumone-LocalAudioProxy-Feasibility.md`（本地调研）。它们已在 `.gitignore` 中显式排除；不要把它们纳入提交或与正式子项目混改。

#### 3. 依赖关系与目录隔离规则

```text
底层公共基座
  LegacyNetworkKit (eb85009) ──静态链接──┬──> PiliPlus-ios6      (v1.4.3)
  templates/project + scripts/           ├──> MorningHubIOS6    (v1.2.2)
  docs/ (方法学 + 工程手册)               ├──> lumone-ios6       (v2.0.0)
                               ├──> RetroRadio-ios6    (v1.1.1)
                                         └──> WeatherIOS6       (0.0.1)
  kumone-ios6 (v1.3.1) ── 系统 NSURLConnection + eapi（不接 LNK）
```

- **一个项目一个子目录**：根目录只放总 README、总 docs、根 scripts、templates 与仓库级忽略配置；禁止在根目录新建 `main.m`、`Makefile`、`packages/`、`.theos/` 等项目文件。
- **改动隔离**：修某个 App 时，只改该子项目内允许改的文件；不得顺手修改其他子项目的 `Sources/`、`Resources/`、`Makefile`、`scripts/` 或 `templates/`。
- **底座冻结**：`LegacyNetworkKit` 保持 `eb85009`；若确需升级，必须单独立项，并对所有接入 App 重跑 `verify.sh` 与真机回归。
- **构建产物与证据隔离**：`.theos/`、`packages/`、`evidence/`、`*.deb`、`*.ipa`、`*.log` 均不入库；每个项目只保留**最新正式版 `.deb`** 与**核心终版报告/合成图**；旧包与中间缓存按清理清单处理。
- **凭据隔离**：`.mh_secrets`、`PPAccounts.plist`、Cookie/Token 永不读取打印、永不提交；文档中只写占位符（如 `192.168.1.x`、`<root 密码>`）。

#### 4. `PiliPlus-ios6` 的标杆意义与反向沉淀

`PiliPlus-ios6` 是仓库中媒体链路最复杂、性能 A/B 验证最系统、双模式门禁与自动化真机回归最完备的参考实现：

- **媒体链路最复杂**：点播单文件 MP4（Range/206、缓存前缀续流、多候选容灾）与只读直播 HLS（`.m3u8` 实时重写、64 条滑动窗口、`.ts` 零落盘直通）两套本地回环代理共存；48 MB 图片池 + 10 下载 / 3 解码双队列；多账号 `playurl` 缓存隔离。
- **性能 A/B 最系统**：3 轮中位数 A/B、固定测量口径、分段打点、诚实证伪清单；24 MB 视频 RAM LRU + 2 MB 头部预取 + 完整 206 无缝续流（观看 4 s 后切集 −54.1%）；图片冷前 6 张 −27.8%、主线程累计 −84%～−85%；内存警告 RSS −7.0 MB。
- **双模式门禁与真机自动化最完备**：`ENABLE_AUTOTEST=0/1` 物理隔离；`verify.sh` 五项硬门禁 + 14 类 iOS 7+ 禁用符号三路扫描 + 图标 IHDR 像素尺寸 + 版本一致性；v1.4.1 九模式 195 项断言全过、CrashReporter 新增 0；v1.4.3 通过数据分区安装 + 软链修复 iOS 6 图标圆角并完成真机部署。
- **反向沉淀到总项目**：PiliPlus 的实战把三类底座加固固化为跨项目规范——**递归锁 `CURLSH` 只共享 DNS**、**`LNKMediaStream` 完成/取消后清空回调**、**应用日志上限/轮转**；同时沉淀出「控制面 / 点播 / 直播」通道隔离、回环代理 206 铁律、`NSCondition` 去重、双模式门禁、SpringBoard 图标缓存失效等可直接惠及全部新老 App 的范式。系统化整理见 [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)。
- **边界**：直播严格只读（无弹幕/聊天/礼物/写交互）；`DSH_FULL_REVIEW` 中的 P1-04（合并双代理）与 P1-05（拆详情页巨类）按红线保留为后续技术债。

### 环境要求

构建环境基于 **Windows + WSL2 (`Ubuntu-26.04-LTS`)**：

- Theos（`/root/theos`）、`iPhoneOS6.1.sdk`、`clang 11.1.0`（L1ghtmann/llvm-project）
- `otool`、`ldid`、`dm.pl`，以及 `sshpass dpkg-deb fakeroot xmllint curl git unzip zip make`
- 一台已越狱、安装 OpenSSH 的 iPhone 4s（iOS 6.1.3）

> **LegacyNetworkKit 的依赖库需在 WSL 原生 ext4 编译**（`~/lnk-build`），不要放 `/mnt/d` —— DrvFS 的 0777 权限会让 OpenSSL 的打包流程失败。只把 `.a` 和头文件拷回工作区。详见 [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md)。

从零搭建工具链与真机测试方法的权威步骤见 [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)（876 行 / 11 节）。

### 快速开始

#### 1. 新增项目

```bash
bash scripts/new-project.sh MyApp com.you.myapp
```

脚手架会在 `MyApp/` 下生成 `Makefile`、`control`、`main.m`、`AppDelegate`、`RootViewController`、`Resources`、`scripts` 等完整骨架。项目名须为纯 ASCII 字母数字，并将成为 `.app` 目录名与可执行文件名。

#### 2. 构建与门禁验证

每个工程的 `Makefile` 均强制开启以下 4 条 iOS 6 编译与打包门禁（缺一不可）：

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S                 # SHA-1 代码签名，否则内核 Killed: 9
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip        # iOS 6 Cydia dpkg 仅支持 gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh  # 适配 WSL DrvFS 0777 权限
```

```bash
cd WeatherIOS6   # 或 cd kumone-ios6 / PiliPlus-ios6
bash scripts/build.sh
bash scripts/verify.sh
```

`verify.sh` 需确认五项硬门禁全绿：`ARM V7 EXECUTE PIE`、`LC_VERSION_MIN_IPHONEOS 6.0 / sdk 6.1`、`Hash choices=sha1`、禁用 iOS 7+ 符号全 `0`、`.deb` 为 `gzip` 压缩。PiliPlus-ios6 另扩展了 14 类禁用符号三路扫描、图标 IHDR 像素尺寸（57/114/29/58）、版本号一致性等门禁。**始终以从 `.deb` 解包出的二进制为准**，`.theos/obj/` 里的中间二进制未签名。

PiliPlus 双模式示例：

```bash
cd PiliPlus-ios6
ENABLE_AUTOTEST=0 bash scripts/build.sh && bash scripts/verify.sh   # 正式版
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh   # 自测版
```

#### 3. 部署到真机

```bash
export DEVICE_IP=192.168.1.x   # 替换为设备局域网 IP
export DEVICE_PW=<root密码>      # 替换为设备 root 密码
bash scripts/dev.sh            # WeatherIOS6: 增量热替换可执行文件
# 或使用完整 .deb 部署：
bash scripts/deploy.sh         # 各项目脚本；PiliPlus 会额外清图标缓存并 sbreload
```

说明：
- iOS 6 OpenSSH 需指定 `-o KexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 -o HostKeyAlgorithms=+ssh-rsa` 与 `ConnectTimeout=25`，且 `scp` 必须带 `-O`（传统协议）；
- `uiopen` 需在设备**亮屏解锁**状态下触发；
- 修改 `Info.plist`、图标、新增资源或安装/更新 `KumoneAlarmHook.dylib` / `LumoneAlarmHook.dylib` 后，必须走完整 `.deb` 安装并执行 `su mobile -c /usr/bin/uicache`（插件首次装入需 Respring 一次）；
- 仅改图标 PNG 可能被 SpringBoard 位图缓存命中旧图：需改变 plist 缓存身份并删除 `com.apple.IconsCache/<bundle>*` → `uicache` → `sbreload`（PiliPlus v1.4.1 验证缓存失效，v1.4.3 修正圆角遮罩）。

#### 4. 真机自测机制

iOS 6.1.3 真机无法运行 XCUITest / instruments，项目采用「App 内置测试跑者」模式：

1. **触发器**：冷启动读取 `/var/mobile/<app>_autotest.trigger`（或特定 URL Scheme）；
2. **断言**：记录 `PASS` / `FAIL`，汇总 `summary: checks=N failures=0` 与 `autotest: DONE`；
3. **宿主驱动**：通过 `scripts/autotest.sh` 下发 trigger、拉起 App、轮询日志回传校验，并比对 `CrashReporter` 前后差量（必须为 0）。

> 说明：正式版必须剥离测试代码（如 PiliPlus `ENABLE_AUTOTEST=0` → `PPAutotestRunner=0`、`trigger=0`；kumone 默认 `ENABLE_AUTOTEST=0`）；只有传 `ENABLE_AUTOTEST=1` 时才编入自测套件。自测临时日志与 `.deb` 均为 gitignored 产物；各项目明确入库的终版证据保留在仓库内（如 RetroRadio-ios6 的 `evidence/Landscape/` 终版报告与截图）。

### 文档与组件说明

- [docs/README.md](docs/README.md) — 总项目文档索引与阅读顺序
- [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) — 工具链搭建、iOS 6 ABI/UI 限制与真机自动化自测方法学
- [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) — 从 PiliPlus-ios6 复盘的六模块老机型工程手册（网络/代理/性能/UI/门禁/迁移）
- [docs/UI_POLISH_ACCEPTANCE.md](docs/UI_POLISH_ACCEPTANCE.md) — MorningHubIOS6 v1.2–v1.2.2 UI 原生化打磨验收与封版记录
- [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) — 现代 HTTPS 库的接口、TLS 校验策略与依赖构建的四个坑
- [LegacyNetworkKit/REPORT.md](LegacyNetworkKit/REPORT.md) — P0–P4 实施报告：体积数据、真机 13+8 项验收、已知局限
- [PiliPlus-ios6/README.md](PiliPlus-ios6/README.md) — v1.4.3 功能、图标修复、实测数据与构建/自测命令
- [PiliPlus-ios6/HANDOFF.md](PiliPlus-ios6/HANDOFF.md) — 最终接手快照、技术债与红线
- [PiliPlus-ios6/docs/ARCHITECTURE.md](PiliPlus-ios6/docs/ARCHITECTURE.md) — 目录职责、点播/直播回环代理、缓存与播放器约束
- [PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md](PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md) — 版本演进、3 轮 A/B 与清理统计
- [PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md](PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md) — 门禁与防回归踩坑库
- [PiliPlus-ios6/docs/DEV_AND_TESTING.md](PiliPlus-ios6/docs/DEV_AND_TESTING.md) — 构建、部署、自测模式与排查
- [PiliPlus-ios6/docs/FEATURE_SCOPE.md](PiliPlus-ios6/docs/FEATURE_SCOPE.md) — 产品边界、UI 规范与永久裁剪
- [MorningHubIOS6/README.md](MorningHubIOS6/README.md) — 4-Tab 架构、锁屏播报、构建/门禁与 v1.2.2 封版
- [lumone-ios6/README.md](lumone-ios6/README.md) — 音频回环代理架构、硬门禁实测值、图标管线、构建与部署
- [kumone-ios6/README.md](kumone-ios6/README.md) — 直连 eapi、双 `AVPlayer` 预载与 RTC 音乐闹钟
- [WeatherIOS6/README.md](WeatherIOS6/README.md) — 六数据源对照表、`net:<idx>` 自测模式、NSURLConnection 迁移要点
- [RetroRadio-ios6/README.md](RetroRadio-ios6/README.md) — 拟物收音机 v1.1.1 功能、横屏四机壳、构建/自测命令与已知边界
- [RetroRadio-ios6/FINAL_ACCEPTANCE_REPORT.md](RetroRadio-ios6/FINAL_ACCEPTANCE_REPORT.md) — v1.1.1 最终验收（84/84、横屏闪退根治、音量旋钮居中、Release 封版）
- [RetroRadio-ios6/CHANGELOG.md](RetroRadio-ios6/CHANGELOG.md) — v1.0.0 → v1.1.1 版本记录
- **第三方组件**：天气图标 [meteocons](https://github.com/basmilius/meteocons)（Bas Milius，MIT）仅用于本地预览缓存目录 `WeatherIOS6/evidence/`（已被 `.gitignore` 排除，不随源码仓库分发）；LegacyNetworkKit 内含 OpenSSL(Apache-2.0) / curl(MIT 类) / zlib / Mozilla CA bundle(MPL-2.0)，详见其 `THIRD_PARTY_NOTICES.txt`；其余代码均为原创。
- **开源许可**：待定 —— 具体开源许可证由维护者后续确定。

### 仓库目录结构

```text
.
├── README.md                       ← 本文件（中英双语 + Agent 指南）
├── docs/                           ← 总项目文档索引、方法学、工程手册、验收报告与展示截图
├── scripts/                        ← 通用脚本（脚手架、远端差异、链接检查）
├── templates/project/              ← 新 iOS 6 App 的 Theos 模板骨架
├── LegacyNetworkKit/               ← 现代 HTTPS 网络底座（冻结 eb85009）
│   ├── README.md / REPORT.md       ← 接口、TLS 策略、P0–P4 验收与已知局限
│   ├── include/ src/               ← 公开头文件与实现
│   ├── prebuilt/                   ← OpenSSL + curl + zlib 静态库与头文件
│   ├── resources/ca-bundle.crt     ← 根证书（运行时资源）
│   └── LegacyNetworkKit.mk         ← 一键接入片段
├── PiliPlus-ios6/                  ← 旗舰参考实现：B 站点播 + 只读直播（v1.4.3）
│   ├── README.md / HANDOFF.md      ← 版本状态、实测数据、接手快照
│   ├── docs/                       ← ARCHITECTURE / FEATURE_SCOPE / LESSONS / BENCHMARKS / DEV_AND_TESTING
│   ├── Sources/                    ← App / Core / API / Media / Image / UI / Debug（按 ENABLE_AUTOTEST 隔离）
│   └── scripts/                    ← build / verify / deploy / autotest / make_assets.py
├── MorningHubIOS6/                 ← 科技早报闹钟 + 资讯 + 监控 + 床头模式（v1.2.2）
│   ├── README.md                   ← 架构、锁屏播报、门禁与封版
│   ├── src/ cli/                   ← App 源码与 mh_sync / mh_alarmd
│   └── scripts/                    ← build / verify / install / autotest
├── lumone-ios6/                    ← 网易云音乐客户端 + RTC 闹钟（v2.0.0 封版）
│   ├── README.md                   ← 架构、硬门禁、图标管线、构建与部署
│   ├── Sources/ tweak/ scripts/    ← App / 音频代理 / SpringBoard 插件 / 脚本
│   └── packages/ (gitignored)      ← 最新正式包
├── kumone-ios6/                    ← 独立直连网易云客户端 + RTC 闹钟（v1.3.1）
│   ├── README.md                   ← 直连 eapi、双播放器预载、构建与部署
│   ├── Sources/ tweak/ scripts/    ← App / SpringBoard 插件 / 脚本
│   └── packages/ (gitignored)      ← 最新正式包
├── RetroRadio-ios6/                ← iOS 6 拟物网络收音机（v1.1.1）
│   ├── README.md / CHANGELOG.md    ← 功能概览、构建自测与版本记录
│   ├── FINAL_ACCEPTANCE_REPORT.md  ← v1.1.1 最终验收报告
│   ├── src/ scripts/ Resources/    ← 源码、构建/验证/部署脚本与资源
│   ├── evidence/                   ← 入库的终版真机证据（Landscape/v1.1.1_REPORT.md 等）
│   └── packages/ (gitignored)      ← 最新正式包
├── WeatherIOS6/                    ← 原生天气 App（MyWeather，0.0.1）
│   └── README.md                   ← 数据源表、自测模式、迁移要点
└── .gitignore                      ← 忽略构建缓存、安装包、本地日志与本地凭据
```

### 仓库状态

- 远程：`https://github.com/echo-125/iOS6-Revival.git`（`origin/main`）
- `main` 与 `origin/main` 同步；最新应用发布标签为 `v1.4.3`（PiliPlus-ios6 图标圆角修复）；`RetroRadio-ios6` 已封版 **v1.1.1**（未打 tag）。
- 查看本地与远端差异：`python scripts/remote_diff.py`。
- 本地保留但不入库：`AGENT.md`、`DailyNews/`、`yozora/`、`Flashlight/`、`kumone-ios6/Kumone-LocalAudioProxy-Feasibility.md`、各项目 `.mh_secrets`、`packages/`、`.theos/`、`evidence/`。

---

<a id="en"></a>

## English

This repository is an **iOS 6 Revival monorepo**: a shared modern-TLS network foundation, a reusable Theos scaffold, cross-project engineering documentation, and an isolated matrix of native applications. It currently hosts **six device-verified native apps** (`PiliPlus-ios6`, `MorningHubIOS6`, `lumone-ios6`, `kumone-ios6`, `RetroRadio-ios6`, `WeatherIOS6`), plus `LegacyNetworkKit` and `templates/project`.

> No Swift, SwiftUI, Flutter, or React Native runtime exists on iOS 6; everything here is written in Objective-C / C / C++.
> The device ships OpenSSL `0.9.8zg` (no TLS 1.2), so modern strict HTTPS endpoints fail handshake on the system stack. [LegacyNetworkKit](LegacyNetworkKit/) solves this by statically linking OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2. `PiliPlus-ios6`, `MorningHubIOS6`, `lumone-ios6`, `RetroRadio-ios6`, and `WeatherIOS6` link LNK; `kumone-ios6` uses the system `NSURLConnection` + its own `eapi` client.

### Architecture at a Glance

- **Shared base layer**: `LegacyNetworkKit` (frozen at `eb85009`), `templates/project`, root `scripts/`, and root `docs/`.
- **Application matrix**: `PiliPlus-ios6` (v1.4.3, flagship media reference), `MorningHubIOS6` (v1.2.2), `lumone-ios6` (v2.0.0 sealed), `kumone-ios6` (v1.3.1), `RetroRadio-ios6` (v1.1.1, skeuomorphic radio), `WeatherIOS6` (0.0.1).
- **Isolation**: one app per subdirectory; do not modify `LegacyNetworkKit` or other subprojects while working on one app; never read/print/commit `.mh_secrets`, account plists, cookies, or tokens.

### Projects

| Project | Role | Status | LegacyNetworkKit |
| :--- | :--- | :--- | :--- |
| [LegacyNetworkKit](LegacyNetworkKit/) | Modern TLS/HTTP static library (OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2) | Frozen `eb85009`; 21 device checks (13 core + 8 Weather integration) | — |
| [PiliPlus-ios6](PiliPlus-ios6/) | Native Bilibili client: VOD MP4 + read-only HLS live via loopback proxies | **v1.4.3** (tag `v1.4.3`, iOS 6 icon mask fix via LegacyApps install + symlink); dual-mode verify green; v1.4.1 baseline 9 modes / 195 assertions pass | Static, frozen `eb85009` |
| [MorningHubIOS6](MorningHubIOS6/) | Multi-source tech briefing alarm + news reader + host monitor + bedside mode | **v1.2.2**; 229 assertions / 0 failures | App + `mh_alarmd` link LNK |
| [lumone-ios6](lumone-ios6/) | NetEase Cloud Music client + loopback audio proxy + RTC alarm | **v2.0.0 sealed**; `suite=all` 140/140; 8.13 ms track switch | Static |
| [kumone-ios6](kumone-ios6/) | Standalone direct-connect NetEase client + alarm tweak | **v1.3.1**; device-verified | No (system NSURLConnection + eapi) |
| [WeatherIOS6](WeatherIOS6/) | Native weather app (`MyWeather`) | 0.0.1; device-verified (historical 62 checks); open review items in local `evidence/CODE_REVIEW.md` | Static |
| [RetroRadio-ios6](RetroRadio-ios6/) | Native skeuomorphic internet radio: 4-tab portrait UI + full-screen 4-skin landscape receiver | **v1.1.1**; `suite=all` 84/84; 0 crashes; release cold start `rss=10.82 MB` | Static (loopback relay + HLS rewrite) |
| [templates/project](templates/project/) | Theos iOS 6 project scaffold | Template | Optional |

### Docs & Quick Start

- [docs/README.md](docs/README.md) — documentation index and reading order.
- [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) — toolchain setup, iOS 6 API/UI constraints, on-device testing methodology.
- [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) — six-module legacy-client engineering playbook distilled from PiliPlus-ios6.
- [docs/UI_POLISH_ACCEPTANCE.md](docs/UI_POLISH_ACCEPTANCE.md) — MorningHubIOS6 v1.2–v1.2.2 UI acceptance and release seal.
- [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) · [REPORT.md](LegacyNetworkKit/REPORT.md) — API, TLS policy, build pitfalls, and device acceptance.
- [PiliPlus-ios6/README.md](PiliPlus-ios6/README.md) · [HANDOFF.md](PiliPlus-ios6/HANDOFF.md) · [docs/](PiliPlus-ios6/docs/) — flagship architecture, benchmarks, guardrails, testing, and handoff.
- [MorningHubIOS6/README.md](MorningHubIOS6/README.md) · [lumone-ios6/README.md](lumone-ios6/README.md) · [kumone-ios6/README.md](kumone-ios6/README.md) · [WeatherIOS6/README.md](WeatherIOS6/README.md).
- [RetroRadio-ios6/README.md](RetroRadio-ios6/README.md) · [FINAL_ACCEPTANCE_REPORT.md](RetroRadio-ios6/FINAL_ACCEPTANCE_REPORT.md) · [CHANGELOG.md](RetroRadio-ios6/CHANGELOG.md).

Build environment: Windows + WSL2 (`Ubuntu-26.04-LTS`), Theos, `iPhoneOS6.1.sdk`, `clang 11.1.0`, and a jailbroken iPhone 4s (`iOS 6.1.3`) with OpenSSH. Every project enforces the same four iOS 6 build gates (`TARGET := iphone:clang:6.1:6.0`, `ARCHS := armv7`, `-Hsha1 -S`, gzip `.deb` + `deb_pack.sh`). Verify the binary extracted from the `.deb`, never the unsigned `.theos/obj/` copy.

### Repository Layout

See the Chinese section above for the full tree; top-level entries are `docs/`, `scripts/`, `templates/`, `LegacyNetworkKit/`, the six app projects, and `.gitignore`. Local-only, untracked items include `AGENT.md`, `DailyNews/`, `yozora/`, `Flashlight/`, `.mh_secrets`, `.theos/`, `packages/`, and `evidence/`.

### Repository Status

- Remote: `https://github.com/echo-125/iOS6-Revival.git` (`origin/main`).
- `main` is synchronized with `origin/main`; the latest app release tag is `v1.4.3` (PiliPlus-ios6 icon mask fix).
- `RetroRadio-ios6` is sealed at **v1.1.1** (no tag yet).
- Use `python scripts/remote_diff.py` to inspect local vs. remote differences.
---

<a id="agent-guide"></a>

## 🤖 给 AI Agent 与复刻者的快速接手指南（Agent Onboarding & Legacy Porting Guide）

> 目标：让一个全新窗口的 AI Agent 或人类开发者在 **3 分钟内** 读懂仓库、避开老坑、直接开始干活。先读本节，再按「Read-First Protocol」进入具体项目。

### 1. 30 秒仓库地图与隔离边界

```text
D:\workspace\agent\ios6\  （WSL2: /mnt/d/workspace/agent/ios6）
│
├── 底层公共基座（改动需全量回归）
│   ├── LegacyNetworkKit/     现代 TLS/HTTP 静态库；冻结基线 eb85009
│   ├── templates/project/    Theos iOS 6 脚手架模板
│   ├── scripts/              new-project.sh / remote_diff.py / check_md_links.py / check_lnk_scripts.sh
│   └── docs/                 skill-ios6-jailbreak-app.md / LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md / 索引
│
├── 上层独立应用矩阵（一项目一目录，互不越界）
│   ├── PiliPlus-ios6/        v1.4.3  旗舰参考实现：点播 MP4 + 只读 HLS 直播（LNK eb85009）
│   ├── MorningHubIOS6/       v1.2.2  早报闹钟 + 资讯 + 监控 + 床头（LNK）
│   ├── lumone-ios6/          v2.0.0  网易云 + 回环音频代理 + RTC 闹钟（LNK）
│   ├── kumone-ios6/          v1.3.1  直连网易云 + 双播放器 + RTC 闹钟（不接 LNK）
│   └── WeatherIOS6/          0.0.1   天气 App（LNK）
│
├── 本地保留但不入库（不要提交/不要混改）
│   ├── AGENT.md             本机 Agent 规范（gitignored）
│   ├── DailyNews/           半成品（gitignored）
│   ├── yozora/              第三方项目，自带独立 .git（gitignored）
│   └── **/.mh_secrets       设备/后端凭据（严禁读取打印或提交）
│
└── gitignored 产物与证据：.theos/、packages/、evidence/、*.deb、*.ipa、*.log
```

**隔离边界（硬规则）**：

| 你想做的事 | 允许改哪里 | 严禁做什么 |
| :--- | :--- | :--- |
| 修 PiliPlus 的某个问题 | 仅 `PiliPlus-ios6/` 内对应文件 | 改 `LegacyNetworkKit/`、其他子项目、根 `docs/`/`scripts/`/`templates/` |
| 改底层网络/模板/通用规范 | `LegacyNetworkKit/` / `templates/` / 根 `docs/` / 根 `scripts/`（需明确任务授权） | 未经全量回归升级 `LegacyNetworkKit`（冻结 `eb85009`） |
| 清理仓库 | 仅 gitignored 的构建中间目录、旧 `.deb`/`autotest.deb`、临时日志、空临时目录 | 删任何 Git 跟踪文件；删各项目**最新正式 `.deb`**；删终版证据/报告；删 `.mh_secrets`；删 `layout/Library/` 等应用资源 |
| 文档/经验沉淀 | 根 `README.md`、根 `docs/`、`.gitignore` 最小补充 | 写真实 Cookie/Token/密码/SSH 凭据/账号隐私；把 gitignored 证据写成会失效的相对链接 |
| 真机/提交 | 本地 `main` 提交（按任务授权） | `git push`、关机、无授权 SSH 真机、读取账号文件内容、编译部署（除非任务明确要求） |

### 2. Agent 标准开工清单（Read-First Protocol）

接手任何任务，按顺序执行：

1. **只读盘点（动手前）**
   ```bash
   git status --short
   git branch -a
   git worktree list
   git log --oneline -n 15
   ```
   确认当前分支/基线、工作区是否干净、有无孤立 worktree；统计目标目录与 `.theos/`、`packages/` 占用。
2. **读总入口**
   - 本 `README.md`（仓库地图 + 本节）；
   - [docs/README.md](docs/README.md)（文档索引）；
   - [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)（工具链、iOS 6 API 账本、真机自测）；
   - [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)（网络/代理/性能/UI/门禁/迁移六模块）。
3. **读目标子项目**
   - 先读 `README.md` 与 `HANDOFF.md`（PiliPlus 有完整交接快照）；
   - 再读该项目的 `docs/`、`control`、`Makefile`、`scripts/verify.sh`；
   - 涉及媒体/网络时读 `PiliPlus-ios6/docs/{ARCHITECTURE,BENCHMARKS_AND_RELEASE,LESSONS_AND_GUARDRAILS,DEV_AND_TESTING,FEATURE_SCOPE}.md` 与 `LegacyNetworkKit/README.md`、`REPORT.md`。
4. **确认真机与数据边界**
   - 设备地址/密码只从环境变量 `DEVICE_IP` / `DEVICE_PW` 读取；文档只写占位符。
   - 不读取/打印 `.mh_secrets`、`PPAccounts.plist`、Cookie/Token；只核对账号文件元数据/哈希（如任务要求）。
   - 无明确授权不 SSH、不编译部署、不 push、不关机。
5. **先基线、后改动**
   - 性能/内存问题先在旧代码上跑同一套测量（3 轮中位数）；
   - 一次只改一个变量；保留 A/B 开关；无收益就回退并删死代码。
6. **收尾验证**
   - 跑对应 `verify.sh` / 自测模式（若任务允许）；核对 CrashReporter 差量 0；
   - 检查相对链接、凭据扫描、`git diff --stat` 确认未越界改业务代码；
   - 清理可再生缓存但保留最新正式 `.deb` 与终版证据；本地提交，不 push。

### 3. 老机型开发 8 条铁律（速查卡）

1. **硬件预算先于功能**：目标机 512 MB / A5 双核 / 320×480 pt；纯 Frame + 固定行高 + 预渲染位图，滚动区零 `layer.cornerRadius + masksToBounds`、零阴影/模糊；头像后台预裁剪；图标/胶囊 4× 超采样 PNG。
2. **现代 TLS 必须自带**：静态 OpenSSL + libcurl（或平台等价物）+ 随包 CA bundle；TLS 校验永不开后门；`Accept-Encoding: gzip` 禁 `br`；`CURLSH` 用递归锁且只共享 DNS；不跨 `SSL_CTX` 复用 `SSL_SESSION`。
3. **网络通道隔离**：`LNKClient` 一条实例一条网络线程；控制面（API/图片）、点播媒体、直播媒体分开；直播 playlist 绝不能排在封面/大分片后面（A/B 中位数 9,910→7,214 ms，−27.2%）。
4. **媒体只让播放器看见 `127.0.0.1`**：回环代理接管 TLS/Header/Range/容灾/缓存；**206 永不截断**；416/204/HEAD 必须 `Content-Length: 0`；`TCP_NODELAY=1`；回环用 `Connection: close`（Keep-Alive 实测切集恶化到 6.39 s）；失败换线 `resetPlayerInstance` 防 `-11819`；全进程单 `AVPlayer`；直播 seed 一次性 + `MEDIA-SEQUENCE` 单调；先跑协议探针再写 UI。
5. **内存必须有硬安全阀**：有界队列（1–2 MB 在途上限）、48 MB 图片池（按真实位图字节记账）、24 MB 视频 RAM LRU、POSIX fd 引用计数、`SO_NOSIGPIPE`、工作线程 256 KB 栈、`NSRunLoopCommonModes` 看门狗；全站 `didReceiveMemoryWarning` 立即清空缓存并 `malloc_zone_pressure_relief`。
6. **先基线、先探针、再优化**：3 轮中位数 A/B；分段打点；诚实记录未提升项与离群值；已证伪项（共享 X509_STORE、HTTP/2、Host 归一、回环 Keep-Alive、全局 4/6 限流、4 MB/起播前预取、mapped I/O、ShouldCache 直接解码、首片 `.ts` 预取）不得重走。
7. **双模式构建 + 真机门禁**：`ENABLE_AUTOTEST=0/1` 物理隔离，正式包 `PPAutotestRunner=0`、`trigger=0`、无 `-ISources/Debug`；`verify.sh` 五项硬门禁（ARMv7 PIE / 6.0+6.1 / SHA-1 / 14 类禁用符号三路扫描 / gzip）+ 图标 IHDR 像素与版本一致性；**只验 `.deb` 内二进制**；真机 runner 断言 + CrashReporter 差量 0。
8. **诚实汇报 + 零凭据泄露**：不编造数字，过程记录与归档日志分开标注；文档只写占位符；不读/写/提交 `.mh_secrets`、账号文件、Cookie/Token；未经明确授权不 `git push`、不关机。

### 4. 在其他老机型上做类似项目的起手式（Porting Recipe）

> 完整原理、实测数据与证伪清单见 [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md)；iOS 6 工具链细节见 [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md)。

#### 阶段 0 · 交叉编译与 TLS 底座（先证明「能连现代 HTTPS」）

- 搭好交叉工具链、SDK、签名、打包四件套；写最小 `verify.sh`，对 `.deb` 内二进制验架构/最低系统/SHA-1/禁用符号/gzip。
- 接入静态现代 TLS（参考 [LegacyNetworkKit](LegacyNetworkKit/) 与 [LegacyNetworkKit.mk](LegacyNetworkKit/LegacyNetworkKit.mk)）；CA bundle 随包；写一个最小 HTTPS GET + 证书拒绝（自签/过期）冒烟。
- 按平台建立「控制面 / 媒体面 / 直播面」网络通道；带 A/B 开关与回退路径。
- **完成标准**：真机冷启动能稳定访问现代 HTTPS；证书校验失败能正确分类；100 次请求无内存增长。

#### 阶段 1 · 最小只读探针与代理验证（先证明「媒体协议能跑」）

- 先写只读探针（不要先写 UI）：拉 10 个真实样本，确认容器、编码、分片结构、鉴权头、CDN 行为；记录结论后再定技术路线。
- 实现最小回环 HTTP 代理：`127.0.0.1` 随机端口；完整 206 不截断；416/204/HEAD `Content-Length: 0`；`TCP_NODELAY=1`；`SO_NOSIGPIPE`；fd 引用计数；`Connection: close`。
- 点播：验证 206 续流、容灾 reset、单播放器、iOS 6 `AVPlayerItemTrack.assetTrack` 与无 `volume/muted`。
- 直播：验证 `.m3u8` 实时重写 + 64 条滑动窗口 + `.ts` 零落盘；seed 一次性 + 单播放器 + `MEDIA-SEQUENCE` 单调；多 CDN 3 s 快切 + 12 s 宽限。
- **完成标准**：60 s 稳态 `stalls=0`、退出连接归零、VOD 缓存零增长、无回声/串台。

#### 阶段 2 · 极简原生 UI + 自动化门禁（先证明「能装、能点、能回归」）

- 纯 Frame + 固定行高；预渲染 PNG（4× 超采样）；零离屏；`UILabel` 显式 `clearColor`；无顶栏 y=0；cell 复用重绑闭包；TabBar `contentInset.bottom=49`。
- 建立 `ENABLE_AUTOTEST=0/1` 双模式与 `verify.sh` 扩展门禁（图标 IHDR、版本一致、静态 LNK、资源齐全）。
- 写 App 内置 runner + 宿主 trigger 脚本；每模式输出 `summary: checks=N failures=0`、`autotest: DONE`；CrashReporter 前后差量 0。
- 若改图标：改 plist 缓存身份 + 清系统图标缓存 + `uicache` + `sbreload`（iOS 6 见 playbook §4.3；其他平台清对应 launcher 缓存）。
- **完成标准**：正式包无测试符号；门禁全绿；真机点击/滚动/切页无白块/错位/点错；截图与日志可复现。

#### 阶段 3 · 实测驱动的性能与内存收口（先证明「真的更快且不崩」）

- 在旧提交上跑 3 轮中位数基线（同一 perf 驱动、同一网络条件口径），再逐项优化。
- 图片：Retina 尺寸 + 75q、后台 ImageIO 位图展开、48 MB 池、10 下载/3 解码双队列、`NSCondition` 去重、磁盘淘汰节流。
- 视频：列表透传 id、并行取流、600 s 账号隔离缓存、24 MB RAM LRU、2 MB 头部预取 + 完整 206 续流、Ready 后预测下一集。
- 内存：内存警告全站清零 + `malloc_zone_pressure_relief`；有界在途队列；fd/栈/信号安全阀。
- 收尾：回退无收益实验并删死代码；保留最新正式 `.deb`、终版报告/合成图、双模式 `verify` 日志；清理中间缓存；本地提交、不 push。
- **完成标准**：3 轮中位数有明确收益或如实记录无提升；峰值 RSS/主线程等待在预算内；CrashReporter 新增 0；报告含失败与离群值。

### 5. 快速链接

- [docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md](docs/LEGACY_CLIENT_ENGINEERING_PLAYBOOK.md) — 六模块工程手册与实测数据
- [docs/skill-ios6-jailbreak-app.md](docs/skill-ios6-jailbreak-app.md) — 从零工具链与 iOS 6 方法学
- [PiliPlus-ios6/README.md](PiliPlus-ios6/README.md) · [HANDOFF.md](PiliPlus-ios6/HANDOFF.md) · [docs/](PiliPlus-ios6/docs/)
- [LegacyNetworkKit/README.md](LegacyNetworkKit/README.md) · [REPORT.md](LegacyNetworkKit/REPORT.md)
- [templates/project/](templates/project/) · [scripts/new-project.sh](scripts/new-project.sh) · [scripts/remote_diff.py](scripts/remote_diff.py) · [scripts/check_md_links.py](scripts/check_md_links.py)