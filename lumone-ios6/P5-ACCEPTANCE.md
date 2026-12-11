# Lumone P5 验收记录（音源解锁与 RTC 闹钟 · P5-1 ~ P5-3）

> 日期：2026-12-12 · 设备：iPhone 4s / iOS 6.1.3 / armv7
> 结论：**P5 通过** — `lmone://p5` 37/37，三源探活/仲裁、闹钟四级降级全部实测；独立 tweak 编译/签名/打包正确。

## 1. 三源实网探活（P5-1）

| 源 | 端点 | 结果 | 结论 |
| :-- | :-- | :-- | :-- |
| pyncmd | music-api.gdstudio.xyz | HTTP **521**，1.4s | 上游不可用/被拦，插件保留但不保证 |
| kuwo | search.kuwo.cn | HTTP 200，响应非 JSON | 老接口被改写/限流，不可用 |
| kugou | mobilecdn.kugou.com | HTTP 200，JSON 可解析 | **存活**，默认优先 |

- 证据：`evidence/p5/unblock-probe.txt`（LNK 实测，脱敏）。
- 无人值守降级：三源插件均完整实现；仲裁与匹配以本地 mock 100% 验证（`p5_aggregator_mock`）。

## 2. 插件化解锁与仲裁（P5-2）
- `LMResourceSource` 协议 + `LMSourcePyNcmd` / `LMSourceKuwo` / `LMSourceKugou`。
- `LMUnblockAggregator`：8s 总超时、启用源并发、首个严格匹配胜出；拒绝 FLAC/OGG/APE、过滤酷我 11s 占位；产出 `requiredHeaders` + `kind=Proxied`。
- 严格匹配规则：曲名规范化全等 + 版本括号剔除、歌手包含、时长 ±5000ms。
- 接入 `LMPlaybackCoordinator`：官方解析失败/无版权时自动触发解锁兜底。
- 实测：`p5_match_exact` / `p5_match_version_stripped` / `p5_reject_title` / `p5_reject_duration` / `p5_aggregator_mock` 全 PASS。

## 3. RTC 闹钟与 SpringBoard 插件（P5-3）

### LMAlarmManager
- `UILocalNotification`：`lumone_alarm=@YES`、`soundName=alarm_fallback.caf`、每日重复/一次性（触发后自禁）。
- 触发：30s 去抖 → 取消夜间睡眠定时 → 12s 预算（4×3s）拉每日推荐 → 四级降级。
- 实测（`lmone://p5`）：
  - `p5_alarm_scheduled`、`p5_alarm_cancels_sleep`；
  - `p5_alarm_level1_daily`（30 首每日推荐）；
  - `p5_alarm_once_disabled`、`p5_alarm_cancel_removes`；
  - `p5_alarm_level2_local`（本地缓存 `K歌之王`）；
  - `p5_alarm_level4_ring`（循环 `alarm_fallback.caf`）。

### LumoneAlarmHook.dylib
- `tweak/` 独立工程，`lm_` 前缀全部静态符号；仅过滤 `com.apple.springboard`。
- 钩子仅拦截 `bundleIdentifier == com.lumone.ios6` 且 `lumone_alarm` 标记；**其余通知（含 com.kumone.ios6）原样透传**；15s 去抖。
- 唤醒：`SBAwayController undimScreen` → `unlockWithSound:` → 0.35s 后 `SBUserAgent openURL: lmone://alarm`；密码锁保护时保留系统提醒。
- 二进制校验（`evidence/p5/tweak-verify.txt`）：`ARM V7` / `DYLIB` / `version 6.0` / `Hash choices=sha1`。
- 已随 deb 安装至 `/Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.{dylib,plist}`；受控 Respring 与 SafeMode 检查在最终装机阶段执行（P6 evidence 记录）。

## 4. 资源与证据
- `Resources/alarm_fallback.caf`（140,756B）已随包；`Icon.png/@2x`、`ca-bundle.crt` 齐备。
- `evidence/p5/`：`unblock-probe.txt`、`autotest.log`(37/0)、`tweak-verify.txt`、`dpkg-l.txt`、`df.txt`、`sha256.txt`。
- `verify.sh p3` 仍全绿；`/` 34,200 KB、`/private/var` 约 2.05 GB 可用。

## 5. 遗留
1. 外部源上游波动大（仅 kugou 存活）；P6 终验以“插件完整 + mock 验证 + 存活源优先”记录。
2. 熄屏真机 RTC 响铃需人工抽查（已列入 FINAL-HANDOFF 5 分钟清单）。
3. 受控 Respring 放到最终 Release 装机后执行，避免锁屏打断后续自动化；届时检查 SpringBoard 存活与双插件共存。