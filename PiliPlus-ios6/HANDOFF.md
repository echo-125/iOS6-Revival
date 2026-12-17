# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-17 · 版本 **v1.1.0** · 本地 `main` HEAD 见 `git log -1`。

## 1. 当前状态
- 版本：**1.1.0**（`control` / `Info.plist` 已同步）。
- 依赖：`LegacyNetworkKit` 冻结在 **`b88ca7d`**（递归锁 CURLSH DNS 共享；不共享 SSL_SESSION）。
- 正式包：`packages/com.piliplus.ios6_1.1.0_iphoneos-arm.deb`，2,228,114 B，SHA-256 `5dd33caccfc530573d1ed410db7625b4537a39c1996634bc3719b468c568c3ba`。
- 真机 `192.168.1.101`：已装 1.1.0，trigger 已清，App 前台运行；登录态账号 plist 保留（**禁止读取/覆盖/删除/外泄**）。
- 双模式 verify 全绿；CrashReporter 新增 0。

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
