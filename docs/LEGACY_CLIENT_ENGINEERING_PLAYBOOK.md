# Legacy Client Engineering Playbook

> **从 `PiliPlus-ios6` v0.2 → v1.4.3 复盘的老机型客户端工程手册**（性能数据主体截至 v1.4.1；v1.4.3 修复 iOS 6 图标圆角遮罩）
>
> 适用对象：要在 **iOS 5–9 老 iPhone/iPad、旧版 Android 4–7、或低内存嵌入式 Linux 设备** 上做现代网络 / 媒体 / 原生 UI 客户端的开发者与 AI Agent。
>
> 主要实证来源：`PiliPlus-ios6`（iPhone 4s / iOS 6.1.3 / armv7 / A5 双核 / 512 MB / 320×480 pt@2x）的 `README.md`、`HANDOFF.md`、`docs/` 5 份文档，以及 `.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`、`.theos/evidence/v1.3.1/V1_3_1_PERF_REPORT.md`、`.theos/evidence/v1.4.0/DSH_FULL_REVIEW.md`、`.theos/evidence/v1.4.1/V1_4_1_REPORT.md`；底层网络库数据来自 `LegacyNetworkKit/README.md` 与 `REPORT.md`。

## 0. 使用说明与证据口径

- **只写有出处的数字**：本文所有性能数字都来自上列报告/日志；无法在归档日志中逐条复核、但属于项目过程记录的极少数数字（例如直播 playlist 临时走控制面时被封面队列拖到 9.6 s）会明确标注为「项目过程记录」，不与归档 A/B 数据混写。
- **不挑好看的说**：优化报告里未提升、波动、失败与主动回退的实验同样列出；这比只贴成功指标更有复用价值。
- **gitignored 证据路径用行内代码**：`.theos/evidence/...`、`packages/...` 是本地证据/产物，不随 Git 分发；可长期引用的内容已写入受版本控制的 `PiliPlus-ios6/docs/` 与 `LegacyNetworkKit/REPORT.md`。
- **安全红线**：不把真实 Cookie、Token、密码、SSH 凭据、账号文件内容或真实设备地址写进文档、日志与提交。

### 六模块速查

| 模块 | 主题 | 一句话结论 |
| :--- | :--- | :--- |
| 1 | 现代 HTTPS 网络层与通道隔离 | 静态 OpenSSL + libcurl 绕开系统 TLS 1.0；**一条网络线程只服务一类流量**。 |
| 2 | AVPlayer + 本地回环 HTTP 代理 | 点播与直播都让 AVPlayer 只看见 `127.0.0.1`；206 永不截断，直播 seed 只能消费一次。 |
| 3 | 512 MB / 双核性能方法论 | 先基线、以空间换时间、必带安全阀；3 轮中位数 A/B，诚实记录回退。 |
| 4 | iOS 6 UI 与隐蔽系统坑 | 纯 Frame + 预渲染位图；`UILabel` 白底、cell 复用闭包、SpringBoard 图标缓存都要专门防。 |
| 5 | 双模式门禁 + 真机自动化 | `ENABLE_AUTOTEST=0/1` 物理隔离；五项硬门禁 + 扩展门禁；CrashReporter 差量为 0。 |
| 6 | 跨老机型迁移对照表 | 回环代理、通道隔离、预渲染、安全阀、先探针后 UI、双模式门禁可平移；播放器/解码栈需替换。 |

---

## 1. 老系统现代 HTTPS 网络层实战（LegacyNetworkKit 与通道隔离）

### 1.1 为什么必须静态编入现代 OpenSSL + libcurl

iOS 6 设备自带的 OpenSSL 是 `0.9.8zg`（2015），系统网络栈只支持到 TLS 1.0。真机实测四个现代 HTTPS 站点在系统栈下全部握手失败：

```text
api.met.no          tlsv1 alert protocol version
wttr.in             tlsv1 alert protocol version
api.weather.gov     tlsv1 alert protocol version
api.open-meteo.com  tlsv1 alert protocol version
```

[LegacyNetworkKit](../LegacyNetworkKit/README.md) 的做法是：把 **OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2** 全部静态链接进 App，运行时只依赖系统 dylib。静态库合计 6,985 KB（`libcrypto.a` 4,880 KB / `libssl.a` 1,136 KB / `libcurl.a` 892 KB / `libz.a` 75 KB），但链接器只拉取被引用的目标文件，实际二进制净增约 **2 MB**。真机验收 21 项（13 项核心 + 8 项 Weather 业务接入）全通；`example.com` HTTPS GET 实测 `status=200 tls=948ms`；100 次请求 `ok=100 fail=0 rssDelta=4KB`。

**强制 `Accept-Encoding: gzip`，禁 `br`**：

- 本库未编入 Brotli（也没有 nghttp2，`CURL_VERSION_HTTP2=0`），响应头只能声明 `gzip`；如果照抄现代客户端的 `br`，服务端可能返回无法解码的 Brotli 流。
- 媒体流请求使用 `identity`（避免中间层压缩破坏 Range 字节偏移），API JSON 使用 `gzip`。
- CA bundle（113 张根证书，189,475 字节）必须随 `.app` 打包；TLS 校验永远开启，没有任何关闭开关；重定向手动跟随，每一跳用新 handle 重新校验，跨源剥离 `Authorization` / `Cookie` / `Origin` / `Referer`。

**接入方式**：通过 `LegacyNetworkKit.mk` 引入 `LNK_FILES` / `LNK_CFLAGS` / `LNK_LDFLAGS`，并在 `before-all` 把 `resources/ca-bundle.crt` 拷进 `Resources/`。iOS 6 上系统 `NSURLConnection` 仍可用于兼容旧接口，但现代 TLS 站点必须走 LNK。

### 1.2 `CURLSH` DNS 共享必须配递归锁

`LNKClient` 是「单网络线程 + `curl_multi` 事件循环」。启用 `CURLSH` 共享 DNS 缓存时踩过两次真坑：

1. **非递归锁自死锁**：`CURLSH` 的 lock/unlock 回调在同一个线程内可能重入，普通 `pthread_mutex_t` 会把 HTTPS 请求永久卡死。修复：使用**递归锁**（`PTHREAD_MUTEX_RECURSIVE`），且**只共享 `CURL_LOCK_DATA_DNS`**，不共享连接/SSL 会话。
2. **`CURLOPT_PRIVATE` 缺失导致完成事件不可见**：`curl_multi_info_read` 靠 `CURLOPT_PRIVATE` 取回 transfer 指针；缺失时 `t` 恒为 nil，泵循环空转到超时，表现为「请求 opened 但从不 complete」。这是 LNK 早期最有价值的一次排障。

现行配置：`CURLMOPT_MAXCONNECTS=8`；`CURLSH` 只共享 DNS；共享锁为递归锁。`LegacyNetworkKit` 已冻结在 **`eb85009`**，PiliPlus v1.3.0 → v1.4.1 全程零改动。

### 1.3 跨 `SSL_CTX` 复用 `SSL_SESSION` 的卡死教训

在 OpenSSL 3.5.8 上，试图把 `SSL_SESSION` 缓存起来跨独立 `SSL_CTX` 复用时，存在握手卡死风险；而每个 handle 本来就是独立 `SSL_CTX`。结论：**不启用跨 `SSL_CTX` 的 `SSL_SESSION` 复用**，不拿稳定性冒险。需要复用的是 DNS 结果，不是 TLS 会话。

### 1.4 共享 `X509_STORE` 无显著收益（主动放弃）

v1.3.0 做过「每 `LNKClient` 共享 `X509_STORE`」的真机微基准：

| 场景 | 基线 P50 | 共享 `X509_STORE` | 结论 |
| :--- | ---: | ---: | :--- |
| API 纯握手 | 43.8 ms | 44.8 ms | 无收益，反而略慢 |
| 图片握手 | 43.0 ms | 44.9 ms | 无收益，反而略慢 |

完整回退，`LegacyNetworkKit` 保持 `eb85009`。这条实验被写入「已证伪清单」，后续不得仅凭理论优势重新引入。

### 1.5 网络通道隔离原则（控制面 / 点播 / 直播）

**根因**：`LNKClient` 一个实例只有一条网络线程；`curl_multi` 虽然并发传输，但 TLS 解密、数据拷贝与回调都在该线程串行执行。把不同性质的流量塞进同一个 client，会让「小请求」排在「大分片 / 大图」后面。

**现行三通道**（PiliPlus v1.4.1）：

| 通道 | 承载 | 说明 |
| :--- | :--- | :--- |
| `_controlClient` | API JSON + 封面图 | 小请求、控制面；图片请求不注入 Cookie |
| `_mediaClient` | 点播代理分片 + 2 MB 头部预取 | 大流量点播媒体 |
| `_liveClient` | 直播 playlist + `.ts` 分片 | 独立线程，不与点播预取争抢 |

