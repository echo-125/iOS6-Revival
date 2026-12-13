# KumoneIOS6 (`v1.3.1`)

面向 **已越狱 iPhone 4s（iOS 6.1.3 / `armv7`）** 的独立直连网易云音乐原生客户端，基于 Objective-C + C + Theos 从零编写，内置极简 SpringBoard 唤醒插件（`KumoneAlarmHook.dylib`）支持**熄屏 RTC 音乐闹钟**。

> 无任何电脑端代理依赖，无 Swift / Auto Layout / iOS 7+ API。

---

## 核心特性

- **端上直连网易云接口**：内置 AES-128-ECB `eapi` 加解密（`KMDirectCrypto`）与 `NSURLConnection` 网络栈，自带 ISO/IEC 18004 纯 C 二维码生成与扫码登录（`KMQRCodeGenerator` + `KMQRLoginVC`），会话落盘于 `/var/mobile/Library/Application Support/kumone_session.json`（权限 `0600`），支持 `301` 登录态过期识别与设置页标红重新扫码引导。
- **零卡顿双 `AVPlayer` 待命预加载**：
  - `KMPlayerManager` 将 `MPNowPlayingInfoCenter` 写入、`KMDiagnostics` 日志与 `last_queue.json` 队列持久化全部离主线程执行，主线程切歌耗时 `< 12 ms`；
  - 播放当前曲目时在后台预热下一首播放链接并预先缓冲 `AVPlayerItem` + 400×400 封面 + 歌词，切下一首 `ReadyToPlay` 仅约 `227 ms`；
  - 统一经串行 `teardownQueue` 清理旧播放项与挂载新项，含来电中断播放态守卫、后台暂停释放预载连接、以及重复点击当前曲目保护。
- **纯正 iOS 6 原生界面与性能守卫**：
  - 纯 Frame + `autoresizingMask`（320×480 pt），列表固定行高（`52pt` 曲目行 / `50pt` 队列行 / `40pt`/`56pt` 智能歌词行），全控件 `opaque = YES`，零离屏圆角/阴影计算；
  - 首页 `174pt` 3×2 矢量宫格徽章（48×48 pt @1x/@2x 预烘焙渐变圆角图标 + 动态日历日期叠加）、浅银质感 `46pt` `KMMiniPlayerBar`、`24×24 pt @2x` Alpha 遮罩 Tab 图标；
  - 缩略图（8 MB / 240 张）与大图（6 张 LRU）独立内存缓存，纯 CoreGraphics `scale=1.0` 解码，运行 RSS 控制在 ~`30–33 MB`（上限 `55 MB`）。
- **曲库、云盘、歌词与本地音乐**：
  - 首页捷径：**每日推荐**、**私人 FM**、**心动模式**、**个人云盘**（`100/页` 增量分页 + 磁盘秒开缓存）、**雷达歌单**、**本地音乐**（手动扫描并缓存）；
  - 三层本地歌词解析：外挂 `.lrc`（支持 UTF-8 / GB18030）→ 内嵌标签 → 在线搜索匹配 + 磁盘缓存；支持逐字/译文歌词切换与双模睡眠定时（倒计时 / 播完本曲停止）；
  - 仅使用标准（`128k`）与极速（`64k`–`128k`）在线流媒体，音频零磁盘缓存；设置页提供「清理本地磁盘缓存」（完整保留登录凭证）。
- **RTC 音乐闹钟（熄屏自动唤醒每日推荐）**：
  - 单 `.deb` 内置 `KumoneAlarmHook.dylib`（仅注入 `com.apple.springboard`），截获 Kumone 本地闹钟通知后在主队列亮屏/无密码解锁并拉起 `kumone://alarm`；
  - 自动取消夜间残留睡眠定时，启动 4 次 / 12 秒 Wi-Fi 唤醒重试拉取「每日推荐」，断网则异步降级本地音乐或循环播放内置 24 秒 `alarm_fallback.caf` 唤醒铃声。

---

## 目录结构

