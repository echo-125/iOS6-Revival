# Lumone iOS 6 (lumone-ios6)

独立于 Kumone 的 iOS 6.1.3 网易云客户端：现代 TLS（静态 OpenSSL 3.5.8/libcurl）+ 本地回环音频代理 + 可插拔音源 + RTC 闹钟。**Release 2.0.0（已封版）**。

## 架构（向下依赖）
```
UI (Screens/Components)  ->  LMPlaybackCoordinator  ->  LMMediaEngine (AVPlayer, 单实例复用)
                                   |                         ^
                                   v                         |
                         LMNetEaseProvider / LMUnblockAggregator
                                   |                         |
                                   v                         |
                         LMNetworkClient control/media   LMAudioProxy (127.0.0.1)
                                   |                         ^
                              LegacyNetworkKit (TLS/CDN) ----+
```
- `LMMediaEngine` 只接受 URL（`LMPlaybackResource`），不解析平台 JSON；切歌复用同一个 `AVPlayer`，仅替换 `AVPlayerItem`（避免每曲重建音频渲染管线）。
- Providers 不接触 `AVPlayer`；所有路径唯一来源 `LMStoragePaths`；音频零磁盘缓存（流式代理或直连）。

## 目录
- `Sources/App` 启动/路由；`Sources/Providers` 网易云 + Unblock 三源；`Sources/Media` 引擎/协调器/代理/NowPlaying/封面；`Sources/Library` 曲库/缓存/本地；`Sources/Lyrics`；`Sources/Alarm`；`Sources/UI`；`Sources/Debug` 自测。
- `tweak/` 独立 `LumoneAlarmHook.dylib`（只拦 `com.lumone.ios6`，其余通知透传）。
- `scripts/`
  - `build.sh` 正式打包（先编 tweak 再 `make package` → `.deb` + `.ipa`）
  - `verify.sh` 发布级硬门禁（`release`/`p2`/`p3`/`p6` 模式）· `ui_gate.sh` UI/二进制轻量门禁 · `autotest.sh` 真机套件
  - `gate_payload.sh` 直接门禁 `.deb` 里真正发布的那个二进制（不是构建树）
  - `make_app_icon.py` App 图标生成（2048 原件 → 四档尺寸，处理圆角与透明边）
  - `verify_app_icon.py` 图标遮罩安全验证 · `render_icon_preview.py` 遮罩预览出图
  - `device_state.sh` 真机装机状态核查 · `dev.sh` / `deploy.sh` 热推
- 各阶段验收日志（`evidence/`）已随封版清理删除，仅保留在 git 历史中；当前验收口径以本文的硬门禁表为准。

## 构建 / 验证 / 部署（WSL2 + Theos）
```bash
export THEOS=/root/theos

# 正式封版
bash scripts/build.sh                 # → packages/com.lumone.ios6_2.0.0_iphoneos-arm.deb + LumoneIOS6.ipa

# 真机回归（测试二进制）
make clean package FINALPACKAGE=1 ENABLE_AUTOTEST=1
export DEVICE_IP=... DEVICE_PW=...
bash scripts/autotest.sh all          # lmone://autotest?suite=all

# 纯净二进制零打包热推（不产 .deb）
make FINALPACKAGE=1 ENABLE_AUTOTEST=0
ldid -Hsha1 -S .theos/obj/armv7/LumoneIOS6.app/LumoneIOS6
# scp → LumoneIOS6.new → chmod 755 && chown mobile:mobile && mv -f
```
安装位置：`/var/mobile/LegacyApps/LumoneIOS6.app` + `/Applications/LumoneIOS6.app` 软链；与 `com.kumone.ios6` 同机共存。

## 硬门禁（Release 2.0.0 实测）
| 项 | 要求 | 实测 |
|---|---|---|
| 目标 | `iphone:clang:6.1:6.0` / `armv7` / ARC | ✅ |
| 编译告警 | `-Werror` 零告警 | ✅ |
| iOS 7+ API | 零 | ✅ |
| 滚动路径 | 零 `cornerRadius/masksToBounds/shadowOpacity/borderWidth` | ✅ |
| 主线程切歌 | < 12 ms | **8.13 ms** |
| RSS | ≤ 55 MB | **50.45 MB**（p4 段）/ 52.03 MB（套件末） |

## 功能
- Obsidian Studio 暗夜数播风 UI：预烘焙圆角卡片/胶囊/圆形播控、平面导航与 Tab（琥珀选中光带）、左对齐标题、2+3 发现卡片、自绘深色搜索框、播放页 Hi-Fi 传输徽章与居中歌词、自绘深色闹钟数字卡。
- 网易云 eapi 登录（type=3 扫码）/ 歌单 / 搜索 4 类 / 云盘 / 每日 / FM / 心动 / 喜欢。
- 单播放器切歌 + R03 签名 URL 重解析（失败回退解锁源）、睡眠定时、队列持久化。
- 三源解锁（kugou 实测存活；pyncmd/kuwo 上游不可用，插件保留）+ 严格匹配仲裁（多分隔符歌手双向比对）。
- RTC 闹钟（每日/一次性、四级降级、后台保活）+ SpringBoard 唤醒插件。

## 图标
App 图标由 `scripts/make_app_icon.py` 从 2048×2048 原件生成，输出 `Icon@2x`(114) / `Icon`(57) / `Icon-Small@2x`(58) / `Icon-Small`(29)，全部**不透明 RGB**。

原件自带 26% 圆角与投影，而 iOS 6 SpringBoard 会再套一层 ≈17.5% 圆角遮罩——两者半径差会露出壁纸，且原件透明留白的 RGB 是脏值会渗出灰边。脚本裁掉留白、逐行取倒角内侧正面色重建、垂直平滑渐变、并把白字按原位描回，把圆角交给系统遮罩处理。

验证：`bash` 无依赖时可执行
```bash
python scripts/make_app_icon.py      # 生成四档
python scripts/verify_app_icon.py    # 模拟 17.5% 遮罩，要求 padding=0 且四角全红
python scripts/render_icon_preview.py # 出 114/57/29 遮罩预览图
```

## 验收
- 真机 `lmone://autotest?suite=all`：**checks=140 failures=0**（含 21 条本轮 P0 回归断言）。
- `bash scripts/ui_gate.sh <app>`：**PASS**。`tweak/` 编译 0 error 0 warning。
- 历史阶段的详细验收记录（P2–P6）在 git 历史中（见 `git log -- evidence/` 与已删除的 `ACCEPTANCE.md` 版本）。

## 共存 / 回滚
- 与 Kumone 各自独立 bundle/scheme/tweak/log，互不覆盖；卸载 Lumone 不触碰 Kumone。
- 回滚：保留旧 deb，`dpkg -i` 覆盖即回退；`layout/DEBIAN/postrm` 已按 `$1 = remove|purge` 守卫，覆盖升级不会误删应用与日志。会话 schema 只增不减。