**项目过程记录**：在 v1.4.0 的通道实验中，把直播 playlist 临时放回控制面（与封面队列共用 `_controlClient`）时，曾出现被封面队列拖到 **9.6 s** 的记录（过程记录，未单独归档为 A/B 日志）；这直接促成「直播必须独立网络线程」的判断。

**归档 A/B 证据**（v1.4.1 真机，各 3 轮 `live_poc` × 3 房 = 9 个样本，`ab_baseline_*` vs `ab_liveclient_*`）：

| 指标 | 基线（共享 `_mediaClient`） | 独立 `_liveClient` | 变化 |
| :--- | ---: | ---: | ---: |
| `warm_ms` 中位数 | 6,641 ms | 5,254 ms | −20.9% |
| `first_m3u8` 中位数 | 6,944 ms | 5,833 ms | −16.0% |
| **`ReadyToPlay` 中位数** | **9,910 ms** | **7,214 ms** | **−27.2%** |
| `ReadyToPlay` 区间 | 2,452–13,778 ms | 1,822–12,387 ms | 上下界收窄 |
| 60 s 稳态 `stalls` | 0 / 0 / 2（1 次自恢复） | 0 / 0 / 0 | 归零 |
| 主线程最大等待 | 8.5 / 1.4 / 1.7 ms | 8.0 / 1.2 / 2.6 ms | 持平 |
| RSS 60 s 增量 | −0.3 / −0.1 / −0.1 MB | +11.8 / −0.2 / −0.1 MB | 增量 ≤1.8 MB（首轮含启动分配） |
| CrashReporter 新增 | 0 | 0 | 0 |

**保留判据**：中位数明确正收益 + 波动区间收窄 + 稳态卡顿归零 + RSS 可控 + 零崩溃。保留 `/var/mobile/piliplus_liveclient.off` 作为一键回退开关（文件存在即回落到共享 media client），便于复测与紧急回滚。

**可复用规则**：

- 新增媒体类 App 时，至少拆「控制面」与「媒体面」两个 `LNKClient`；同时存在直播/长连接/大文件预取时，再拆第三条专用通道。
- 不要用「curl_multi 会并发」来安慰自己：单线程上的 TLS 解密与回调仍然是串行的。
- 任何性能改动都带 A/B 开关，并把开关路径写进文档与自测。

---

## 2. 原生 `AVPlayer` + 本地回环 HTTP 代理架构（点播 MP4 & 直播 HLS）

### 2.1 为什么老系统媒体必须走 `127.0.0.1` 回环代理

iOS 6 的 `AVPlayer` 不会替你做现代 TLS、自定义 `Referer`/`User-Agent`、CDN 容灾、Range 缓存、请求生命周期管理。让 AVPlayer 直接访问上游会同时失去这些能力。PiliPlus 的做法是：

```text
AVPlayer ──HTTP──> 127.0.0.1:<随机端口> ──LNK/OpenSSL──> 上游 HTTPS CDN
                     │
                     ├─ 点播：Range 解析 + 完整 206 + 缓存前缀续流 + 多候选容灾
                     └─ 直播：m3u8 实时重写 + 64 条滑动窗口 + .ts 零落盘直通
```

代理接管了 TLS/Header/容灾/缓存/生命周期，AVPlayer 只面对本机 HTTP。**代价**：必须严守 HTTP Range 语义与连接生命周期，否则 AVPlayer 会用 `-12935`、`-11819` 等错误惩罚你。

### 2.2 点播 MP4 铁律

#### 协议与格式边界

- 只接受 **单文件 H.264（`codecid=7`）+ AAC 的 `.mp4`**，且 `durl.count == 1`；拒绝 FLV / DASH / HEVC / AV1 / 多段 durl。
- B 站单文件 MP4 只有 **360P（`qn=16`）与 720P（`qn=64`）** 两档可用；不要向用户承诺 1080P。默认 360P，可切 720P。
- 请求头：媒体流 `Accept-Encoding: identity` + `Referer` + 桌面 Safari UA；图片域（`hdslb.com`/`biliimg.com`）不注入 Cookie。

#### 206 绝不截断 Range（防 `-12935`）

- **只有完整覆盖请求 Range 且 `servedLength == requested && cacheEnd < total` 时才回本地 206**；否则一律走上游。
- 只写「从块首开始连续」的字节；乱序块只登记大小，不参与前缀覆盖计算。
- 代理续流（v1.3.1）：当 AVPlayer 请求完整声明的 Range 且本地已有缓存前缀（完整覆盖，或前缀 ≥128 KB 且过半）时，先回**完整请求 Range** 的 `206` 头（`Content-Length` / `Content-Range: bytes start-end/total` 按完整请求声明），立即发送缓存前缀，再从 `start+served` 发起上游 `Range: bytes=(start+served)-end` 无缝续传。**永远不能把 206 的 Content-Length 截成「只发前缀」。**
- 前缀太小（<128 KB 且未过半）直接走上游，避免多一次无谓的 continuation Range。

#### 无正文响应必须 `Content-Length: 0`

- `416` / `204` / `HEAD` 由 `writeHeadersForResponse:noBody:` 统一写 `Content-Length: 0`；`HEAD` 保留真实长度；`416` 回填 `Content-Range: bytes */total`。否则 AVPlayer 会等待一个永远不会来的正文。

#### 连接与生命周期

- 回环监听 socket 与 accept 后的连接都设置 `TCP_NODELAY=1`，避免小响应头被 Nagle 延迟。
- `SO_NOSIGPIPE` + `EPIPE` 走发送失败路径，禁止 SIGPIPE 杀进程。
- POSIX fd 引用计数（`_fdUsers` + `_fdCloseRequested`）：所有 `send/recv` 都经 `acquireFD/releaseFD`，`dealloc` 与 `releaseFD` 双保险。
- **回环 Keep-Alive 实测负收益**：客户端复用连接后，AVPlayer 的 Range 序列反而增加，切集恶化到 **6,392.6 ms（约 6.39 s）**；已回退为 `Connection: close`。不要因为「HTTP/1.1 应该 Keep-Alive」就重走这条路。
- **容灾时 `resetPlayerInstance` 防 `-11819`**：旧 `AVPlayer`/item 失败状态会粘连，重试前必须 `resetPlayerInstance` + 重建 layer，并用 `_routeGeneration` 隔离迟到回调。健康路径则复用 `replaceCurrentItem`，只有容灾路径重建实例。
- 播放器看门狗 2 Hz 检查 `_wantsPlayback`；`_seeking` 期间跳过补 play；进后台主动 `pause` 并清 `_wantsPlayback`；`handlePlayerEnd` 比较 current/duration 防误判。

#### iOS 6 AVPlayer 的两个 API 陷阱

1. **`AVPlayerItem.tracks` 的元素是 `AVPlayerItemTrack`**，不是 `AVAssetTrack`。要判断竖屏视频，必须取 `track.assetTrack` 的 `naturalSize` + `preferredTransform` 做二次校验，并加 `@try`；直接当 `AVAssetTrack` 用会崩。
2. **iOS 6 SDK 的 `AVPlayer` 没有 `volume` / `muted` 属性**（iOS 7+ 才有）。写 `player.volume = 0` 直接编译失败；静音/销毁统一用 `pause + rate=0 + replaceCurrentItemWithPlayerItem:nil`。

### 2.3 只读直播 HLS 铁律

#### 先跑协议探针，再写 UI

v1.4.0 直播立项时先做 10 个真实在线房间的协议探针（`live_probe`，commit `15be2ca`）：

- 匿名 AppSign feed 能拿到 10 个真实在线房间；
- `ts+avc` 在 web / h5 两个平台 **10/10 命中**；
- media playlist 是纯 MPEG-TS（**无 `EXT-X-MAP`**），分片以 **`0x47`** 同步字节开头，返回 `video/MP2T`；
- **UA 必需，Referer 非必需**；
- 结论：走 **Branch A（http_hls + ts + avc）**，不碰 DASH/FLV。

**规则**：先证明「真实房间能拿到什么容器/编码/分片结构」，再写播放页 UI。否则 UI 写完才发现协议不匹配，返工成本最高。

#### 起播与画质

- 进入播放页 `t=0` 同时发起 `getRoomPlayInfo` 与 `getH5InfoByRoom`；`viewDidAppear` 只在无进行中请求时补启动。
- 清晰度只在服务端真实给出的 `accept_qn` 内选择。实测 `ts+avc` 的 `accept_qn` 只有 `[250, 400, 10000]`；请求 `qn=80/150` 会被服务端归一到 250 档。因此「最低画质」= `min(accept_qn)`（实际为 250 超清），指定档不可用时向下降级；不伪造更低码率。
- 冷起播：`url_info` 最多 3 个 CDN 节点各 **3 s** 预算快速切换，全失败后再给首节点一次 **12 s** 宽限；把最坏 27.2 s 的单节点卡死压到 <13 s。终轮 3 房 `ReadyToPlay` 中位数 **13.3 s → 7.9 s**（2.9 / 7.9 / 12.1 s）。
- 容灾索引必须传递：`startPlaybackWithQN:preferredCDNIndex:` 从指定索引环绕探测；failover 递增后的索引必须传入起播流程，不能只在错误回调里改 `_cdnIndex` 而流程又从 0 开始。

