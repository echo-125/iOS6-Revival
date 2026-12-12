# Lumone P6 验收记录（测试硬化 / 发布 / 回滚 / 共存收官）

> 日期：2026-12-12 · 设备：iPhone 4s / iOS 6.1.3 / armv7
> 结论：**P6 通过，P4/P5/P6 全部收官**。Release 2.0.0 已装机并完成受控 Respring。

## 1. 全量回归（P6-1）
- `suite=all`（`lmone://autotest?suite=all` / `scripts/autotest.sh all`）：**checks=97 failures=0**
- 覆盖：P1 地基、P2 控制面/曲库、P3 代理/引擎/播放/Seek/R03/持久化/睡眠、P4 10 页 UI、P5 解锁/闹钟四级降级。
- RSS：**44.45 MB**（<55MB）；CrashReporter 无新增。
- `LMTestSuite` + `LMAutotest`：支持 `suite=all|p1|p2|p3|p4|p5` 与文件触发 `/var/mobile/lumone_autotest.trigger`（拼写正确）。

## 2. 终极硬门禁（P6-2）
`bash scripts/verify.sh p6` → **VERIFY PASSED**（全项 `exit 1`）：
- 主二进制 + `LumoneAlarmHook.dylib`：ARM V7 / min 6.0 / `Hash choices=sha1`；
- iOS7+ 符号 0（`otool`+`strings -a`+`nm -u`）；`AVPlayer.volume` 源码 0；
- 无动态 libcurl/libssl/libcrypto，已链接 `Security.framework`；
- `LMAudioProxy*` 无 `INADDR_ANY`；滚动 UI 无 `layer.cornerRadius/shadowOpacity/masksToBounds`；
- `Sources/`、`tweak/` 无 `kumone` 字面量；会话落 `Application Support/lumone`；安装路径正确；
- `ca-bundle.crt` / `alarm_fallback.caf` / `Icon.png` / `Icon@2x.png` / `LumoneAlarmHook.{dylib,plist}` 均在 deb；
- Release 剥离 `LMAutotest`/`LMTestSuite`/`debugForceDailyFailure` 均为 0；
- `.deb` gzip、`Version: 2.0.0`、`Depends: firmware (>= 6.0)`；
- `evidence/p4/p5/p6` 齐备且脱敏扫描无 `MUSIC_U`/`__csrf`/`params`。

## 3. 无损回滚与共存（P6-3）
- 会话备份 `/tmp/lumone_session.bak`（MUSIC_U=1）→ 装最终 2.0.0 → 装 P3 期旧 deb（`lumone-release-fixed.deb`）→ 再升级 2.0.0：
  - 每次 `dpkg_rc=0`，会话 `MUSIC_U=1` 全程保持，软链 `/Applications/LumoneIOS6.app -> /var/mobile/LegacyApps/LumoneIOS6.app` 正确；备份随后删除。
- 受控 Respring：`killall -9 SpringBoard` → 25s 后 **sb_alive**，无新增 SpringBoard/Lumone 崩溃。
- 共存：`dpkg -l` 同时 `com.kumone.ios6 1.3.1` + `com.lumone.ios6 2.0.0`；
  `/Library/MobileSubstrate/DynamicLibraries/` 同时存在 `KumoneAlarmHook.dylib` 与 `LumoneAlarmHook.dylib`；
  `uiopen lmone://ping` 与 `uiopen kumone://ping` 均成功。

## 4. 资源与产物
- Release deb：`com.lumone.ios6_2.0.0_iphoneos-arm.deb`，sha256 `111f43347877a39726aac395167b6eee3302b486df4fc36eb4f1973623c976c4`。
- 磁盘：`/` **34,160 KB** 可用（98%）；`/private/var` **2,036,320 KB** 可用（69%）。
- 证据：`evidence/p6/`（`autotest-all.log` 97/0、`verify.log` PASSED、`rollback.log`、`respring.log`、`dylibs.txt`、`dpkg-l.txt`、`df.txt`、`sha256.txt`）。

## 5. 提交
见总交付报告（P6-1/P6-2/P6-3 各独立 commit）。

## 6. 遗留局限（不阻断发布）
1. SpringBoard 钩子的“拦截并拉起 `lmone://alarm`”需真实本地通知到点触发，自动化仅覆盖 App 侧四级降级；熄屏 RTC 响铃列入 5 分钟人工抽查。
2. 第三方解锁源仅 kugou 存活；pyncmd/kuwo 上游波动，插件保留、默认优先存活源，仲裁以 mock 100% 验证。
3. 回滚演练使用 P3 期归档 deb（非另一个 2.0.0 构建）；会话/软链/启动均验证通过。
4. 拔耳机自动暂停由音频中断自动化覆盖，建议人工再确认一次。