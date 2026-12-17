# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-18 · 版本 **v1.1.1** · 本地 `main` HEAD 见 `git log -1`。

## 1. 当前状态
- 版本：**1.1.1**（`control` / `Info.plist` 已同步）。
- 依赖：`LegacyNetworkKit` `b88ca7d` + **v1.1.1 防御性补丁**（timing log 512KB 轮转；LNKMediaStream 完成清 `_onResponse/_onData/_onComplete/_wakeup`）。
- 正式包：`packages/com.piliplus.ios6_1.1.1_iphoneos-arm.deb`，**2,229,634 B**，SHA-256 `32c6a6bcc661aec7d0731e30c561019e9513e4a2da541c02c26e583724a403db`。
- 真机 `192.168.1.101`：已装正式版 1.1.1，trigger 已清，App 前台运行；登录态账号 plist 保留（**禁止读取/覆盖/删除/外泄**）。
- 双模式 verify 全绿；CrashReporter 新增 0。

### 1.1 v1.1.1 修复摘要（稳定性止血）
- **P0-1** 代理连接↔LNKMediaStream 强引用环：block 改 `__weak`、`finishOnce` 清 `_stream`；`v111` 实测 created==dealloc、live=0。
- **P0-2** CDN 测速回调统一回主线程，补 `viewWillDisappear/dealloc` 取消。
- **P0-3** `PPAccountChangedNotification` + `activeAccountKey`，切号/匿名后动态/首页/我的强制清空重载。
- **P1-10** 测速 `speedTestURL` 改 `__weak` stream；**P2-1/P1-11** 8 个 debug 日志收敛到单一串行队列 + 结果标记文件。
- **P2-3** 详情页 `cleanupPlaybackResources` 幂等清理；**P2-2** verify 增加版本一致性/全架构/WKWebView+NSProgress。

## 2. 已验证基线（摘要）
- 冷起播 4402 ms、热起播 1695 ms、`bytes=0-1` 80 ms、容灾 2879 ms、20s drops=0、主线程 11 ms。
- `switch5` 原地复用：RSS 37.6→66.7 MB、增量 9.8 MB、栈深 2/1、active=0。
- `p1` 16/16；`bugfix` 19/19；`screens` 10/10。
- 清晰度真相：单文件 MP4 仅 **720P/360P**（`qn=80` 实测降级 64），禁止虚标。

## 3. 下一轮待展开
- 直播 PoC（暂缓，需先改 `docs/FEATURE_SCOPE.md` 并经用户同意）。
- 人工手测：物理手势、完整播完自动连播、弱网/断网恢复、TV 扫码过期路径。
- 可选：更大范围 UI 细节/无障碍热区/长稳 60 分钟压测。

## 4. 红线
- 不改 `LegacyNetworkKit`、其他子项目、`/mnt/d/workspace/flutter/`；不打印凭据；不 `git push --force`；不关机（除用户明确要求）。
- 代码改动前先 `git status --short`；`.theos/`、`packages/`、截图、日志、`.deb` 严禁入 Git。

## 5. 文档索引
- [`docs/ARCHITECTURE.md`](docs/ARCHITECTURE.md)
- [`docs/FEATURE_SCOPE.md`](docs/FEATURE_SCOPE.md)
- [`docs/LESSONS_AND_GUARDRAILS.md`](docs/LESSONS_AND_GUARDRAILS.md)
- [`docs/BENCHMARKS_AND_RELEASE.md`](docs/BENCHMARKS_AND_RELEASE.md)
- [`docs/DEV_AND_TESTING.md`](docs/DEV_AND_TESTING.md)
- [`README.md`](README.md)