#### `.m3u8` 实时重写 + 64 条滑动窗口 + `.ts` 零落盘

- 本地入口：`127.0.0.1:<随机端口>/live/<32hex token>/index.m3u8`。
- 代理拉取上游 media playlist，实时重写为本地分片 URL（`sN.ts`）；映射表是 **64 条滑动窗口**，token TTL 1 h；退出/切后台后连接与映射表在 **100 ms 级**归零。
- `.ts` 分片流式直通：`Content-Length` 原样透传，`TCP_NODELAY=1`，**绝不写点播磁盘缓存**（退出后点播缓存字节数必须不变）。
- `seedPlaylistCache` 让 AVPlayer 的第一个 `index.m3u8` 由内存直出，减少一次上游往返；seed TTL 10 s，且**严格一次性消费**。

#### 消除声音延音/回声：根因与完整方案

用户反馈直播有轻微延音/回声，根因是两处叠加：

1. **seed playlist 消费后未严格作废**：并发/二次刷新把同一窗口的 `index.m3u8` 再次回给 AVPlayer，iOS 6 AVPlayer 会重播已播音频帧；
2. **旧 prepare 回调晚到**：起播/重连/切清晰度/容灾换节点时，旧的异步回调可能再拉起已停 item，形成两个音频源。

修复（四条同时生效）：

- `takeSeededPlaylistForToken:` **原子取走并立即置空**；自测断言 `seed_hits == 1`（第二次请求必须回上游或失效，不能重放 seed）。
- 全进程只允许 **1 个 `AVPlayer`**（`PPPlayerController` 唯一持有）；每次 prepare 前先 `stop`：`pause + rate=0 + replaceCurrentItemWithPlayerItem:nil` + 移除 KVO/通知；自测断言 `avplayer_layers=1`。
- `_startGeneration` 世代号拦截所有迟到回调（旧起播/旧容灾/旧切清晰度一律丢弃）。
- 解析 `#EXT-X-MEDIA-SEQUENCE:` 做**单调性监控**：回退只累加 `playlistSequenceRegressionCount` 并记录 `LIVE_PROXY_SEQ_REGRESS`，不重播旧窗口；自测断言 `seq_regress=0`。

#### 直播侧的其他硬教训

- **cell 复用把 `indexPath` 捕获进点击闭包 = 点错房间**：`PPLiveRoomGridCell` 曾在 cell 创建时绑定行号，复用后旧行号残留。规则：`cellForRow` 每次配置都用**当前** `indexPath` 重绑闭包；真机固化左卡 / 右卡 / 单列三条 `roomID + 标题` 一致性断言。
- **`second/getList` 对请求头敏感**：缺 `buvid / fp_local / fp_remote / session_id` 时返回 `-352` 风控；App 签名接口必须带完整 App 头（Cookie 里的 `buvid3` 也要带上）。
- **`area_entrance_v3` 条目可能 id 全 0**：必须按名称回查 `getAreaList` 补 `area_v2_id / parent_id`，否则退化成全网混合列表。
- **TabBar 遮挡**：直播二级页的列表要按真实 TabBar 可见性设 `contentInset.bottom`（根页常用 49 pt），并在 `viewWillAppear` / `viewDidAppear` / `viewDidLayoutSubviews` 更新；只写 `hidesBottomBarWhenPushed = YES` 不一定生效（应设在 `-init`，且根控制器状态机可能覆盖）。
- **稳态验收口径**（60 s）：`stalls=0 recovered=0 unrecovered=0`、`max_main_wait_ms=3.1`、RSS 43.5–43.6 MB 走平、映射表峰值 18（上限 64）、退出 `active=0 live=0 map=0`、点播缓存零增长。
- **首片 `.ts` 预取 `hits=0`**：实现并真机实测后按「有收益即留」原则删除，不留死代码（见 §3.1）。
---

## 3. 512 MB RAM / 双核老机型的性能优化方法论

### 3.1 先基线、以空间换时间、必带安全阀

**流程纪律**：

1. **先基线**：在隔离 worktree 的旧提交上只移植同一套 `perf` 驱动，确认基线数据；不要拿「记忆中的数字」当基线。
2. **同一候选二进制跑 3 轮取中位数**：3 轮都通过 `17/17` 断言才纳入统计；不择优挑选单轮。
3. **测量口径固定**：30 张真实图片（10 单列 + 10 双列 + 10 头像）冷加载 → 清内存测磁盘热 → 双列首页首屏 6 张体感 → 360P/720P 各冷/热起播 → 37 s Seek → 原生立即切集 → 观看 4 秒后预测式切集 → 内存警告释放。
4. **先加观测，再改代码**：`view/playurl/prepare/proxy_req/ready` 分段打点，避免把网络波动误判成代码收益。
5. **有收益才留，无收益回退并删死代码**；把负收益实验写进「证伪清单」。

#### 关键实测收益（3 轮中位数，除注明外）

| 指标 | 基线 | 优化后 | 变化 | 来源 |
| :--- | ---: | ---: | ---: | :--- |
| 图片冷前 6 张 | 1,539.9 ms（v1.2.1） | 1,160.3 ms（v1.3.0） | −24.6% | v1.3.0 |
| 图片冷前 6 张 | 1,032.2 ms（v1.3.0 基线） | **745.2 ms**（v1.3.1） | **−27.8%** | v1.3.1 |
| 双列首页首屏 6 张 | 1,685.8 ms | **1,459.3 ms** | **−13.4%** | v1.3.1 |
| 图片冷主线程累计 | 145.5 ms | 22.8 ms | **−84.3%** | v1.3.0 |
| 图片磁盘热主线程累计 | 159.4 ms | 23.6 ms | **−85.2%** | v1.3.0 |
| 平均单张字节 | 10,964 B | 9,631 B | **−12.2%** | v1.3.0 |
| 360P 冷 `playurl` 完成 | 540.0 ms | 315.5 ms | **−41.5%** | v1.3.0 |
| 360P 热 `playurl` 完成 | 331.1 ms | 28.2 ms | **−91.5%** | v1.3.0 |
| 360P 热起播 | 1,253.6 ms | 834.3 ms | **−33.4%** | v1.3.0 |
| 360P 冷起播 | 1,889.5 ms | 1,627.7 ms | **−13.9%** | v1.3.1 |
| 观看 4 s 后预测切集 | 3,975.6 ms | **1,825.2 ms** | **−54.1%** | v1.3.1 |
| 内存警告后 RSS | 62.9 MB | **55.9 MB** | **−7.0 MB** | v1.3.1 |

> 同期如实记录、**没有稳定提升**的项：v1.3.0 360P 冷起播 1,789.4→1,906.0 ms（+6.5%）、720P 冷起播 1,515.5→1,698.7 ms（+12.1%）；v1.3.1 720P 冷起播 1,554.1→2,450.2 ms（+57.6%，当轮 CDN prepare→ready 明显变慢）、720P 热起播 898.7→1,212.6 ms（+34.9%）、原生立即切集 3,650.6→4,743.8 ms（无预取窗口 + CDN 503/慢节点）。报告没有把这些包装成收益。

### 3.2 诚实证伪清单（已回退，禁止仅凭理论重走）

| 实验 | 真机实测 | 处理 |
| :--- | :--- | :--- |
| 每 `LNKClient` 共享 `X509_STORE` | API 纯握手 P50 43.8→44.8 ms；图片 43.0→44.9 ms | 无收益，完整回退 |
| `SSL_SESSION` 跨独立 `SSL_CTX` 复用 | 历史卡死风险；且 CA 实验无收益 | 不启用，不冒险 |
| HTTP/2 | curl 8.23.0 `features=0x5028020d`，`CURL_VERSION_HTTP2=0` | 无可测路径，放弃 |
| 图片 Host 归一（i0/i1/i2） | 30/30 HTTP 200；20 对仅 11 对字节一致；总耗时 1,246.6 vs 1,241.4 ms | 无显著收益，恢复原 Host |
| 回环代理 Keep-Alive | 连接可复用但 Range 序列增加，切集 **6,392.6 ms（约 6.39 s）** | 回退 `Connection: close` |
| 全局 4 并发限流 | 前 6 张改善，但 30 张总耗时 2,954.1 ms | 移除网络信号量 |
| 全局 6 并发限流 | 30 张总耗时 1,799.3 ms，仍差于不限流 | 移除网络信号量，保留视图队列 |
| 4 MB 头部预取 | 预取完成过慢，watch4 切集退化到 3,507 ms | 回退 2 MB |
| 起播前并发 2 MB 预取 | 抢占媒体网络线程，720P 冷起播退化到 3,263 ms | 移到 `ReadyToPlay` 之后 |
| 图片小文件 `mapped I/O` | 磁盘热 30 张由约 224 ms 升至 551 ms（页错误/波动） | 恢复普通读取 |
| `kCGImageSourceShouldCache` 直接解码 | 总耗时较快，但主线程约 4.5 ms/张 | 不采用；保留后台位图展开 |
| `ShouldCache + 位图复制` | 热缓存 372.5 ms，仍不如既有路径 | 不采用 |
| 首片 `.ts` 内存预流 | `prefetch_hits=0`（AVPlayer 与预取同时起跑，预取不可能更早） | 删除实现与代码，不留死代码 |
| CDN 健康记忆 / 连接池 / 启动预热 | 基线未剖出确定性收益点 | 不堆未验证代码 |

