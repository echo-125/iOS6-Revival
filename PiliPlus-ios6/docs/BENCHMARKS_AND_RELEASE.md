# BENCHMARKS_AND_RELEASE — 版本演进与真机实测基线

> 设备：iPhone 4s / iOS 6.1.3 / armv7 / 512MB / 320×480@2x。以下数据均为真机实测，**不含任何账号隐私信息**。

## 1. 版本里程碑
| 版本 | 里程碑 |
|---|---|
| v0.2.0 | Phase 0 PoC：720P MP4 硬解 / 协议冒烟。 |
| v0.3.x | 播放内核、详情、评论、空间；首页/搜索/设置。 |
| v0.4.0 | 多账号、TV 扫码、动态、我的、云端心跳。 |
| v1.0.0 | 封版闭环；登录后修复播放卡顿/动态崩溃/按钮手势。 |
| **v1.1.0** | CURLSH DNS 共享、P0 起播提速、原地复用、图标、清晰度浮层、紧凑评论头栏、上传日期、9 类设置+CDN 测速、9/9 页统一 Loading。 |
| **v1.1.1** | 稳定性止血：代理/测速 stream 强引用环、测速主线程回调、切号数据隔离、日志串行化+轮转、verify 门禁加固。 |

## 2. 包与门禁（v1.1.0 / v1.1.1）
- 正式包：`com.piliplus.ios6_1.1.0_iphoneos-arm.deb`，**2,228,114 B**，SHA-256 `5dd33caccfc530573d1ed410db7625b4537a39c1996634bc3719b468c568c3ba`。
- **v1.1.1 正式包**：`com.piliplus.ios6_1.1.1_iphoneos-arm.deb`，**2,229,634 B**，SHA-256 `32c6a6bcc661aec7d0731e30c561019e9513e4a2da541c02c26e583724a403db`。
- 双模式：`ENABLE_AUTOTEST=1` → `build_mode=1 PPAutotestRunner=2 trigger=1` PASS；`ENABLE_AUTOTEST=0` → `build_mode=0 PPAutotestRunner=0 trigger=0` PASS。
- 五项门禁全绿；6 类禁用符号全 0；8 player icons + ca-bundle 打包。

## 3. 性能基线
| 指标 | 结果 | 目标 |
|---|---|---|
| 冷起播 | 4402 ms | ≤5 s |
| 热起播（头部缓存） | 1695 ms | ≤2 s |
| `bytes=0-1` | 80 ms | ≤200 ms |
| 故障注入容灾（C 失败→A） | 2879 ms | ≤8 s |
| 20 s 监控 drops | 0 | 0 |
| 主线程最大等待 | 11 ms | ≤16 ms |
| `switch5` RSS 曲线 | 37.6→48.7→57.9→62.7→66.7 MB | 峰值 ≤130 MB |
| 第2→5 视频 RSS 增量 | 9.8 MB | ≤15 MB |
| 导航栈 / pop 后 active | 2→1 / 0 | 2→1 / 0 |
| CrashReporter 新增 | 0 | 0 |

## 4. P1/P2 验收摘要
- `p1` 16/16：设置持久化、缓存即时淘汰（视频 255.9→64.0MB）、卡片 meta、上传日期、评论头栏+防抖、竖/横屏仅 720P/360P、CDN 测速。
- 真实 CDN 测速：status=206，TTFB **682 ms**，**1.07 MB/s**，1,048,576 B；中途取消已生效；测后 `cdnMode` 复位自动。
- `bugfix` 19/19、`switch5` 9/9、`hotstart` 7/7、`failover` 6/6、`screens` 10/10。

## 4.1 v1.1.1 真机专项（iPhone 4s / 6.1.3）
- `v111`：12/12 PASS — P0-1 created=1/dealloc=1/live=0；P1-10 stream dealloced；P0-3 通知 4 次、`@anonymous`/`1001` 哨兵正确。
- `bugfix`：19/19 PASS — drops=0、max_main_wait=2 ms、peak_rss≈110.7 MB、CrashReporter 新增 0。
- `switch5`：9/9 PASS — RSS 35.4→60.6 MB、Δ2→5=10.9 MB、active=0、depth 2→1。
- `screens`：7/7 PASS；`autotest.sh` 全程 `AT_EXIT=0`；CrashReporter 新增 0。
- `p1`：CDN 镜像样本受网络影响偶发 status=-1（v111 原始候选测速可通过），取消路径正常，无崩溃。

## 5. 证据索引（gitignored）
- `.theos/evidence/v1.1.1/PiliPlusIOS6_1.1.1_release.deb`
- `.theos/evidence/v1.1.1/V1_1_1_REPORT.md`
- `.theos/evidence/v1.1.0/PiliPlusIOS6_v1.1.0_contact_sheet.png`（1580×1078）
- `.theos/evidence/v1.1.0/screens/01…10*.png`
- `.theos/evidence/v1.1.0/V1_1_0_REPORT.md`
