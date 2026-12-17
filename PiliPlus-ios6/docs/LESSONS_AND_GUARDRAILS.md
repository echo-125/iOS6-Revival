# LESSONS_AND_GUARDRAILS — iOS 6 门禁与防回归踩坑库

## 1. 五项硬门禁
| # | 门禁 | 要求 |
|---|---|---|
| 1 | Mach-O | 全部架构段均为 `ARM V7 EXECUTE PIE`（仅 armv7） |
| 2 | 最低系统/SDK | `LC_VERSION_MIN_IPHONEOS = 6.0`，`sdk 6.1` |
| 3 | 签名 | `ldid` 输出 `Hash choices=sha1` |
| 4 | 禁用符号 | `NSURLSession`、`MPRemoteCommandCenter`、`UIVisualEffectView`、`NSLayoutConstraint`、`CIQRCodeGenerator`、`UIAlertController`、`WKWebView`、`NSProgress` 计数全 0 |
| 5 | 包格式 | `.deb` 的 `data.tar.gz` 为 gzip；`ca-bundle.crt` 随包；`LegacyNetworkKit` 静态链接 |
- 额外：`ENABLE_AUTOTEST=0` 时无测试符号；`player_*` 图标/scrims/占位图/tab_selection 随包；`control` 与 `Info.plist` 版本一致（v1.2.0）。
- 资源门禁：`python scripts/make_assets.py` 生成后自动运行 `verify_fullscreen_glyphs()`，对 `@1x/@2x` 白/粉 `player_fullscreen_*` 校验四边中点 `alpha==0`、臂长/边长 25%–28%、透明缺口 ≥40%；`v120` 真机模式再次读取包内图标校验中点像素 alpha 非零计数为 0。

## 2. 防回归铁律（现象 → 根因 → 现行防护）

### 2.1 CURLSH 锁与 SSL 会话
- 现象：启用 CURLSH 后全部 HTTPS 请求卡 60–87s 后失败（动态 0、搜索 0、图片 -1）。
- 根因：DNS 锁非递归，libcurl 解析时嵌套加同一把锁 → 单网络线程自死锁；另 `SSL_SESSION` 跨每 handle 独立 `SSL_CTX` 复用会把握手挂死。
- 防护：`CURLSHOPT_LOCKFUNC/UNLOCKFUNC` 使用**递归** `pthread_mutex_t`（按 `curl_lock_data` 分槽）；只共享 `CURL_LOCK_DATA_DNS`，不共享 `SSL_SESSION`；`CURLMOPT_MAXCONNECTS=8`（`LegacyNetworkKit` 冻结在 `eb85009`）。

### 2.2 短 206 缓存响应 → `-12935`
- 现象：有缓存后播放/换线立即失败，AVPlayer 报 `NSURLErrorDomain -12935`。
- 根因：请求大 Range 时只返回已缓存的前 1MB 短 206；iOS 6 AVPlayer 不接受比请求范围短的 206。
- 防护：仅当缓存**完整覆盖请求 Range** 才本地回 206；否则走上游；只写“从块首连续”的字节；generation 防清空后回填。v1.2.0 缓存改造后此红线不变。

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
- 防护：`_wantsPlayback` + 2Hz 主线程看门狗（ReadyToPlay 且 rate<0.01 时重新 play）；`_playing` 跟随实际 rate；`handlePlayerEnd` 比较 current/duration，未接近末尾则忽略并恢复播放。**v1.2.0**：`_seeking` 期间看门狗跳过补 play；进入后台主动 pause 并清 `_wantsPlayback`。

### 2.6 动态 Opus `major.draw == NSNull` → SIGABRT
- 现象：登录后切动态页闪退（`EXC_CRASH (SIGABRT)`，回栈 `PPDynamicItem initWithDictionary:`）。
- 根因：真实 feed 的 `major.draw/archive` 可能为 `NSNull`，旧代码只判 `!= nil` 就 `objectForKey:`/遍历。
- 防护：`modules/author/dynamic/stat/major/archive/draw/opus/desc/items/pics` 全部 `isKindOfClass:` 校验；单条解析 `@try/@catch`，异常跳过并保留占位文本。

### 2.7 手势吞点击 / HUD 拦截
- 现象：播放页按钮点击无反应或点一下控制条立即消失。
- 根因：视频表面手势覆盖 UIButton；后加的 `PPPlayerStatusHUD` 全屏覆盖并拦截 hitTest。
- 防护：`gestureRecognizer:shouldReceiveTouch:` 遍历父链遇 `UIControl` 返回 NO；HUD 非错误态 `userInteractionEnabled=NO` 且 `pointInside` 返回 NO（触摸穿透），错误态才可点重试；`handlePlayerReady` 显式隐藏 HUD。**v1.2.0**：长按手势已删除，仅单击（显隐控制条）与双击（左/右 seek、中部播放暂停）。

### 2.8 相关推荐回填阻塞主线程
- 现象：播放中主线程最大等待 85–120ms。
- 根因：`rebuildInfoContent` 在异步回填时一次创建 40 个 `PPVideoRowCell`，实测 `DETAIL_REBUILD_MS 431.2ms`。
- 防护：相关推荐**每批 2 个、逐 runloop 渲染、上限 20**，`_infoBuildGeneration` 防过期批次；评论行高预计算移到后台。v1.2.0 复测 `DETAIL_REBUILD_MS 16.5ms`、`max_main_wait 2ms`。