### 3.3 异步队列无界积压导致的内存雪崩（v1.2.0 教训）

**现象**：`PPVideoAccelCache` 把乱序到达的大 Range 块无界 `dispatch_async` 到磁盘队列，块在内存中排队；曾把 RSS 推高到 **159.5 MB**。

**根因**：没有在途字节上限；乱序/已封块重复入队；淘汰时逐块全目录枚举（O(n²) 磁盘扫描）；磁盘 I/O 与全局 `NSLock` 耦合。

**修复**：

- 锁内按 `_knownFileSizes` 过滤已封/乱序块，只接受连续可推进前缀的块；
- 在途写入积压设上限：v1.2.0 为 **1 MB**，v1.3.1 引入 24 MB RAM LRU 后为 **2 MB**（`_queuedStoreBytes`）；
- `_cachedBytes` 增量记账，只有超限才淘汰；淘汰时单次扫描按 mtime 排序；
- 所有磁盘 I/O 移到私有串行队列，`NSLock` 内零磁盘 I/O；
- 结果：`bugfix` 峰值 RSS 从 159.5 MB 压回 **74.1 MB（−85.4 MB）**；后续 `switch5` 峰值 54.2 MB（v1.2.1）→ 48.1 MB（v1.3.1），`delta2to5` 4.6 → 9.1 MB（均在新预算内），`active=0`。

**可复用规则**：任何「生产者快、消费者慢」的内存队列都必须有**字节级在途上限**；锁只保护内存状态，绝不包磁盘 I/O；淘汰算法不能放进热路径。

### 3.4 图片全链路加速

1. **按 Retina 真实显示尺寸请求 + 75q**：单列 120×72 pt 请求 `@240w_150h_1c_75q`；双列 148×92 pt 请求 `@300w_188h_1c_75q`；动态 320×180、头像 96/160、查看器 640。平均单张字节 −12.2%。
2. **后台 ImageIO 位图展开**：`CGImageSourceCreateImageAtIndex` + 位图上下文在后台队列完成，主线程只贴图；主线程单张 4.85→0.76 ms（−84.3%），磁盘热 5.31→0.79 ms（−85.1%）。仅 `UIImage imageWithData:` 不等于已解码。
3. **48 MB 图片内存池**：按 `CGImageGetWidth × Height × 4` 的真实解码字节 O(1) 增量记账，最多 300 项；单张超池容量直接不入池；淘汰允许清空到 0。
4. **10 下载并发 + 3 ImageIO 解码并发双队列**：下载等待与解码分离，不再让「等网络的槽位」占满解码并发；视图复用先 `cancel`。
5. **去重与防过期**：in-flight URL 去重（预取与可见 cell 共用）；回调同时核对 URL、头像直径与 `_requestGeneration`；JSON 返回与滚屏前瞻低优先级预取。
6. **`NSCondition` 替代 `usleep(15000)` 轮询**：旧实现等待同一 URL 的 in-flight 下载时，每 15 ms 自旋最长 5 s，占用下载队列槽位并空转 CPU；v1.4.1 改为 `waitForInFlightURL:timeout:cancelled:`（0.25 s 分片检查取消），owner 完成/取消/内存警告时广播唤醒。
7. **磁盘淘汰节流**：目录重扫至少间隔 2 s，避免写入风暴期逐张全扫。
8. **内存警告**：图片池、视频 RAM、预取队列全部清空/取消，并 `malloc_zone_pressure_relief`；实测图片 RAM 8.60→0 MB、视频 RAM 6.29→0 MB、RSS 62.9→55.9 MB（−7.0 MB）。

### 3.5 视频提速

1. **列表透传 `aid + cid`**：详情页 `t=0` 并行 `/view` 与 `playurl`；缺 cid 的 URL Scheme 等入口保留串行回退；并行结果只在 cid/qn 与当前分 P 匹配时消费。
2. **`playurl` 内存缓存 600 s**：键 = `bvid + cid + 请求 qn + activeAccountKey`（匿名 `@anonymous`）；最多 32 项、修剪到 24 项；只缓存至少一条可播放单文件 MP4；任何播放失败立即失效对应项，禁止跨账号/画质复用 403/410 签名 URL。
3. **24 MB 视频 RAM LRU**：256 KB 分块、256 KB 对齐、每 key 顺序接收上限 4 MB；磁盘层仍守 256 MB 上限、增量 `_cachedBytes`、私有串行 I/O 与 2 MB 在途上限。
4. **2 MB 头部预取 + 完整 206 无缝续流**：只在当前视频 `ReadyToPlay` 之后触发；预测下一 P / 首条相关推荐；退出详情 / Seek / 失败 / 内存警告立即取消；关闭自动连播时只解析 `playurl`，不预拉头部。观看 4 s 后切集 3,975.6→1,825.2 ms（−54.1%）。
5. **原生立即切集不是胜利**：切前没有预取窗口时，受 CDN 首字节与多段 Range 影响，v1.3.1 中位数 3,650.6→4,743.8 ms，未达 1.2 s 目标；不把 CDN 波动写成优化成功。

### 3.6 并发与内存硬安全阀

- **POSIX fd 引用计数**：`_fdUsers` + `_fdCloseRequested`；`send/recv` 前 `acquireFD`、后 `releaseFD`；`dealloc` 双保险。
- **`SO_NOSIGPIPE` + `EPIPE`**：对端提前断开不能让进程被 SIGPIPE 杀死。
- **工作线程显式 256 KB 栈**：代理 accept 后的每连接线程默认栈在 512 MB 设备上是隐性压力；v1.4.1 两个代理工作线程统一 `setStackSize:256*1024`。
- **会话表上限**：点播代理会话表上限 32，按最早 key 淘汰；注册时清理过期会话；直播 token TTL 1 h，退出即失效。
- **看门狗挂 `NSRunLoopCommonModes`**：`scheduledTimer` 默认只挂 `NSDefaultRunLoopMode`，滚动（`UITrackingRunLoopMode`）时不会触发；改为 `timerWithTimeInterval:` + `NSRunLoopCommonModes`。
- **锁内不做磁盘 I/O**：`cachedDataForMediaKey:` 补 `onIOQueue` 分支，消除 IO 队列内 `dispatch_sync` 自锁风险。
- **全站内存警告**：`PPAppDelegate` 与所有控制器 `didReceiveMemoryWarning` 立即清空图片池、视频 RAM、取消预取并释放堆内存；内存警告还会广播唤醒 `NSCondition` 等待者。
- **日志上限**：应用日志超过 1 MB 即截断重写，避免长跑把 `/var/mobile` 写满。

---

## 4. iOS 6 UI、交互与隐蔽系统坑清单

### 4.1 纯 Frame 布局 + 零滚动区离屏渲染

- 画布 320×480 pt，**纯 Frame + `autoresizingMask`**，零 Auto Layout；列表使用固定行高（`rowHeight`），不实现昂贵的逐行高度计算。
- **零离屏渲染**：滚动列表/标签/微标禁止 `layer.cornerRadius + masksToBounds`、禁止 layer 阴影/模糊；圆角与渐变全部由 `scripts/make_assets.py` 用 **Pillow 4× 超采样 + LANCZOS** 预渲染成可拉伸 PNG（@1x + @2x），运行时只贴图。
- **头像**：`PPImageCache` 在后台把方形头像预裁剪成圆形位图；矩形封面保留普通直角（`masksToBounds=YES, cornerRadius=0`）。真机审计搜索页 459 个自绘视图，`cornerRadius+masksToBounds` = **0**。
- **预渲染资产门禁**：v1.3.2 搜索页 12 组 @1x+@2x；v1.4.0 直播 4 组 @1x+@2x；`verify.sh` 缺一即失败。图标由 4× 超采样生成，输出不透明 RGB 的 57/114/29/58 四尺寸。
- **iOS 6 plain `UITableView` section footer 陷阱**：曾用 `heightForFooterInSection=10` + 灰色 footer 做卡片间距，真机发现 footer 会吸底/错位，形成横贯屏幕、盖住文字的灰条。修复：**footer 高度恒 0**，10 pt 间距放进下一块 header 顶部透明条（header 总高 54 = 10 + 44）。若未来调间距，只改 header，不加 footer。

