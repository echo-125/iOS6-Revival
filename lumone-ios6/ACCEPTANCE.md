# Lumone iOS 6 — 总验收与上线交接（P4 / P5 / P6）

> 日期：2026-12-12（P4/P5/P6）· **封版 2026-12-13** · 设备：iPhone 4s (iPhone4,1) / iOS 6.1.3 / armv7
> 合并来源：`FINAL-HANDOFF.md` + `P4-ACCEPTANCE.md` + `P5-ACCEPTANCE.md` + `P6-ACCEPTANCE.md`
> 结论：**P4/P5/P6 全部完成，Release 2.0.0 已封版并装机**；`suite=all` 140/140、`ui_gate.sh` PASS。

---

## 0. 当前装机状态（封版，2026-12-13）

- 安装包：`com.lumone.ios6 2.0.0`（Release，`ENABLE_AUTOTEST=0`）+ `com.kumone.ios6 1.3.1` 共存。
- 安装路径：`/Applications/LumoneIOS6.app -> /var/mobile/LegacyApps/LumoneIOS6.app`
- SpringBoard 插件：`/Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.{dylib,plist}`（与 `KumoneAlarmHook` 共存）。
- 正式 deb sha256：`8edb1ca9cb04b482bd4bab5e92d33d7c06a4b8126cf11b035d44b6da611c5632`
  （`com.lumone.ios6_2.0.0_iphoneos-arm.deb`，2,365,096 B）；包内二进制 `e1d7f47e…`（3,920,608 B，`Hash choices=sha1`，测试符号已剥离）。
- **覆盖升级已验证**：`dpkg -i` 就地升级后应用二进制、`/Applications` 软链接、四档图标与 tweak 全部完好——`postrm` 的 `$1 = remove|purge` 守卫生效，不再误删应用与日志。
- App 图标：2048 原件经 `scripts/make_app_icon.py` 生成四档（114/57/58/29），全部不透明；`verify_app_icon.py` 按 17.5% 遮罩模拟 padding=0、四角全红。
- 真实登录态：`Library/Application Support/lumone/lumone_session.json`（`MUSIC_U`），封版全程保持，**请勿删除该目录**。封版冷启动复核 `isLoggedIn=1`、代理就绪、队列恢复 214 首、RSS 15.4 MB。


---

## 1. P4 · 全新深色高性能 UI

### 1.1 主题 / 图标 / 组件
- `LMTheme` 深色 Design Tokens：`bgBase #0E0F12`、`bgRaised #17191E`、`bgSunken #08090B`、`line #262A31`、文本三级、`accent #F0B429`、`accentDim #8A6A1E`、`danger #E5533D`、`success #3FB27F`；仅系统 / HelveticaNeue / CourierNew（等宽）字体。
- `LMIconFactory`：CoreGraphics 一次性绘制并缓存 Tab/播控/心形/队列/更多/返回/音源/闹钟/循环等图标。
- App 图标：`Icon@2x.png` 114×114、`Icon.png` 57×57、`Icon-Small@2x.png` 58×58、`Icon-Small.png` 29×29，由 `scripts/make_app_icon.py` 从 2048 原件生成（红色卡片 + 白色 L，四角由 iOS 遮罩成形），写入 `Info.plist` `CFBundleIconFiles`。
- 组件：`LMBaseTableVC`（底部安全区 49+48、空态/加载）、`LMTrackRow`(56pt)、`LMPlaylistRow`(68pt)、`LMSegmented`(32pt+2pt 光带)、`LMProgressSlider`(3pt+12pt，拖动不 seek)、`LMMiniPlayerBar`(48pt)、`LMLyricView`(整行高亮/译文)、`LMToast`(1px 描边无阴影)、`LMBackButton`(自绘返回/关闭)。

### 1.2 导航与 10 页面
- 4 Tab：发现 / 搜索 / 本地 / 我的；深色 `UINavigationBar`（BlackOpaque + 白标题 + 1px 底线）+ 全局 MiniPlayer；状态栏 BlackOpaque；Tab 采用 finished images（未选灰 / 选中琥珀），不再整条染色。
- 页面：`LMDiscoverVC`、`LMSearchVC`（4 类分段 + 防陈旧响应）、`LMTrackListVC`（6 来源 + 封面/曲目数 + 播放全部）、`LMNowPlayingVC`（封面⇄歌词 0.15s、进度/主控/队列/睡眠）、`LMQueueVC`（关闭键）、`LMLocalMusicVC`（重扫/排序/本地封面）、`LMSourceManagerVC`、`LMMeVC`（账号/音源/闹钟/音质/清缓存保登录/诊断）、`LMAlarmSettingsVC`、`LMQRLoginVC`（type=3 + JSON cookie 兜底）。

