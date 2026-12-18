# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-18 · 版本 **v1.3.1（以空间换时间加载优化，正式封版）** · 分支 `perf/v1.3.0` · 基线 `49caac48`。

## 1. 当前状态
- 版本：**1.3.1**（`control` / `Resources/Info.plist` 同步，CFBundleVersion=7）。
- 依赖：`LegacyNetworkKit` 保持 **`eb85009`**，本轮最终零改动（无独立 LNK Commit）。
- 正式包：`packages/com.piliplus.ios6_1.3.1_iphoneos-arm.deb`，**2,275,462 B**，SHA-256 `cf870a52b7ca634514dd66c0ffc9852e4166f604d9089eb7205c2c48bc528aa1`。归档 `.theos/evidence/v1.3.1/PiliPlusIOS6_1.3.1_release.deb`。
- 自测包：`.theos/evidence/v1.3.1/PiliPlusIOS6_1.3.1_autotest.deb`；双模式 verify 五门禁全绿，8 类禁用符号全 0。
- 真机 `192.168.1.101`：正式版 1.3.1 已安装，trigger 已清，`uiopen piliplus://` 前台（`UIKitApplication:com.piliplus.ios6[0xd93]`）；账号文件 MD5 `220a53f23b0e1efe0c1cb17f1a925745`、1392 B 不变；装机后 CrashReporter 新增 0。
- 本地提交见 `git log -1`；`git status --short` 为空；未 `git push`，未关机。

## 2. v1.3.1 保留的改动
1. **视频 RAM LRU**：`PPVideoAccelCache` 新增 24 MB 分块 RAM LRU（256KB 对齐、每 key 最多接收 4 MB、`clearRAMCache`），热起播/Seek 先走内存，磁盘记账/串行 I/O/2MB 在途预算保持。
2. **2 MB 头部预取 + 代理无缝续流**：`PPVideoDetailViewController` 在当前 Ready 后（及相关到达时）预测下一 P/相关推荐 playurl 并预拉 2 MB 头部；`PPVideoProxyServer` 对完整声明 206 的 Range 先发送缓存前缀，再用 `bytes=(start+served)-end` 续传，永不截断 206。
3. **预取生命周期**：仅 Ready 后触发；退出详情/Seek/失败/内存警告取消；关闭自动连播时只解析 playurl 不预拉头部。
4. **图片 48 MB 池**：`PPImageCache` 内存池默认 48MB/300 项，真实位图字节 O(1) 记账；`PPImageView` 拆为 10 并发下载队列 + 3 并发 ImageIO 解码队列，复用取消；JSON 结果与滚动前瞻低优先级预取，in-flight URL 去重。
5. **内存安全阀**：`PPAppDelegate` 与全部列表/详情控制器 `didReceiveMemoryWarning` 清空图片池、视频 RAM、取消预取并 `malloc_zone_pressure_relief`。

## 3. 最终 3 轮中位数（baseline3 vs final3）
- 图片冷前 6：`1032.2 → 745.2 ms`（-27.8%）；冷 30 张：`1728.8 → 1660.7 ms`（-3.9%）；冷 P50：`1032.2 → 964.9 ms`（-6.5%）；冷首张：`673.8 → 641.5 ms`（-4.8%）；磁盘热 30 张 `174.2 → 184.4 ms` 持平。
- 体感双列首页首屏 6 张：`1685.8 → 1459.3 ms`（-13.4%）；滚走回顶 14–15ms。
- 360P 冷起播：`1889.5 → 1627.7 ms`（-13.9%）；360P 热：`961.2 → 1062.9 ms`（+10.6%，CDN 波动）；720P 冷 `1554.1 → 2450.2 ms`、热 `898.7 → 1212.6 ms`（本轮 CDN 明显变慢，未提升）。
- 观看 4 秒后预测切集：`3975.6 → 1825.2 ms`（-54.1%）；原生立即切集 `3650.6 → 4743.8 ms`（无预取窗口，CDN 503/慢节点影响，未提升）；Seek `1044.2 → 1102.5 ms` 基本持平。
- 内存警告：图片 RAM 8.60MB→0、视频 RAM 6.29MB→0、RSS 62.9→55.9MB（-7.0MB）。

## 4. 瓶颈与取舍
- 3,638 ms 切集主因不是 `resetPlayerInstance`（约 4–10ms）或 playurl（缓存命中约 10–200ms），而是 prepare 后 AVPlayer 多段 Range（0-1、0-N、786432-N、1507328-N、196608-1507327 等）逐条等待上游 CDN；预测预取可显著缓解（watch4 -54%），但无预取窗口的立即切集仍受 CDN 主导。
- 图片瓶颈为下载等待与解码绑在 6 槽 + 10MB 旧内存池 + Cell 上屏才请求；双队列/48MB/预取/in-flight 去重后首屏与 P50 改善，但冷 CDN 首包仍约 640ms。
- 回退：4 MB 预取（过慢拖慢切换）、起播前预取（抢占媒体线程）、过小缓存前缀续流、mapped 图片 I/O（小文件变慢）；v1.3.0 已淘汰的共享 CA/HTTP2/Host 归一/回环保活/全局限流未重走。

## 5. 回归
- `bugfix` 19/19：`drops=0 unrecovered=0 max_main_wait=7ms peak_rss=61.9MB`；
- `switch5` 9/9：`peak=48.1MB delta2to5=9.1MB depth=2→1 active=0`；
- `v121` 34/34、`v120` 41/41、`v111` 12/12（live=0）、`hotstart` 7/7、`failover` 6/6、`screens` 7/7（24 张）；
- `perf` 最终 3 轮各 17/17（含内存警告 3 断言）；所有模式与装机后 CrashReporter 新增 0。

## 6. 证据与文档
- 完整报告：`.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`。
- 数据：`baseline3/run{1,2,3}`、`final3/run{1,2,3}`、`perf_medians.json`、`regression/mode_*`、`verify_*.txt`、`device_*.txt`。
- 文档：`docs/ARCHITECTURE.md`、`docs/FEATURE_SCOPE.md`、`docs/LESSONS_AND_GUARDRAILS.md`、`docs/BENCHMARKS_AND_RELEASE.md`、`docs/DEV_AND_TESTING.md`。

## 7. 红线
- 直播 PoC 延后；不改搜索页布局/图标或其他 UI；不做永久裁剪功能；不动其他子项目、根 scripts/docs、flutter。
- 不读取/覆盖账号文件内容；不输出 Cookie/Token；不 `git push`，不关机。
- 不得重新引入已证伪实验；代理严格完整 Range 声明 + 无缝续流，禁止截断 206；内存警告必须释放全部新增 RAM。