### 4.2 经典 iOS 6 运行时陷阱（现象 → 根因 → 规则）

| # | 现象 | 根因 | 规则 / 防护 |
| :--- | :--- | :--- | :--- |
| 1 | 加载 HUD 出现白色块 | **`UILabel` 默认白底且不透明**；`clearColor` 背景的容器里放了未设背景的 label | 所有浮层/遮罩/播放器 HUD 的 label 显式 `backgroundColor = [UIColor clearColor]`；自测断言无白块 |
| 2 | 无顶栏页面内容被状态栏压住或上方多 20 pt 空白 | iOS 6 无导航栏时 **`y=0` 已在状态栏下方**（不是屏幕最顶） | 4 个 Tab 根页与视频详情页隐藏导航栏后直接从 y=0 起排；不要额外加 20 pt |
| 3 | 双列卡片点 A 打开 B | `UITableViewCell` 复用，点击闭包在 cell 创建时捕获了旧 `indexPath` | `cellForRow` 每次配置都用**当前**行号重绑闭包；自测固化左卡/右卡/单列 `roomID + 标题` 一致性 |
| 4 | 点清晰度菜单没反应 | `PPQualityMenuView` 只被 window/overlay 强持有；`rowTapped:` 先 `removeFromSuperview` 导致对象释放，随后读 `self.onSelect` 为 nil | 方法入口先 `keepAlive = self`，把回调 copy 到强局部变量，再移除自身并执行回调；宿主强属性持有弹层，`onDismiss` 清理 |
| 5 | 需要弹菜单却编译/运行失败 | iOS 6 没有 `UIAlertController` | 用 `UIActionSheet` / `UIAlertView`；设置页直播画质选择即用 `UIActionSheet` |
| 6 | 文本出现豆腐块 / 方框 | iOS 6 内置 Apple Color Emoji 只覆盖旧 Unicode 版本，**Unicode 7+ 新 Emoji 无字形**；部分符号字体（如 Menlo）也不存在 | 不依赖新 Emoji 做 UI；PiliPlus 在解析层剥离 B 站表情码（`PPCleanCommentMessage`），评论原样渲染文本，不引入 emoji 映射/贴图；图标一律预渲染 PNG；`fontWithName:` 必须带系统字体兜底 |
| 7 | 列表最后一行被 TabBar 遮住 | 根控制器/二级页 `contentInset.bottom` 未加，或 `hidesBottomBarWhenPushed` 设置时机不对 | 根页滚动视图 `contentInset.bottom = 49`；二级页按真实 TabBar 可见性动态设 inset；`hidesBottomBarWhenPushed = YES` 放在 `-init` |
| 8 | 竖屏视频被当横屏 / 播放器属性编译失败 | iOS 6 `AVPlayerItem.tracks` 元素是 `AVPlayerItemTrack`；`AVPlayer` 没有 `volume`/`muted` | 取 `track.assetTrack` 的 `naturalSize`+`preferredTransform` 二次校验；静音/销毁用 `pause + rate=0 + replaceCurrentItemWithPlayerItem:nil` |
| 9 | 搜索键盘回车行为不对 | `UISearchBar` 没有 `enablesReturnKeyAutomatically` 属性 | 递归找到内部 `UITextField` 设置；保留 `UISearchBar` 实例，不替换成裸 `UITextField` |
| 10 | 空列表无法下拉刷新 | `UIScrollView` 内容不足一屏拉不出 `UIRefreshControl`；或 `_loading` 时直接 return 吞掉刷新 | 列表 `alwaysBounceVertical = YES`；用 `_pendingReload` 排队并在完成后 `endRefreshing` |
| 11 | 空数据被当成加载失败 | 业务码非 0 被转成 nil 且不设 error | 解析层把业务 `code/message` 转成 NSError 并暴露最近业务码；`PPStateFooterView` 只有 Failed 才显示重试，Idle 空文本整体隐藏 |
| 12 | 桌面图标是正方形而不是圆角矩形 | iOS 6 上两个独立原因：① `UIPrerenderedIcon=true` 让 SpringBoard 认为图标已预渲染；② 真实 App 包直接位于 `/Applications` 会被当作系统 App（系统图标已预渲染），同样不套圆角遮罩 | 图标保持满幅不透明 RGB 方形；`Info.plist` 只写 `CFBundleIconFiles` + `CFBundleIconFile`（无 `UIPrerenderedIcon`/`CFBundleIcons`）；真实 bundle 装到 `/var/mobile/LegacyApps`，`/Applications` 只放软链；门禁断言键计数为 0 且 deb 内无 `/Applications` 实体 App |

### 4.3 SpringBoard 桌面图标缓存坑（完整解法）

**现象**：`dpkg -i` 安装新包、执行 `uicache`、甚至重启后，桌面仍显示旧图标；而包内 `Icon*.png` 明明已是新图。

**根因（v1.4.1 真机取证）**：

- iOS 6 SpringBoard 的图标位图缓存以「**bundle id + 图标文件名列表字符串**」为键。
- v1.3.2 → v1.4.0 期间 `CFBundleIconFiles` 列表没有变化，所以重装 `.deb` 不会让缓存失效。
- 旧 `deploy.sh` 只做 `dpkg -i` + `uicache`；`uicache` 刷新的是 LaunchServices 注册，**不清 `com.apple.IconsCache`**。于是桌面继续用首次安装时渲染的旧位图，直到某次 SpringBoard 完全重建缓存。
- 取证：包内 4 个图标与仓库 `Resources/` SHA-256 完全一致；缓存文件 `/var/mobile/Library/Caches/com.apple.IconsCache/com.piliplus.ios6_*` 的 `cpbitmap`（8×uint32 头 + 120×124 RGBA）解码后其实是新玻璃图标；问题不在图标文件，而在**缓存身份未失效**。

**完整解法（两处同时做）**：

1. **`Resources/Info.plist` 增加规范键，改变缓存身份**
   - `CFBundleIconFile = Icon.png`（兼容旧解析路径）；
   - `CFBundleIcons → CFBundlePrimaryIcon → CFBundleIconFiles = [Icon, Icon@2x]`（iOS 5+ 首选路径；**不要加 `UIPrerenderedIcon`**）；
   - 保留原 `CFBundleIconFiles` 四项，既有门禁继续通过。
2. **`scripts/deploy.sh` 安装后强制失效缓存**
   - `dpkg -i` 后删除 `com.apple.IconsCache/com.piliplus.ios6*` 全部条目并打印被删文件名；
   - `uicache`（mobile 优先，失败回退 root）；
   - `sbreload`（无则 `killall -9 SpringBoard`）；
   - 轮询 `launchctl list | grep com.apple.SpringBoard` 等待恢复，输出缓存状态。

**验证结果**：部署后缓存出现两条新条目（`CFBundleIcon` key 与旧式 key），两者 SHA-256 相同（`b1614b02…`），解码像素为新玻璃图标；SpringBoard 上下文抓取的桌面截图显示新图标，但当时因 `UIPrerenderedIcon=true` 仍为正方形（见 §4.2 第 12 条）；`verify.sh` 增加图标 IHDR 像素 57/114/29/58、`UIPrerenderedIcon=true` 计数为 0、4 项 `CFBundleIconFiles` 与 `CFBundleVersion=10` 校验。

**可复用规则**：凡是改 App 图标，不能只换 PNG；要同时改变缓存身份（plist 键/文件名列表）并在部署脚本里清 `com.apple.IconsCache/<bundle>*` → `uicache` → `sbreload`。仅 `uicache` 不够，重启也不保证立刻生效。

> **圆角遮罩的两个连带坑（PiliPlus v1.4.1 复现、v1.4.3 修复）**：① `Info.plist` 里的 `UIPrerenderedIcon=true` 会让 SpringBoard 认为图标已预渲染并跳过圆角遮罩；② 即使删掉该键，**真实 App 包直接位于 `/Applications` 时仍会被当作系统 App，不套标准圆角遮罩**（真机截图与图标缓存 alpha 仅 2px 顶边留白可证）。正确做法是：图标素材保持满幅不透明 RGB 方形；`Info.plist` 只保留 `CFBundleIconFiles` + `CFBundleIconFile`；真实 bundle 装到 `/var/mobile/LegacyApps`，`/Applications` 只放软链；门禁与真机自测同时断言键计数为 0 和安装布局。
---

## 5. 工程质量体系：双模式编译门禁 + 真机自动化验收

### 5.1 `ENABLE_AUTOTEST=1/0` 物理隔离

PiliPlus 的 `Makefile` 把「自测版」与「正式版」做成物理隔离的两条构建路径，而不是靠运行时 `if`：