### 1.3 验收
- 初始 `lmone://p4`：31/31（9 页实例化、100 次 Tab、30 次 Modal、opaque、清缓存保登录、RSS 38.00MB）。
- UI 修复轮 `lmone://p4` 复跑：**33/33 failures=0**（新增 `p4_back_buttons`、`p4_local_playback`）；零新增崩溃。
- 2026-12-12 Obsidian Studio UI 重构后：p4 **42/42**、`suite=all` 108/108、`scripts/ui_gate.sh` PASS（详见 `UI-REFACTOR.md`）。
- 2026-12-12 实机精修轮 2：p4 **45/45**、`suite=all` 111/111、`ui_gate.sh` PASS，真机纯净二进制冷启动 `loggedIn=1`。
- **2026-12-13 封版轮**：`suite=all` **140/140 failures=0**（新增 21 条 P0 回归断言，见 §7）；切歌主线程 **8.13 ms**；RSS 峰值 **50.45 MB**；`ui_gate.sh` PASS；`tweak/` 0 error 0 warning；纯净二进制冷启动 `isLoggedIn=1`。
- 性能：滚动路径全 `opaque=YES`、无 `layer.cornerRadius/shadow/masksToBounds`、固定行高、封面预烘焙、刷新 ≤2Hz。
- 实机修复（`224bac3`）：导航/Tab 深色化；本地音乐直读 `assetURL` 播放并加载 MPMedia 封面；详情/队列/音源/闹钟/登录加返回/关闭键；歌单详情补封面；播放页控件上移不贴边。

---

## 2. P5 · 音源解锁与 RTC 闹钟

### 2.1 三源实网探活

| 源 | 端点 | 结果 | 结论 |
| :-- | :-- | :-- | :-- |
| pyncmd | music-api.gdstudio.xyz | HTTP **521** | 上游不可用/被拦，插件保留 |
| kuwo | search.kuwo.cn | HTTP 200，响应非 JSON | 老接口被改写/限流，不可用 |
| kugou | mobilecdn.kugou.com | HTTP 200，JSON 可解析 | **存活**，默认优先 |

证据：`evidence/p5/unblock-probe.txt`（LNK 实测、脱敏）。三源插件完整实现；仲裁/匹配以本地 mock 100% 验证。

### 2.2 插件化仲裁
- `LMResourceSource` + `LMSourcePyNcmd/Kuwo/Kugou`；`LMUnblockAggregator`：8s 总超时、启用源并发、严格匹配（曲名规范化全等 + 版本括号剔除、歌手包含、时长 ±5000ms）、拒绝 FLAC/OGG/APE、过滤酷我 11s 占位；产出 `requiredHeaders` + `kind=Proxied`。
- 接入 `LMPlaybackCoordinator`：官方解析失败/无版权自动兜底。
- 实测：`p5_match_exact` / `p5_match_version_stripped` / `p5_reject_title` / `p5_reject_duration` / `p5_aggregator_mock` 全 PASS。

### 2.3 RTC 闹钟 + SpringBoard 插件
- `LMAlarmManager`：`UILocalNotification`（`lumone_alarm=@YES`、`alarm_fallback.caf`、每日/一次性自禁）；30s 去抖 → 取消睡眠定时 → 12s 预算（4×3s）每日推荐 → 四级降级。
- 实测（`lmone://p5` 37/37）：调度/取消/一次性自禁；`level1_daily`(30 首) → `level2_local`(K歌之王) → `level4_ring`；`p5_alarm_cancels_sleep`。
- `LumoneAlarmHook.dylib`：`lm_` 前缀独立符号，仅过滤 `com.apple.springboard`，仅拦 `com.lumone.ios6` + `lumone_alarm`，其余通知原样透传；15s 去抖；`undimScreen → unlockWithSound: → 0.35s → SBUserAgent openURL: lmone://alarm`；密码锁保护保留系统提醒。
- 二进制校验：`ARM V7` / `DYLIB` / `version 6.0` / `Hash choices=sha1`。

---

## 3. P6 · 测试硬化 / 发布 / 回滚 / 共存