### 2.9 画质真相与原地复用内存
- 现象/事实：登录态 Route C 请求 `qn=80`，两样本实际 `quality=64`（720P），`durl=1/mp4/codecid:7`；单文件 MP4 只有 720P/360P。
- 防护：清晰度浮层仅列 720P/360P，禁止虚标 1080P/480P；自动连播用 `-loadVideoWithBVID:` 原地复用（停旧播、`invalidateToken`、`_routeGeneration++`、清 lists/images/HUD、按新视频方向重排），v1.2.0 `switch5` 峰值 50.5 MB、Δ2→5 = 3.4 MB、栈深 2/1、active=0。

## 3. v1.1.1 新增防回归
- **代理/流生命周期**：`PPVideoProxyConnection` 的 `LNKMediaStream` 回调改 `__weak self`，`finishOnce` 显式 `[_stream cancel]; _stream = nil;`；`LNKMediaStream` 完成/取消后清空全部回调 block。`v111` 断言 created==dealloc。
- **测速主线程**：`PPSettingsViewController` 的 `speedTestURL` completion 统一 `dispatch_async(main)` 后再动 UIKit，退页 `viewWillDisappear/dealloc` 取消。
- **切号隔离**：`PPCookieStore` 切换/匿名/删除/新增激活账号时主线程发 `PPAccountChangedNotification`；`activeAccountKey` 匿名态返回 `@anonymous`；动态/首页/我的监听并清空重载。
- **日志串行化/轮转**：`PPATLogAppend` 单一串行队列写入 `PiliPlusIOS6.log`；超 512KB 保留尾部；测试结束写独立 `PiliPlusIOS6.autotest.result` 标记，`autotest.sh` 优先核验。
- **门禁加固**：verify 增加 control↔Info.plist 版本一致性、GATE1 全架构段、禁用符号 +WKWebView/NSProgress（`UICollectionView`/`UIActivityViewController` 为 iOS6 原生，禁止误加）。

## 4. v1.2.0 新增防回归
- **iOS 6 `UILabel` 默认白底 → 加载白块（Bug 2）**：`UILabel` 未显式设置 `backgroundColor` 时默认不透明白底；旧 `_statusOverlayLabel` 在 320×180 播放器上盖住 HUD 文案与 spinner。防护：删除 `_statusOverlayLabel`；`PPPlayerStatusHUD`/`PPLoadingOverlayView`/`PPStateFooterView` 的 label 与 spinner 显式 `clearColor`；HUD 半透明深色胶囊 + 自动测高 + spinner/文案 8pt 垂直间距；`v120` 断言播放器容器内所有 label 无白色/不透明背景、HUD label 显式 clear、spinner.maxY ≤ label.minY。
- **全屏图标闭合方块（Bug 2）**：旧 `fullscreen` 四角折线臂长 30% 边长，在 22px 下几乎连成封闭方框；LANCZOS 降采样振铃还会产生半透明鬼影边。防护：外折线距边 4%、臂长 26% 边长、线宽 8.5%、BOX 面积平均降采样；`verify_fullscreen_glyphs()` + `v120_fullscreen_icon_open_brackets` 双重像素校验。
- **iOS 6 `AVPlayerItem.tracks` 元素是 `AVPlayerItemTrack`（不是 `AVAssetTrack`）**：竖屏二次校验若直接遍历 `item.tracks` 调 `naturalSize` 会 SIGABRT（开发迭代中真实崩溃一次，崩溃点 `PPVideoDetailViewController -playerTrackIndicatesPortrait:`）。防护：仅取 `AVPlayerItemTrack.assetTrack`（`respondsToSelector` + `@try`），失败返回 NO 不影响 `dimension` 主判定。
- **加速缓存 I/O 队列积压抬升 RSS（Stage 1 159.5 MB 峰值）**：把磁盘写异步化后，代理线程对每条下行 chunk 无界 `dispatch_async`，AVPlayer 启动期大量乱序 Range 数据无法按连续前缀落盘却长期滞留队列。防护：`_queuedStoreBytes` 在途上限 1 MB + 入队前用 `_knownFileSizes` 过滤已封块/乱序块；超限丢弃不影响播放。实测 `bugfix` 峰值 74.1 MB、`switch5` Δ2→5 3.4 MB。
- **缓存锁内禁止磁盘 I/O**：`NSLock` 仅保护内存状态；所有目录枚举/读写/删除在 `com.piliplus.ios6.videoaccelcache.io` 串行队列；`setMaxDiskBytes:` 同步等待淘汰完成保证调用方立即可见；淘汰单次扫描 mtime 排序。
- **按频道排版迁移**：旧键 `PPLayoutDoubleColumn` 只读不写；新键 `PPLayoutDoubleColumn.<0..4>`；显式新值优先于旧键；非法通道返回 NO。
- **表情回退**：未命中表情码不得剥方括号；含下划线仅保留最后一个 `_` 之后的动作名（`[星瞳-表情包_好欸好欸]`→`[好欸好欸]`），否则原样 `[名称]`；已映射表情仍替换为 emoji（iOS 6 字体不支持的星平面码位仍剔除）。
- **头像零离屏**：头像统一走 `PPImageView -setAvatarURLString:diameter:`（CPU 预裁剪圆形 RGBA 位图、透明角）；禁止对头像 `PPImageView` 设置 `layer.cornerRadius/masksToBounds`；矩形封面允许 `masksToBounds=YES, cornerRadius=0`（无离屏）。
- **倍速/未读清理防回潮**：不得重新引入 `cycleSpeed:`/`_speedButton`/长按手势/`defaultSpeed`/“默认倍速”行；不得重新引入未读卡片与 `/x/msgfeed/unread` 调用；`v120` 与 `p1` 断言选择器/行/标题不存在。