```makefile
ifeq ($(ENABLE_AUTOTEST),1)
PiliPlusIOS6_CFLAGS = $(LNK_CFLAGS) $(PP_INCLUDES) $(PP_AUTOTEST_INCLUDES) -DENABLE_AUTOTEST=1
PiliPlusIOS6_FILES += Sources/Debug/PPAutotestRunner.m Sources/Debug/PPAutotestPhase1A.m ...
else
PiliPlusIOS6_CFLAGS = $(LNK_CFLAGS) $(PP_INCLUDES)
endif
```

要点：

- 默认 `ENABLE_AUTOTEST=0`：不编入 `Sources/Debug/*.m`，不定义 `ENABLE_AUTOTEST`，且**正式构建参数不含 `-ISources/Debug`**（v1.4.1 整改：把 `PPAutotestLog.h` 迁到 `Sources/Core/`，生产代码不再依赖 Debug 目录）。
- `scripts/build.sh` 构建后把 `0/1` 写入 `.theos/last_build_mode`，供 `verify.sh` 判断当前包模式。
- `verify.sh` 对正式版断言 `PPAutotestRunner=0` 且 `trigger=0`；对自测版断言 `PPAutotestRunner>0` 且 `trigger>0`。真机验证输出：`build_mode=0 PPAutotestRunner=0 trigger=0` / `build_mode=1 PPAutotestRunner=2 trigger=1`。
- 自测代码只允许在 `#ifdef ENABLE_AUTOTEST` 内引用；`PPAutotestPerf.h` 等导入必须在宏保护内，避免正式包把调试头变成编译依赖。

### 5.2 `verify.sh` 硬门禁与扩展门禁

**五项硬门禁**（对从最新 `.deb` 解包出的二进制执行；不要验 `.theos/obj` 里未签名的中间产物）：

| # | 门禁 | 检查方式 | 通过标准 |
| :--- | :--- | :--- | :--- |
| 1 | Mach-O | `otool -hv` | 所有架构段 `ARM V7 EXECUTE PIE` |
| 2 | 最低系统 / SDK | `otool -l` | `LC_VERSION_MIN_IPHONEOS version 6.0` / `sdk 6.1` |
| 3 | 代码签名 | `ldid -h` | `Hash choices=sha1`（SHA-256 会 `Killed: 9`） |
| 4 | 禁用 iOS 7+ 符号 | `otool -oV` + `strings -a` + `nm -u` **三路扫描** | 14 类符号计数全 0 |
| 5 | 包格式 | `ar t` + `file` | `control.tar.gz` + `data.tar.gz`（gzip）；设备 dpkg 不认 xz/zstd |

14 类禁用符号（v1.4.1 扩容后）：

```text
NSURLSession  MPRemoteCommandCenter  UIVisualEffectView  NSLayoutConstraint
CIQRCodeGenerator  UIAlertController  WKWebView  NSProgress
UIBlurEffect  UISearchController  AVPlayerViewController  prefersStatusBarHidden
NSURLQueryItem  UITraitCollection
```

**扩展门禁（同一脚本内，任一失败即整体失败）**：

- `ca-bundle.crt` 在 `.app` 内且非空；
- 静态链接 LNK：`otool -L` 无动态 `libcurl/libssl/libcrypto`，且二进制含 `LNKClient` 符号；
- 播放器图标/scrims/占位图/tab 选中图齐全；
- 12 组搜索位图 @1x+@2x、4 组直播位图 @1x+@2x 齐全；
- `Info.plist` 身份：bundle id、可执行名、`MinimumOSVersion=6.0`、URL scheme；
- **图标 IHDR 像素尺寸**：`Icon.png` 57×57、`Icon@2x.png` 114×114、`Icon-Small.png` 29×29、`Icon-Small@2x.png` 58×58，且为 PNG；
- `UIPrerenderedIcon=true` 计数为 0（iOS 6 上该键会禁用 SpringBoard 圆角遮罩，图标显示为正方形）；4 项 `CFBundleIconFiles` 声明；
- `CFBundleVersion` 与当前版本一致（v1.4.3 为 `12`）；
- **版本号一致**：`control` 的 `Version` == `Info.plist` 的 `CFBundleShortVersionString` == 当前发布版本（v1.4.3）。

**DrvFS / Theos 打包四件套**（所有子项目通用）：

```makefile
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh
```

- 工作区在 `/mnt/d`（DrvFS）时权限恒为 0777，`dm.pl` 会报 `bad permissions 777`；必须走 `deb_pack.sh`（fakeroot 内归一化权限）。
- 所有 `.sh`、`postinst`、`Makefile` 必须 LF 换行；CRLF 会让设备 `/bin/sh` 报 `: not found`。
- 解包后按「可执行文件名 == `.app` 目录名」定位二进制，不要用 `-perm -u+x`（DrvFS 上每个文件都报 0777）。
- 脚本串接避免 `grep ... | head` 吞掉失败退出码；用 `set -o pipefail` 或先直接跑脚本再判断输出。

### 5.3 真机自动化回归 + CrashReporter 差量 0

iOS 6.1.3 跑不了 XCUITest / instruments；采用「App 内置测试跑者 + 宿主触发器」模式：

1. 宿主写 `/var/mobile/<app>_autotest.trigger`（内容为模式名），`uiopen` 拉起 App；
2. App 内 runner 执行断言，日志写 `PASS/FAIL`、`summary: checks=N failures=0`、`autotest: DONE`；
3. 宿主轮询日志、归档，并对比测试前后 `/var/mobile/Library/Logs/CrashReporter` 文件列表，**新增必须为 0**；
4. 失败后只重跑失败模式，不顺手全量；测试结束后清理 trigger。

PiliPlus v1.4.1 最终自测包 9 个模式、合计 **195 项断言全过**：

| 模式 | 断言数 | 覆盖重点 |
| :--- | ---: | :--- |
| `live_home` | 32 | 默认标签、双列默认、左/右/单列点选身份、标签快切、分类页、播放页、底部不遮挡 |
| `live_poc` | 16 | 起播分段、60 s 稳态、连切 3 房、退出回收、VOD 缓存零写入、seed 一次性、序列单调 |
| `live_ui` | 16 | 列表→播放→清晰度→全屏→后台/前台→返回回收→深链 |
| `live_settings` | 8 | 直播默认画质行与 `UIActionSheet` 持久化 |
| `bugfix` | 19 | 登录态起播、按钮、无倍速、全屏、20 s 监控、崩溃差量 |
| `switch5` | 9 | 原地复用连切 5 视频：RSS 曲线、栈深、active/dealloc |
| `v132` | 20 | 搜索页 15 项专项 + 5 项基础、零离屏 459 视图、图标 4 尺寸 |
| `v121` | 34 | 清晰度三态、评论去表情码、稍后再看、空间排序、搜索/热搜 |
| `v120` | 41 | 竖屏、HUD、图标、按频道排版、默认值、缓存记账 |

> 诚实记录：`live_poc` 在一次 4 轮运行中出现过 1 次主线程等待 18.8 ms 的离群值（阈值 16 ms），重跑为 0.7 ms 全 PASS；最终报告把该离群写入「已知遗留」，没有删掉不说。

### 5.4 防凭据泄露与多账号保护规范

- **本地凭据文件**（如 `.mh_secrets`）只允许被部署脚本 `source`；文档、日志、提交、Agent 汇报中**严禁出现内容**；不得读取打印、不得提交进 Git。根 `.gitignore` 与各子项目 `.gitignore` 双重兜底。
- **账号文件**（如 PiliPlus 的 `PPAccounts.plist`）：只允许核对元数据/哈希（大小、SHA-256），**禁止读取内容、禁止覆盖**；安装前后核对哈希不变即可证明未被改动。
- **多账号隔离**：`playurl` 缓存键必须含 `activeAccountKey`（匿名 `@anonymous`）；切换账号触发 `PPAccountChangedNotification`，相关列表清空重载；图片请求不注入 Cookie（`hdslb.com`/`biliimg.com`）；跨账号/画质不得复用 403/410 签名 URL。
- **日志脱敏**：应用日志只记录事件/计数/耗时，不打印 Cookie、Token、URL 里的签名参数；日志单串行队列 + 512 KB 轮转（自测日志）或 1 MB 截断（应用日志）。
- **部署脚本**：设备地址与密码从环境变量读取（`DEVICE_IP` / `DEVICE_PW`），文档示例用 `192.168.1.x` 与 `<root 密码>` 占位；不写死真实地址。
- **本地提交纪律**：未获明确授权不 `git push`、不关机、不触碰真机；证据与 `.deb` 留在 gitignored 目录，不把二进制/日志提交进仓库。

---

## 6. 跨老机型迁移对照表

以下原则来自 PiliPlus / LegacyNetworkKit / Lumone / Kumone / MorningHub 的共同实践。**可直接平移的是架构原则与验证方法**；具体播放器、解码器、TLS 库与包管理格式必须按平台替换。