### 3.1 全量回归
- `suite=all`：**checks=97 failures=0**，RSS **44.45MB**，零新增崩溃。
- `LMTestSuite` + `LMAutotest` 支持 `lmone://autotest?suite=all|p1..p5` 与文件触发 `/var/mobile/lumone_autotest.trigger`。

### 3.2 终极硬门禁
`bash scripts/verify.sh p6` → **VERIFY PASSED**：
- 主二进制 + tweak：ARM V7 / min 6.0 / sha1；
- iOS7+ 符号 0（otool+strings+nm）；`AVPlayer.volume` 源 0；
- 无动态 libcurl/libssl/libcrypto，已链接 `Security.framework`；
- 无 `INADDR_ANY`；UI 无 `layer.cornerRadius/shadowOpacity/masksToBounds`；
- `Sources/`、`tweak/` 无 `kumone` 字面量；会话隔离路径正确；
- `ca-bundle.crt` / `alarm_fallback.caf` / `Icon.png` / `Icon@2x.png` / `LumoneAlarmHook.{dylib,plist}` 在 deb；
- Release 剥离 `LMAutotest`/`LMTestSuite`/`debugForceDailyFailure` 为 0；
- gzip、`Version: 2.0.0`、`Depends: firmware (>= 6.0)`；
- `evidence/p4/p5/p6` 齐备且脱敏扫描通过。

### 3.3 无损回滚与共存
- 会话备份 `/tmp/lumone_session.bak`（MUSIC_U=1）→ 最终 2.0.0 → P3 期旧 deb → 再升级 2.0.0：每步 `dpkg_rc=0`，会话 `MUSIC_U=1` 全程保持，软链正确，备份已清理。
- 受控 Respring：`killall -9 SpringBoard` → 25s 后 **sb_alive**，无新增 SpringBoard/Lumone 崩溃。
- 共存：`com.kumone.ios6 1.3.1` + `com.lumone.ios6 2.0.0`；双 `AlarmHook.dylib` 并存；`lmone://ping` 与 `kumone://ping` 均可拉起。
- 磁盘：`/` **34,160 KB**（98%）；`/private/var` **2,036,320 KB**（69%）。

---

## 4. 证据索引

| 目录 | 内容 |
| :-- | :-- |
| `evidence/p4/` | `autotest.log`(31/0 初始)、`dpkg-l.txt`、`df.txt`、`sha256.txt` |
| `evidence/p5/` | `unblock-probe.txt`、`autotest.log`(37/0)、`tweak-verify.txt`、`dpkg-l.txt`、`df.txt`、`sha256.txt` |
| `evidence/p6/` | `autotest-all.log`(97/0)、`verify.log`(PASSED)、`rollback.log`、`respring.log`、`dylibs.txt`、`dpkg-l.txt`、`df.txt`、`sha256.txt` |

---

## 5. 上线后 5 分钟人工抽查

1. 打开 **Lumone**：深色+琥珀观感、4 Tab 与底部 MiniPlayer 不遮挡内容；导航/Tab 为深色底、仅选中项琥珀。
2. 发现 → 播放全部 / 点歌：出声；播放页点封面切歌词，`+30s`/拖动 Seek 正常。
3. 播放页右上队列：可关闭、可点项跳播；我的 → 音源管理：开关可切换并持久化（kugou 可用）。
4. 我的 → 闹钟设置：启用、设 1 分钟后、选“仅一次”→ **锁屏熄屏**等待；应亮屏并经 SpringBoard 钩子拉起（`/var/mobile/lumone_alarm_hook.log`）。
5. 播放中拔耳机：应自动暂停；重新插回/点播放恢复。
6. 本地音乐：点本地曲目应直接播放（本轮已修）；封面应有 MPMedia 图。
7. 分别冷启动 **Lumone** 与 **Kumone**：互不覆盖、互不干扰。

---

## 6. 诊断与回滚

- App 日志：`/var/mobile/lumone_m2.log`（脱敏，含 `media:`/`PROXY`/`alarm:`/`auth:`）
- 钩子日志：`/var/mobile/lumone_alarm_hook.log`
- 崩溃：`/var/mobile/Library/Logs/CrashReporter/`
- 代理仅 `127.0.0.1`，端口见「我的 → 诊断」。

