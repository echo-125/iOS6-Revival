# FINAL HANDOFF — Lumone iOS 6 (Release 2.0.0)

设备已装：`com.lumone.ios6 2.0.0`（Release，`ENABLE_AUTOTEST=0`），与 `com.kumone.ios6 1.3.1` 共存。
deb sha256：`111f43347877a39726aac395167b6eee3302b486df4fc36eb4f1973623c976c4`
安装路径：`/Applications/LumoneIOS6.app -> /var/mobile/LegacyApps/LumoneIOS6.app`
插件：`/Library/MobileSubstrate/DynamicLibraries/LumoneAlarmHook.{dylib,plist}`（与 KumoneAlarmHook 共存）

## 5 分钟人工抽查清单
1. 打开 **Lumone**：确认深色+琥珀光带观感、4 Tab（发现/搜索/本地/我的）与底部 MiniPlayer 不遮挡内容。
2. 发现 → 播放全部 / 点一首歌：确认出声；播放页点封面切歌词（0.15s 淡入），`+30s`/拖动 Seek 听感正常。
3. 播放页右上队列 → 点队列项跳播；我的 → 音源管理：三源开关可切换并持久化（kugou 可用）。
4. 我的 → 闹钟设置：启用、设 1 分钟后、选“仅一次”→ **锁屏熄屏**等待；应亮屏并经 SpringBoard 钩子拉起闹钟（日志 `/var/mobile/lumone_alarm_hook.log`）。
5. 播放中拔耳机：应自动暂停；重新插回/点播放恢复。
6. 分别冷启动 **Lumone** 与 **Kumone**：互不覆盖、互不干扰。

## 诊断与日志
- App：`/var/mobile/lumone_m2.log`（脱敏，含 `media:`/`PROXY`/`alarm:`/`auth:`）
- 钩子：`/var/mobile/lumone_alarm_hook.log`
- 崩溃：`/var/mobile/Library/Logs/CrashReporter/`
- 代理仅 `127.0.0.1`，端口见「我的 → 诊断」。

## 恢复 / 回滚
```bash
export DEVICE_IP=<iphone-ip> DEVICE_PW=alpine
# 回滚到旧包（保留数据）
sshpass -p "$DEVICE_PW" scp -O old.deb root@$DEVICE_IP:/tmp/old.deb
sshpass -p "$DEVICE_PW" ssh root@$DEVICE_IP 'dpkg -i /tmp/old.deb; uicache'
# 升级回 2.0.0
sshpass -p "$DEVICE_PW" scp -O com.lumone.ios6_2.0.0_iphoneos-arm.deb root@$DEVICE_IP:/tmp/l.deb
sshpass -p "$DEVICE_PW" ssh root@$DEVICE_IP 'dpkg -i /tmp/l.deb; uicache'
# 若插件改动需加载：killall -9 SpringBoard（等待 25s）
```
真实登录态在 `Application Support/lumone/lumone_session.json`，卸载/回滚不要删除该目录。

## 验收证据
`lumone-ios6/evidence/p4|p5|p6/` 与 `P4-ACCEPTANCE.md`、`P5-ACCEPTANCE.md`、`P6-ACCEPTANCE.md`。
关键结果：`p4` 31/0、`p5` 37/0、`suite=all` 97/0、`verify.sh p6` PASSED、回滚会话保持、Respring 后 SpringBoard 存活、双插件/双包共存。