| 架构原则 | 为什么有效 | iOS 5–9 老 iPhone/iPad | 旧版 Android 4–7 | 低内存嵌入式 Linux |
| :--- | :--- | :--- | :--- | :--- |
| **本地回环代理接管网络** | 原生播放器只看见 `127.0.0.1`，TLS/Header/Range/容灾/缓存由自己的代码统一控制 | 保留 `127.0.0.1` HTTP 代理；AVPlayer 不变 | 同样可用 `127.0.0.1`；播放器换 ExoPlayer / MediaPlayer / FFmpeg | 用本地 socket + GStreamer/FFmpeg；注意无 `AVPlayer` 语义，需自己实现 HTTP Range |
| **网络通道隔离（控制/点播/直播）** | 单网络线程上的 TLS/回调是串行的；小请求不能被大分片拖死 | 继续用多个 `LNKClient` 或等价单线程网络实例 | OkHttp 连接池可共享，但大文件下载与 API 仍建议独立调度/限并发 | 每类流量独立线程/事件循环，避免大块 memcpy 阻塞控制信令 |
| **静态现代 TLS 栈** | 老系统根证书与协议版本过旧，现代 CDN 直接拒绝握手 | OpenSSL + libcurl 静态链接（本仓库方案，冻结 `eb85009`） | 自带 Conscrypt/BoringSSL 或 OkHttp TLS；注意 Android 4.x 系统 CA 过旧 | mbedTLS / OpenSSL / BoringSSL 静态编入；CA bundle 随固件更新 |
| **先探针后写 UI** | 先确认真实容器/编码/分片/鉴权头，避免 UI 返工 | 10 房探针确认 `ts+avc`、无 `EXT-X-MAP`、`0x47` 同步字节 | 抓包/探针确认 HLS/DASH/MP4 与 DRM/Header | 先 `curl`/脚本确认设备可解的 codec 与容器，再写播放器 |
| **零离屏渲染 / 预渲染位图** | 老 GPU 与 512 MB 内存承受不了滚动区圆角/阴影/模糊 | 纯 Frame + Pillow 4× 预渲染可拉伸 PNG + 预裁剪头像 | 用 9-patch/VectorDrawable 预生成，避免滚动中 `clipToOutline`/阴影 | 预生成位图/九宫格；若用 Framebuffer 直接贴图，避免运行时混合 |
| **有界队列 + 内存安全阀** | 老设备没有内存压缩/后台回收余量，雪崩来得很快 | 1–2 MB 在途上限、48 MB 图片池、24 MB 视频 RAM、内存警告清零 | `LruCache` + 磁盘队列字节上限 + `onTrimMemory` 清理 | 固定大小环形缓冲/内存池；收到内存压力信号立即释放缓存 |
| **显式栈/fd/信号安全** | 默认线程栈与 fd 泄漏在 512 MB 设备上是隐性杀手 | 工作线程 256 KB 栈、fd 引用计数、`SO_NOSIGPIPE` | 线程池限并发、关闭 fd 前取消回调、捕获 `SIGPIPE` | `pthread_attr_setstacksize`、fd 上限、`MSG_NOSIGNAL` |
| **双模式构建 + 真机门禁** | 正式包不背测试代码；门禁把「编译通过但装不上/起不来」提前拦住 | `ENABLE_AUTOTEST=0/1` + `verify.sh` 五项硬门禁 + 图标/版本扩展门禁 | `debugImplementation`/`release` 分离 + APK 签名/ABI/权限门禁 | 独立 debug/release 配置 + 固件镜像/ABI/依赖检查 |
| **基线优先 + 3 轮中位数 A/B** | CDN 与老硬件波动大，单轮数据会骗人 | 3 轮中位数 + 分段打点 + 证伪清单 | 同样用 3 轮中位数；注意不同设备 CPU/IO 差异 | 固定频率/温度/负载下测 3 轮；记录 P50/P90 与峰值内存 |
| **缓存身份失效（图标/资源）** | 系统缓存键不变时，重装不会刷新旧资源 | SpringBoard 图标缓存：改 plist 键 + 删 `com.apple.IconsCache/<bundle>*` + `uicache` + `sbreload` | Launcher 图标缓存：改 versionCode/icon 资源名 + 清 launcher cache | 资源分区/overlay 缓存：改版本号或清缓存目录 + 原子切换 |
| **账号/凭据隔离** | 多账号共用缓存会串号或泄露签名 URL | 缓存键含账号、切号清列表、图片不带 Cookie | 每账号独立 CookieJar/缓存目录；登出清 token | 多租户配置隔离；密钥文件权限 0600，日志脱敏 |

### 6.1 迁移时不要照抄的部分

- **播放器与解码栈**：iOS 用 `AVPlayer`；Android 用 ExoPlayer/MediaCodec；嵌入式 Linux 用 GStreamer/FFmpeg。回环代理的 HTTP 语义可以复用，但 `AVPlayer` 特有的 `-12935`/`-11819`、`AVPlayerItemTrack`、无 `volume/muted` 只适用于 iOS 6。
- **TLS 库与证书**：LNK 的 OpenSSL 3.5.8 + libcurl 8.23 是 iOS 6 的解法；Android/嵌入式应选平台维护的 BoringSSL/mbedTLS/OpenSSL，并建立 CA 更新通道。
- **包管理与部署**：iOS 6 是 Theos + `.deb` + `uicache`；Android 是 APK/ADB；嵌入式是 OTA/只读 rootfs + overlay。不要照搬 `deb_pack.sh`。
- **UI 控件**：`UIActionSheet`、`UISearchBar` 内部 `UITextField`、SpringBoard 图标缓存等都是 iOS 6 特有；Android/嵌入式要换成各自的原生控件与缓存机制。

### 6.2 一句话总结

**把「网络/协议/缓存/内存/门禁」做成与 UI 解耦、可测量、可回退的工程层；把「平台差异」关进播放器适配层与部署脚本里。** 这样同一套架构可以从 iOS 6 平移到其他老设备，而不会把某个平台的坑带过去。
---

## 附录 A · 关键实测数据速查

| 主题 | 数据 | 来源 |
| :--- | :--- | :--- |
| LNK 静态库 | OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2；静态库合计 6,985 KB；实际二进制增量约 2 MB；CA 113 张 / 189,475 B | `LegacyNetworkKit/README.md`、`REPORT.md` |
| LNK 真机验收 | 13 项核心 + 8 项 Weather 接入 = 21 项全通；100 次请求 `rssDelta=4KB` | `LegacyNetworkKit/REPORT.md` |
| 共享 X509_STORE | API 握手 P50 43.8→44.8 ms；图片 43.0→44.9 ms（无收益，回退） | `V1_3_0_PERF_REPORT.md` |
| 直播独立 `LNKClient` | `ReadyToPlay` 中位数 9,910→7,214 ms（−27.2%）；`warm` 6,641→5,254 ms；`first_m3u8` 6,944→5,833 ms；稳态 `stalls` 2→0；RSS 增量 ≤1.8 MB | `V1_4_1_REPORT.md` |
| 直播冷起播（v1.4.0） | 3 房中位数 13.3 s→7.9 s（2.9 / 7.9 / 12.1 s）；3 s×3 CDN 快切；最坏 27.2 s 压到 <13 s | `V1_4_0_REPORT.md` |
| 直播稳态（60 s） | `stalls=0`、`max_main_wait_ms=3.1`、RSS 43.5–43.6 MB 走平、映射表峰值 18/64、退出 `active=0 live=0 map=0` | `V1_4_0_REPORT.md` |
| 图片 v1.3.0 | 冷前 6 1,539.9→1,160.3 ms（−24.6%）；P50 1,452.6→1,035.4 ms（−28.7%）；字节 −12.2%；主线程累计 −84.3%/−85.2%；峰值 RSS −18.8%/−21.6% | `V1_3_0_PERF_REPORT.md` |
| 图片 v1.3.1 | 冷前 6 1,032.2→745.2 ms（−27.8%）；双列首屏 6 张 1,685.8→1,459.3 ms（−13.4%）；磁盘热 30 张 174.2→184.4 ms（+5.9%，基本持平） | `V1_3_1_PERF_REPORT.md` |
| 视频 v1.3.0 | 360P 热 `playurl` 331.1→28.2 ms（−91.5%）；360P 冷 `playurl` 540.0→315.5 ms（−41.5%）；360P 热起播 1,253.6→834.3 ms（−33.4%） | `V1_3_0_PERF_REPORT.md` |
| 视频 v1.3.1 | 360P 冷起播 1,889.5→1,627.7 ms（−13.9%）；watch4 切集 3,975.6→1,825.2 ms（−54.1%）；720P 冷/热与原生立即切集未提升（CDN 波动） | `V1_3_1_PERF_REPORT.md` |
| 内存警告 | 图片 RAM 8.60→0 MB；视频 RAM 6.29→0 MB；RSS 62.9→55.9 MB（−7.0 MB） | `V1_3_1_PERF_REPORT.md` |
| 缓存积压雪崩 | RSS 159.5 MB → 74.1 MB（−85.4 MB）；1–2 MB 在途上限 | `PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md` §4、`BENCHMARKS_AND_RELEASE.md` §3 |
| 回环 Keep-Alive | 切集恶化至 6,392.6 ms（约 6.39 s） | `V1_3_0_PERF_REPORT.md` |
| 4 MB / 起播前预取 | watch4 退化到 3,507 ms；720P 冷起播退化到 3,263 ms | `V1_3_1_PERF_REPORT.md` |
| 首片 `.ts` 预取 | `prefetch_hits=0`，删除实现 | `V1_4_0_REPORT.md` |
| 搜索页零离屏 | 459 个自绘视图，`cornerRadius+masksToBounds=0` | `V1_3_2_REPORT.md` / `v132` 自测 |
| v1.4.1 正式包 | 2,405,950 B；SHA-256 `c800cd0cac34c2768f5accc395dc72df58741217d9f13ff2d6866be40efe7093`；`CFBundleVersion=10` | `V1_4_1_REPORT.md` |
| v1.4.2 正式包 | 2,405,954 B；SHA-256 `3a8a2a9428f5576f044e5cc5b42b644ebb54c9226d39436fae1b15667c22a172`；`CFBundleVersion=11`；图标圆角修复中间版（仍正方形） | `.theos/evidence/v1.4.2/` |
| v1.4.3 正式包 | 2,406,330 B；SHA-256 `0028d0f71b3ab1ede3f6d6af912c23409cfc4c9bd3f106524a9f596b70db9015`；`CFBundleVersion=12`；数据分区安装 + 软链修复图标圆角 | `.theos/evidence/v1.4.3/` |
| v1.4.1 回归 | 9 模式合计 195 项断言全过；CrashReporter 新增 0 | `V1_4_1_REPORT.md` |

