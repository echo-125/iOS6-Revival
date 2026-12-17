# LESSONS_AND_GUARDRAILS — iOS 6 门禁与防回归踩坑库

## 1. 五项硬门禁
| # | 门禁 | 要求 |
|---|---|---|
| 1 | Mach-O | 全部架构段均为 `ARM V7 EXECUTE PIE`（仅 armv7） |
| 2 | 最低系统/SDK | `LC_VERSION_MIN_IPHONEOS = 6.0`，`sdk 6.1` |
| 3 | 签名 | `ldid` 输出 `Hash choices=sha1` |
| 4 | 禁用符号 | `NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`NSProgress` 计数全 0 |
| 5 | 包格式 | `.deb` 的 `data.tar.gz` 为 gzip；`ca-bundle.crt` 随包；`LegacyNetworkKit` 静态链接 |
- 额外：`ENABLE_AUTOTEST=0` 时无测试符号；`8` 个 `player_*` 图标随包。

## 2. 防回归铁律（现象 → 根因 → 现行防护）

### 2.1 CURLSH 锁与 SSL 会话
- 现象：启用 CURLSH 后全部 HTTPS 请求卡 60–87s 后失败（动态 0、搜索 0、图片 -1）。
- 根因：DNS 锁非递归，libcurl 解析时嵌套加同一把锁 → 单网络线程自死锁；另 `SSL_SESSION` 跨每 handle 独立 `SSL_CTX` 复用会把握手挂死。
- 防护：`CURLSHOPT_LOCKFUNC/UNLOCKFUNC` 使用**递归** `pthread_mutex_t`（按 `curl_lock_data` 分槽）；只共享 `CURL_LOCK_DATA_DNS`，**不共享** `SSL_SESSION`；`CURLMOPT_MAXCONNECTS=8`。

### 2.2 短 206 缓存响应 → `-12935`
- 现象：有缓存后播放/换线立即失败，AVPlayer 报 `NSURLErrorDomain -12935`。
- 根因：请求大 Range 时只返回已缓存的前 1MB 短 206；iOS 6 AVPlayer 不接受比请求范围短的 206。
- 防护：仅当缓存**完整覆盖请求 Range** 才本地回 206；否则走上游；只写“从块首连续”的字节；generation 防清空后回填。

### 2.3 换线状态粘连 → `-11819`
- 现象：一次路线失败/超时后，后续正确路线也立即 `AVFoundationErrorDomain -11819`。
- 根因：旧 `AVPlayerItem`/`AVPlayer` 失败垃圾状态残留；只换 URL 未重置实例。
- 防护：失败/重试前 `stop` + `PPPlayerController -resetPlayerInstance`（重建 AVPlayer、重挂 layer/观察者）；`_routeGeneration` 隔离迟到回调；`pendingSeek` 由 generation 保护。

### 2.4 缓存逐块扫目录拖垮闪存
- 现象：真实长视频数秒后自动暂停，rate 反复掉 0；20s 监控 14 次掉速。
- 根因：`storeUpstreamData` 每块回调都 `evictLocked`，枚举+`stat` 整个缓存目录并持锁，A5 闪存吞吐不足。
- 防护：`_cachedBytes` 增量维护；只有确超上限才扫描淘汰；流式热路径不扫目录；设置上限时先 `diskUsageLocked` 一次再淘汰。

### 2.5 AVPlayer stall 与迟到 end
- 现象：缓冲中断后 UI 仍显示“暂停/播放”不一；从末尾回拖后被旧 end 通知误触发自动连播。
- 根因：`_playing` 只由主动 play/pause 赋值；AVPlayer 自动 stall 不改；结束通知可能描述 seek 前旧尾位置。
- 防护：`_wantsPlayback` + 2Hz 主线程看门狗（ReadyToPlay 且 rate<0.01 时重新 play）；`_playing` 跟随实际 rate；`handlePlayerEnd` 比较 current/duration，未接近末尾则忽略并恢复播放。

### 2.6 动态 Opus `major.draw == NSNull` → SIGABRT
- 现象：登录后切动态页闪退（`EXC_CRASH (SIGABRT)`，回栈 `PPDynamicItem initWithDictionary:`）。
- 根因：真实 feed 的 `major.draw/archive` 可能为 `NSNull`，旧代码只判 `!= nil` 就 `objectForKey:`/遍历。
- 防护：`modules/author/dynamic/stat/major/archive/draw/opus/desc/items/pics` 全部 `isKindOfClass:` 校验；单条解析 `@try/@catch`，异常跳过并保留占位文本。

### 2.7 手势吞点击 / HUD 拦截
- 现象：播放页按钮点击无反应或点一下控制条立即消失。
- 根因：视频表面手势覆盖 UIButton；后加的 `PPPlayerStatusHUD` 全屏覆盖并拦截 hitTest。
- 防护：`gestureRecognizer:shouldReceiveTouch:` 遍历父链遇 `UIControl` 返回 NO；HUD 非错误态 `userInteractionEnabled=NO` 且 `pointInside` 返回 NO（触摸穿透），错误态才可点重试；`handlePlayerReady` 显式隐藏 HUD。

### 2.8 相关推荐回填阻塞主线程
- 现象：播放中主线程最大等待 85–120ms。
- 根因：`rebuildInfoContent` 在异步回填时一次创建 40 个 `PPVideoRowCell`，实测 `DETAIL_REBUILD_MS 431.2ms`。
- 防护：相关推荐**每批 2 个、逐 runloop 渲染、上限 20**，`_infoBuildGeneration` 防过期批次；评论行高预计算移到后台。修复后 `DETAIL_REBUILD_MS 16.6ms`、`max_main_wait 11ms`。

### 2.9 画质真相与原地复用内存
- 现象/事实：登录态 Route C 请求 `qn=80`，两样本实际 `quality=64`（720P），`durl=1/mp4/codecid:7`；单文件 MP4 只有 720P/360P。
- 防护：清晰度浮层仅列 720P/360P，禁止虚标 1080P/480P；自动连播用 `-loadVideoWithBVID:` 原地复用（停旧播、`invalidateToken`、`_routeGeneration++`、清 lists/images/HUD），`switch5` 峰值 66.7MB、增量 9.8MB、栈深 2/1、active=0。


## 3. v1.1.1 新增防回归
- **代理/流生命周期**：`PPVideoProxyConnection` 的 `LNKMediaStream` 回调改 `__weak self`，`finishOnce` 显式 `[_stream cancel]; _stream = nil;`；`LNKMediaStream` 完成/取消后清空全部回调 block。`v111` 断言 created==dealloc。
- **测速主线程**：`PPSettingsViewController` 的 `speedTestURL` completion 统一 `dispatch_async(main)` 后再动 UIKit，退页 `viewWillDisappear/dealloc` 取消。
- **切号隔离**：`PPCookieStore` 切换/匿名/删除/新增激活账号时主线程发 `PPAccountChangedNotification`；`activeAccountKey` 匿名态返回 `@anonymous`；动态/首页/我的监听并清空重载。
- **日志串行化/轮转**：`PPATLogAppend` 单一串行队列写入 `PiliPlusIOS6.log`；超 512KB 保留尾部；测试结束写独立 `PiliPlusIOS6.autotest.result` 标记，`autotest.sh` 优先核验，杜绝 DONE/summary 撕裂。
- **门禁加固**：verify 增加 control↔Info.plist 版本一致性、GATE1 全架构段、禁用符号 +WKWebView/NSProgress（`UICollectionView`/`UIActivityViewController` 为 iOS6 原生，禁止误加）。
