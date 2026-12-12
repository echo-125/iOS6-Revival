# Lumone iOS 6 (lumone-ios6)

独立于 Kumone 的 iOS 6.1.3 网易云客户端：现代 TLS（静态 OpenSSL 3.5.8/libcurl）+ 本地回环音频代理 + 可插拔音源 + RTC 闹钟。Release 2.0.0。

## 架构（向下依赖）
```
UI (Screens/Components)  ->  LMPlaybackCoordinator  ->  LMMediaEngine (AVPlayer, dual)
                                   |                         ^
                                   v                         |
                         LMNetEaseProvider / LMUnblockAggregator
                                   |                         |
                                   v                         |
                         LMNetworkClient control/media   LMAudioProxy (127.0.0.1)
                                   |                         ^
                              LegacyNetworkKit (TLS/CDN) ----+
```
- `LMMediaEngine` 只接受 URL（`LMPlaybackResource`），不解析平台 JSON；
- Providers 不接触 `AVPlayer`；所有路径唯一来源 `LMStoragePaths`；
- 音频零磁盘缓存（流式代理或直连）。

## 目录
- `Sources/App` 启动/路由；`Sources/Providers` 网易云 + Unblock 三源；`Sources/Media` 引擎/协调器/代理/NowPlaying/封面；`Sources/Library` 曲库/缓存/本地；`Sources/Lyrics`；`Sources/Alarm`；`Sources/UI`；`Sources/Debug` 自测。
- `tweak/` 独立 `LumoneAlarmHook.dylib`（只拦 `com.lumone.ios6`，其余通知透传）。
- `scripts/` `build.sh`（先编 tweak 再打包）/ `verify.sh`（硬门禁）/ `ui_gate.sh`（UI + 二进制轻量门禁）/ `autotest.sh`（真机套件）/ `deploy.sh` / `dev.sh` / `gen_icons.py`。
- `evidence/p4..p6` 脱敏验收证据；`evidence/ui` 本轮 UI 门禁与自测日志；`ACCEPTANCE.md`（P4/P5/P6 总验收 + 上线交接）。

## 构建 / 验证 / 部署（WSL2 + Theos）
```bash
export THEOS=/root/theos
bash scripts/build.sh                 # Release: deb + ipa（含 tweak）
bash scripts/verify.sh p6             # 发布级硬门禁（全 exit 1）
# 测试构建
make clean package FINALPACKAGE=1 ENABLE_AUTOTEST=1
bash scripts/autotest.sh all          # lmone://autotest?suite=all
# 部署
export DEVICE_IP=... DEVICE_PW=...
bash scripts/deploy.sh                # dpkg -i + uicache
```
安装位置：`/var/mobile/LegacyApps/LumoneIOS6.app` + `/Applications/LumoneIOS6.app` 软链；与 `com.kumone.ios6` 同机共存。

## 功能
- Obsidian Studio 暗夜数播风 UI：预烘焙圆角卡片/胶囊/圆形播控、平面导航与 Tab（琥珀选中光带）、左对齐标题、2+3 发现卡片、自绘深色搜索框、播放页 Hi-Fi 传输徽章与居中歌词。
- 网易云 eapi 登录（type=3 扫码）/ 歌单 / 搜索 4 类 / 云盘 / 每日 / FM / 心动 / 喜欢。
- 双 AVPlayer 预载切歌、R03 签名 URL 重解析、睡眠定时、队列持久化。
- 三源解锁（kugou 实测存活；pyncmd/kuwo 上游不可用，插件保留）+ 严格匹配仲裁。
- RTC 闹钟（每日/一次性、四级降级）+ SpringBoard 唤醒插件。

## 验收
- `lmone://p4` 45/45；`p5` 37/37；`suite=all` 111/111；`bash scripts/ui_gate.sh <app>` PASS。
- 详见 `ACCEPTANCE.md` 与本轮 `UI-REFACTOR.md`。

## 共存 / 回滚
- 与 Kumone 各自独立 bundle/scheme/tweak/log，互不覆盖；卸载 Lumone 不触碰 Kumone。
- 回滚：保留旧 deb，`dpkg -i` 覆盖即回退；会话 schema 只增不减。