## 附录 B · 仓库证据与文档索引

### 受版本控制（可长期引用）

- [PiliPlus-ios6/README.md](../PiliPlus-ios6/README.md) — 当前版本与功能总览。
- [PiliPlus-ios6/HANDOFF.md](../PiliPlus-ios6/HANDOFF.md) — 最终接手快照与红线。
- [PiliPlus-ios6/docs/ARCHITECTURE.md](../PiliPlus-ios6/docs/ARCHITECTURE.md) — 目录职责、点播/直播数据流、缓存与播放器约束。
- [PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md](../PiliPlus-ios6/docs/BENCHMARKS_AND_RELEASE.md) — 版本演进、3 轮 A/B、清理统计。
- [PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md](../PiliPlus-ios6/docs/LESSONS_AND_GUARDRAILS.md) — 门禁与防回归踩坑库。
- [PiliPlus-ios6/docs/DEV_AND_TESTING.md](../PiliPlus-ios6/docs/DEV_AND_TESTING.md) — 构建、部署、自测模式与排查。
- [PiliPlus-ios6/docs/FEATURE_SCOPE.md](../PiliPlus-ios6/docs/FEATURE_SCOPE.md) — 产品边界、UI 规范、永久裁剪。
- [LegacyNetworkKit/README.md](../LegacyNetworkKit/README.md) · [REPORT.md](../LegacyNetworkKit/REPORT.md) — 网络底座接口、TLS 策略与验收。
- [docs/skill-ios6-jailbreak-app.md](skill-ios6-jailbreak-app.md) — iOS 6 从零工程方法学。
- [docs/README.md](README.md) — 总项目文档索引。

### 本地 gitignored 证据（按保留规则留在工作区）

- `PiliPlus-ios6/.theos/evidence/v1.4.1/` — v1.4.1 终版证据：`V1_4_1_REPORT.md`、合成图、图标取证、9 模式日志、A/B 原始日志、双模式 `verify_*.txt`、正式包副本。
- `PiliPlus-ios6/.theos/evidence/v1.4.0/DSH_FULL_REVIEW.md` — 只读全项目 Review（P1 六项 / P2 十六项）。
- `PiliPlus-ios6/.theos/evidence/v1.3.0/V1_3_0_PERF_REPORT.md`、`v1.3.1/V1_3_1_PERF_REPORT.md` — 性能基线文字报告。
- `PiliPlus-ios6/.theos/evidence/v1.3.2/V1_3_2_REPORT.md` — 搜索页与图标验收。
- `PiliPlus-ios6/packages/com.piliplus.ios6_1.4.3_iphoneos-arm.deb` — 最新正式包（v1.4.2/v1.4.1 包与对应 evidence 仍保留）。
- 其他子项目 `packages/` 最新正式包与 `evidence/` 终版报告（见各项目 README）。

## 附录 C · 新老机型项目开工检查清单

### 阶段 0：交叉编译与 TLS 底座

- [ ] 工具链、SDK、签名、打包脚本四件套齐全；`verify.sh` 能对 `.deb` 内二进制出五项结果。
- [ ] 现代 TLS 栈静态编入；CA bundle 随包；TLS 校验无关闭开关；`Accept-Encoding: gzip`（禁 `br`）。
- [ ] 递归锁 `CURLSH` 只共享 DNS；不跨 `SSL_CTX` 复用 `SSL_SESSION`。
- [ ] 控制面/媒体面（/直播面）`LNKClient` 通道拆分，带 A/B 开关。

### 阶段 1：最小只读探针与代理验证

- [ ] 先写探针：确认真实源的容器、编码、分片、鉴权头；记录 10 个样本结论。
- [ ] 回环代理：206 完整声明不截断；416/204/HEAD `Content-Length: 0`；`TCP_NODELAY=1`；`Connection: close`。
- [ ] 点播/直播分代理；直播 `.ts` 零落盘；seed 一次性；单播放器；`MEDIA-SEQUENCE` 单调。
- [ ] 失败路径：`resetPlayerInstance`、generation 拦截、多 CDN 3 s 快切 + 12 s 宽限。

### 阶段 2：极简原生 UI + 自动化门禁

- [ ] 纯 Frame、固定行高、零 `cornerRadius+masksToBounds`；预渲染 PNG（4× 超采样）；头像后台预裁剪。
- [ ] `UILabel` 全部显式背景；无顶栏 y=0；cell 复用重绑闭包；TabBar `contentInset.bottom=49`。
- [ ] `ENABLE_AUTOTEST=0/1` 物理隔离；`verify.sh` 五项硬门禁 + 图标 IHDR/版本一致性；验 `.deb` 内二进制。
- [ ] 真机 runner 断言 + CrashReporter 前后差量 0；凭据/账号文件不读不写不提交。
- [ ] 改图标时：改 plist 缓存身份 + 清 `com.apple.IconsCache/<bundle>*` + `uicache` + `sbreload`。

### 阶段 3：实测驱动的性能与内存收口

- [ ] 3 轮中位数 A/B，固定口径；记录分段耗时、峰值 RSS、主线程最大等待。
- [ ] 有界队列（1–2 MB 在途）、48 MB 图片池、24 MB 视频 RAM、内存警告清零 + `malloc_zone_pressure_relief`。
- [ ] 预取只在 `ReadyToPlay` 后；4 MB/起播前预取/mapped I/O/回环 Keep-Alive 等已证伪项不重走。
- [ ] 无收益实验回退并删死代码；把失败与离群值写进报告。
- [ ] 保留最新正式 `.deb`、终版报告/合成图与双模式 `verify` 日志；清理构建中间目录与旧包；本地提交不 push。

## 附录 D · PiliPlus 当前技术债与红线（接手必读）

- **已修**：v1.4.1 完成直播独立 `LNKClient`、图片 `NSCondition` 去重、直播二级页底部遮挡、代理工作线程 256 KB 栈、看门狗 `NSRunLoopCommonModes`、滚动区最后两处圆角改预渲染 PNG、禁用符号扩至 14 类、release 移除 `-ISources/Debug`、日志 1 MB 截断。
- **未做（按红线保留）**：`DSH_FULL_REVIEW` 的 **P1-04（合并点播/直播两套回环代理，约 1/3 重复代码）** 与 **P1-05（拆 `PPVideoDetailViewController` 1,879 行巨类与直播播放页重复 chrome）**。两者属大重构，不在 v1.4.x 精修范围；后续要做必须先补回归基线。
- **产品红线**：直播只读；无弹幕、聊天室、礼物、点赞/关注/发言、直播间搜索；不新增写交互；不接登录态关注开播横条。
- **依赖红线**：`LegacyNetworkKit` 冻结 `eb85009`；不重新引入共享 X509_STORE、跨 CTX SSL_SESSION、HTTP/2、Host 归一、回环 Keep-Alive、全局 4/6 限流、4 MB/起播前预取、图片 mapped I/O、ShouldCache 直接解码。
- **操作红线**：不读/输出账号内容、Cookie/Token；不覆盖 `PPAccounts.plist`；不 `git push`；不关机；无明确授权不 SSH 真机。