```text
kumone-ios6/
├── Makefile                        # 主构建配置（iPhoneOS6.1.sdk / armv7 / SHA-1 / ENABLE_AUTOTEST）
├── control                         # Debian 包元数据（com.kumone.ios6 v1.3.1）
├── Sources/
│   ├── main.m / KMAppDelegate.m    # 应用入口、URL Scheme（kumone://）与闹钟/自测路由
│   ├── Models/                     # KMTrack / KMPlaylist / KMArtist / KMAlbum / KMLyricLine
│   ├── Core/                       # 加密、直连 API、登录态、音频引擎、闹钟、图片/歌词/本地扫库
│   ├── UI/                         # 纯代码 UIKit 控制器与自定义视图（含 KMAlarmSettingsVC）
│   └── Debug/                      # KMM3Autotest（默认关闭，仅 ENABLE_AUTOTEST=1 编译）
├── tweak/
│   ├── Makefile                    # KumoneAlarmHook.dylib 子模块构建
│   ├── KumoneAlarmHook.m           # SpringBoard 本地闹钟通知拦截与主队列唤醒
│   └── KumoneAlarmHook.plist       # MobileSubstrate 过滤器（仅 com.apple.springboard）
├── Resources/                      # Info.plist、App 图标、48pt 3×2 宫格图标、alarm_fallback.caf
├── layout/DEBIAN/                  # postinst（uicache）与 postrm（卸载清理运行日志）
└── scripts/
    ├── build.sh                    # 编译 tweak + 主程序并产出 .deb 与 .ipa
    ├── verify.sh                   # 架构/SDK/SHA-1/禁用 API/UI 红线/测试符号剥离门禁检查
    ├── deb_pack.sh                 # WSL DrvFS 权限规范化 + dm.pl gzip 打包
    ├── deploy.sh                   # 通过 SSH 安装 .deb 到真机
    ├── autotest.sh                 # 真机自测触发器驱动（需 ENABLE_AUTOTEST=1 构建）
    └── render_grid_badges.py       # 3×2 Phosphor 渐变矢量宫格图标生成脚本
```

---

## 编译与验证

构建在 **Windows + WSL2 (`Ubuntu-26.04-LTS`)** 下进行，需已配置 `/root/theos`、`/root/theos/sdks/iPhoneOS6.1.sdk` 及 `L1ghtmann/llvm-project` 交叉工具链（`clang`、`ldid`、`otool`、`dm.pl`）。

### 1. 构建纯净 Release 正式版（默认剥离测试代码）

```bash
cd kumone-ios6
bash scripts/build.sh
bash scripts/verify.sh
```

说明：
- `build.sh` 默认 `FINALPACKAGE=1 ENABLE_AUTOTEST=0`，不会编入 `Sources/Debug/KMM3Autotest.m`；
- 产物生成于 `packages/`：`com.kumone.ios6_1.3.1_iphoneos-arm.deb` 与 `KumoneIOS6.ipa`；
- `verify.sh` 会自动检查解包后的主程序与 `KumoneAlarmHook.dylib`：`ARM V7`、`LC_VERSION_MIN_IPHONEOS 6.0`、`Hash choices=sha1`、`gzip` 压缩、禁用 iOS 7+ 符号全 `0`、以及 `KMM3Autotest` 符号为 `0`。

### 2. 安装到已越狱 iPhone 4s

```bash
export DEVICE_IP=192.168.1.x   # 替换为设备局域网 IP
export DEVICE_PW=<root密码>      # 替换为设备 root 密码
bash scripts/deploy.sh
```

> **首次安装或更新 `KumoneAlarmHook.dylib` 后**：请在手机上执行一次 Respring（如 `killall -9 SpringBoard` 或通过插件注销）以让 MobileSubstrate 加载新版唤醒插件；若需测试音频播放，建议在 Respring 后等待约 20 秒使 `mediaremoted` 就绪。

### 3. 可选：构建含自测驱动的版本并运行回归

```bash
ENABLE_AUTOTEST=1 bash scripts/build.sh
export DEVICE_IP=192.168.1.x
export DEVICE_PW=<root密码>
bash scripts/deploy.sh
bash scripts/autotest.sh v131   # 支持 v131 / v130 / v120 / ui101 / v110 / scroll / coldrestore
```

---

## iOS 6 工程约束摘要

- 强制链接 `CoreMedia`（`AVFoundation` 仅前向声明 `CMTime`）；
- 开启 `-fobjc-arc -Werror`，零编译警告；
- 主程序与 `.dylib` 均强制 `ldid -Hsha1 -S`（SHA-256 在 iOS 6 会直接 `Killed: 9`）；
- `.deb` 强制 `gzip` 压缩并通过 `scripts/deb_pack.sh` 修复 WSL DrvFS 挂载的 `0777` 权限问题；
- 禁用 `NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController` 及 `AVPlayer.volume`。