```bash
export DEVICE_IP=<iphone-ip> DEVICE_PW=alpine
# 回滚（保留数据）
sshpass -p "$DEVICE_PW" scp -O old.deb root@$DEVICE_IP:/tmp/old.deb
sshpass -p "$DEVICE_PW" ssh root@$DEVICE_IP 'dpkg -i /tmp/old.deb; uicache'
# 升级 / 重装 2.0.0
sshpass -p "$DEVICE_PW" scp -O com.lumone.ios6_2.0.0_iphoneos-arm.deb root@$DEVICE_IP:/tmp/l.deb
sshpass -p "$DEVICE_PW" ssh root@$DEVICE_IP 'dpkg -i /tmp/l.deb; uicache'
# 插件改动需加载：killall -9 SpringBoard（等待 25s）
```

---

## 7. 遗留局限

1. SpringBoard 钩子“拦截并拉起”需真实本地通知到点触发；自动化仅覆盖 App 侧四级降级，熄屏 RTC 响铃列入人工抽查。
2. 第三方源仅 **kugou** 存活；pyncmd/kuwo 上游波动，插件保留、默认优先存活源，仲裁以 mock 验证。
3. 回滚演练使用 P3 期归档 deb（非另一个 2.0.0 构建）。
4. 拔耳机自动暂停由音频中断自动化覆盖，建议人工再确认。
5. ~~P6 之后 UI 修复轮未重新打包~~ → **已解决**：2.0.0 已按最终代码 + 新图标正式打包并覆盖升级验证。
6. UI 仍待打磨项：导航标题居中（设计为左对齐）、搜索框未深色化、Tab 选中无 3pt 底光带、「我的」分组标题缺失、音源管理未显示实时探活状态、播放页徽章未细分 `HTTPS/直连/解锁源`。
7. App 图标顶部高光带在遮罩后仍可见一道浅弧——判定为原件的玻璃反光设计元素，予以保留。

---

## 8. 提交清单（P4–P6 + 修复轮 + 封版轮）

| 阶段 | commits |
| :-- | :-- |
| P4 | `0c86af9`（组件/图标）、`20243e7`（10 页面）、`95ca256`（p4 验收） |
| P5 | `e1e1793`（三源+仲裁）、`f9edf59`（RTC 闹钟）、`7394861`（SpringBoard 插件+验收） |
| P6 | `8862a4a`（suite=all）、`c26cc41`（verify 终极门禁）、`2c1e69a`（发布/回滚/共存/文档） |
| UI 修复 | `224bac3`（深色导航/Tab、本地播放、返回键、封面、播放页布局） |
| UI 精修轮 1/2 | `475a54b`→`8e55496`（Obsidian 基础视觉 → 实机精修五处 + 证据） |
| **封版轮** | `82a1dce`（Batch 1 P0）、`14a0673`（Batch 2）、`319d2f6`（Batch 3）、`b529d54`（回归轮修 7 缺陷）、`0ded713`/`eac5d49`（证据）、`e95b88e`（新 App 图标） |

---

## 9. 封版轮（2026-12-13）补齐的 P0 回归断言

`LMAutotest -testP6Regressions`，21 条，全部通过：

| 断言 | 钉住的缺陷 |
| :-- | :-- |
| `p6_mono_font_courier` / `_42pt_not_collapsed` | iOS 6 无 Menlo，42pt 时钟坍缩为 17pt |
| `p6_isTrial_nsnull_false` / `_dict_true` | `freeTrialInfo: [NSNull null]` 被误判为试听 |
| `p6_reresolve_refreshes_expiry` | 重解析不刷新 `expiresAt`，长播中途 410 |
| `p6_reresolve_resanitizes_headers` | 新 header 未经 allow-list 清洗 |
| `p6_unblock_fast_fail` | 解锁源全失败仍死等 8s |
| `p6_artist_slash_order` / `_amp_separator` / `_subset` / `_mismatch` | 多分隔符歌手比对失败 |
| `p6_title_leading_paren_ok` | 标题以 `(` 开头被截成空串 |
| `p6_cache_dirs_recreated` / `_writable` / `_purge_keeps_login` | 清缓存裸删目录导致落盘永久失效 |
| `p6_range_64bit_passthrough` | armv7 下 Range 经 `NSRange` 溢出 |
| `p6_midnight_alarm_0000` / `_ui_0000` | `00:00` 被当成未设置重置为 `07:00` |
| `p6_alarm_clock_font_mono` | 闹钟卡字体未真正解析为等宽 |
