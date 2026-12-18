# HANDOFF — PiliPlus-ios6 接手快照

> 更新：2026-12-18 · 版本 **v1.3.0（真机数据驱动性能优化，正式封版）** · 工作分支 `perf/v1.3.0` · 指定基线 `a9edea9`。

## 1. 当前状态
- 版本：**1.3.0**（`control` / `Resources/Info.plist` 同步，CFBundleVersion=6）。
- 依赖：`LegacyNetworkKit` 保持 **`eb85009`**，本轮最终零改动；共享 CA 实验已回退，未启用 SSL_SESSION 共享。
- 正式包：`packages/com.piliplus.ios6_1.3.0_iphoneos-arm.deb`，**2,262,222 B**，SHA-256 `3d41979d8d46f49074e45b0326aa1fb7a1d44851b31c02b6e162ae4e2f17659a`。归档 `.theos/evidence/v1.3.0/PiliPlusIOS6_1.3.0_release.deb`。
- 自测包：`.theos/evidence/v1.3.0/PiliPlusIOS6_1.3.0_autotest.deb`；双模式 verify 五项门禁与 8 类禁用符号全 0。
- 真机 `192.168.1.101`：已安装正式版 1.3.0，trigger 已清，`uiopen piliplus://` 前台运行（`UIKitApplication:com.piliplus.ios6[0x78f2]`）；账号文件 MD5 `220a53f23b0e1efe0c1cb17f1a925745`、1392 B，与基线一致。
- 本地提交见 `git log -1`；未 `git push`，未关机。

## 2. v1.3.0 保留的性能改动
1. **列表标识透传 + 并行取流**：首页、搜索、动态、历史/稍后再看/收藏、UP 空间、相关推荐把已有 `aid + cid` 传入详情；t=0 并发 `/view` 与 `playurl`，结果按 cid/qn 校验后消费。URL Scheme 或缺 cid 入口走原串行路径。
2. **热 playurl 缓存**：`PPVideoAPI` 内存缓存 600s，键为 `bvid + cid + 请求 qn + activeAccountKey`，最多 32 项并修剪到 24；仅缓存可播放结果，任何播放失败立即删除对应项。
3. **图片场景化体积**：单列 120×72pt 使用 `@240w_150h_1c_75q.jpg`，双列 148×92pt 使用 `@300w_188h_1c_75q.jpg`；头像保持 96/160，查看器保持 640 默认质量。
4. **后台真实解码**：ImageIO 创建图像后在后台位图上下文展开；内存成本按真实位图字节数计算。主线程赋图约 0.8ms/张，头像仍后台圆形预裁剪。
5. **图片队列**：`PPImageView` 6 并发高优先级 operation，复用先 cancel，URL + diameter + `_requestGeneration` 三重防旧回调。全局 4/6 下载信号量实验负收益，未保留。
6. **并行初始化安全**：`PPVideoAPI` 与 `PPNetworkClient` 单例初始化加 `@synchronized`。

## 3. 3 轮中位数摘要
- 图片冷前 6：`1539.9 → 1160.3 ms`；P50 `1452.6 → 1035.4 ms`；P90 `1571.3 → 1205.4 ms`；总时长基本持平。
- 图片磁盘热：P50 `127.1 → 116.1 ms`；主线程累计 `159.4 → 23.6 ms`；冷/热峰值 RSS `29.8/29.6 → 24.2/23.2 MB`。
- 360P 热起播：`1253.6 → 834.3 ms`（-33.4%）；720P 热起播：`938.7 → 877.3 ms`（-6.5%）。
- 冷起播端到端未提升（360P 1789.4→1906.0ms、720P 1515.5→1698.7ms），但 playurl 阶段 360P `540.0→315.5ms`、720P `286.8→229.5ms`；后段媒体网络波动已诚实披露。
- 切集 `3638.1 → 3637.9 ms` 持平；Seek 约 `912.0 → 872.5 ms`（基线一轮超时，取两次有效值）。

## 4. 实验取舍
- **回退**：共享 X509_STORE（API 握手 43.8→44.8ms，图片 43.0→44.9ms，无收益）；Host 归一（30/30 为 200 但总耗时无显著收益）；回环保活（Range 序列异常且切集退化）；全局 4/6 下载限流；ShouldCache 单用/加位图复制（主线程或热缓存总耗时退化）。
- **不可行**：运行时 libcurl 8.23.0 `CURL_VERSION_HTTP2=0`，无 HTTP/2 可测路径。
- **不冒险**：不共享 SSL_SESSION，不改变独立 SSL_CTX + 递归锁 DNS 共享；不做 CDN Host 改写，Akamai/mcdn 红线不变。
- **原本已有**：回环 TCP_NODELAY、健康 replaceCurrentItemWithPlayerItem、完整 Range 才 206、缓存增量记账和 1MB 在途上限，均未重复改造。

## 5. 最终验收
- `bugfix` 19/19：drops=0、max_main_wait=5ms、peak_rss=44.6MB。
- `switch5` 9/9：peak=34.9MB、Δ2→5=1.3MB、active=0。
- `v121` 34/34、`v120` 41/41、`v111` 12/12、`hotstart` 7/7（2283/948ms）、`failover` 6/6、`screens` 7/7（24 张截图）。
- 3+3 perf 与上述模式 CrashReporter 新增均 0。

## 6. 证据与文档
- 完整报告：`.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`。
- 基线：`baseline3/perf_run{1,2,3}/`；优化：`optimized/perf_run{1,2,3}/`；逐段统计：`perf_parsed.json`、`perf_median.txt`。
- 负收益实验日志：netprobe CA、Host 归一、回环保活、4/6 限流、ShouldCache 均保留在 `.theos/evidence/v1.3.0/`。
- 截图：`optimized/piliplus_shots/`（24 张，已核对无糊图/布局退化）。

## 7. 红线与下一轮
- 直播 PoC 继续延后；不改搜索页或其他 UI；不做永久裁剪功能。
- 不改其他子项目、根 scripts/docs、flutter；不读取/覆盖账号文件内容；不输出 Cookie/Token；不 `git push`，不关机。
- 若继续优化，优先剖析冷起播后段媒体 Range 与 CDN 波动，不要重新引入已证伪的 CA/Host/回环保活/全局限流方案。
