# 03 · HTTPS 与媒体代理集成审计

> 阶段：Phase 0（只读）
> 审计对象：`LegacyNetworkKit/`（正式版）、`poc/LocalAudioProxyPoC/LegacyNetworkKitExperimental/`（实验版）、`poc/LocalAudioProxyPoC/`（B1–B3，尤其 `KMLocalAudioProxy*`）。
> 证据分级：**[源码确认]** 读源码；**[真机验证]** 有 results 文档 + `evidence/*.log` 佐证；**[未验证]** 无日志，仅为设计/声明/明确未测。
> **重要立场**：PoC 通过 ≠ 达到正式发布要求。本审计专门找出「PoC 绿灯但生产仍不成立」的部分。

---

## 0. 结论摘要

| # | 结论 | 级别 |
| :-- | :-- | :-- |
| 1 | 正式 LNK 只有「整包请求」能力，**没有媒体流能力**：`streamRequest` 不向调用方暴露状态码/响应头/最终 URL，无法直接做代理。 | [源码确认] |
| 2 | 实验版补齐了媒体流（`LNKMediaStream`、`mediaStreamRequest:`、背压、identity、Range 校验、公平调度、取消），B2/B3 真机通过。 | [真机验证] |
| 3 | 但实验版与正式版是**两份分叉源码**（正式 1053 行 / 实验 1376 行级），合并回正式版是发布前的最大工程风险。 | [源码确认] |
| 4 | **TLS 到现代主机**（samplelib/Kalimba/badssl 负例）真机验证；**TLS 到网易云（NetEase/163）本身未验证**——没有一条日志出现 163 主机。 | 混合 |
| 5 | Range 逐字节、双播放器、取消（功能性）、RSS/CPU 均**真机验证**。 | [真机验证] |
| 6 | **Wi-Fi 断开/恢复、声学输出、M4A「HTTPS 下尾部优先」、非 identity 拒绝、DNS/连接阶段取消时延** 均**未验证**。 | [未验证] |
| 7 | 代理的端口/token 边界设计正确（仅 `127.0.0.1`、随机端口、128-bit token、TTL），但存在**Range 解析容忍脏输入**、**持锁阻塞 send**、**无 token 续期/重解析** 三个生产级缺陷。 | [源码确认] |

**一句话**：方案 D 的技术链已在 PoC 层面跑通，但「正式版 LNK 的媒体分支合并」「到网易云的真实 TLS/签名 URL 行为」「断网恢复/声学输出」三件事没有解决前，不能宣称「生产就绪」。

---

## 1. 三份代码的关系与关键差异

```
LegacyNetworkKit/                       ← 正式版（被 Kumone 等生产项目引用）
  src/LNKClient.m (约 1053 行)           仅整包请求 / download / 无媒体流
poc/LocalAudioProxyPoC/
  LegacyNetworkKitExperimental/          ← B1 起的实验分叉
    src/LNKClient.m (约 1376 行级)        新增 media 模式 + 公平调度 + 背压
    src/LNKMediaStream.{h,m}             新增
  KMLocalAudioProxy.{h,m}               ← B3 的本地回环代理
  KMLocalAudioProxyConnection.{h,m}
  KMLocalAudioProxySession.{h,m}
```

实验版相对正式版的**媒体相关差异**（逐条，注明出现阶段与证据）：

| # | 差异 | 源码 | 出现 | 证据 |
| :-- | :-- | :-- | :-- | :-- |
| 1 | 新增 `LNKMediaStream` / `LNKMediaResponse` 类与 `LNKModeMediaStream` | `Experimental/include/LNKMediaStream.h:6-38`；`Experimental/src/LNKClient.m:64-98` | B1 | 贯穿 B2/B3 [真机验证] |
| 2 | 新 API `mediaStreamRequest:onResponse:onData:onComplete:`（旧四 API 不变） | `Experimental/include/LNKClient.h:53-60`；`src/LNKClient.m:556-583` | B1 | B2/B3 [真机验证] |
| 3 | 每流有界队列（默认 256KB，低水位 64KB，可用 `mediaBufferBytes` 覆盖） | `src/LNKMediaStream.m:58-59`；`include/LNKRequest.h:18-20` | B1 | B2 #17 `total=524288 pause=32 resume=32 maxBuf=16384` [真机验证] |
| 4 | 跨流全局预算 2MB（`volatile long` + `__sync_*`） | `src/LNKMediaStream.m:6-8,105-113` | B1 | 从未触顶 [未验证] |
| 5 | 队列将溢出时返回 `CURL_WRITEFUNC_PAUSE`（不拷贝、不入队、同字节重投） | `src/LNKClient.m:258-279`；`src/LNKMediaStream.m:94-117` | B1 | B2 #17 [真机验证] |
| 6 | `curl_easy_pause(CURLPAUSE_RECV/CONT)` 仅在网络线程执行，消费线程只发信号 | `src/LNKClient.m:1022-1041` | B1 | B2 #18 `pause=1 resume=1` [真机验证] |
| 7 | 消费线程经 `wakeupBlock` 调 `curl_multi_wakeup` | `src/LNKClient.m:566-578`；`src/LNKMediaStream.m:181-189` | B1 | 间接 [源码确认] |
| 8 | identity 强制：`CURLOPT_HTTP_CONTENT_DECODING=0`、不设 `ACCEPT_ENCODING`、注入 `Accept-Encoding: identity`、剥离调用方头 | `src/LNKClient.m:809-815,866-872` | B1 | B2 #8 SHA 匹配未压缩 [真机验证] |
| 9 | `Content-Encoding != identity` → 中止 + `LNKErrorCodeContentEncoding` | `src/LNKClient.m:313-319,259-261,1250-1252` | B1 | 未构造非 identity 上游 [未验证] |
| 10 | Range 记录 + `Content-Range` 206 校验 → `rangeSatisfied`；诚实 200（不伪造 206）；416→`HTTPStatus` | `src/LNKClient.m:781-804,886-975,1255-1261` | B1 | B2 #9-16 / B3 尾段 [真机验证] |
| 11 | 公平调度：每轮先启动新入队传输，再做一次 `lnk_pumpOnce`；`curl_multi_wait` 100ms→50ms | `src/LNKClient.m:604-630,1002-1100` | B1 | B2 #19-20 双流 [真机验证] |
| 12 | 每泵轮检查取消（约 50ms） | `src/LNKClient.m:1007-1021` | B1 | B2 #21 [真机验证]；DNS/连接阶段时延 [未验证] |
| 13 | 重定向 body 跳过：3xx body 不入队、中间头不外泄 | `src/LNKClient.m:262-266,985-987` | B1 | B2 #25 / B3 #18 [真机验证] |
| 14 | 新错误码 `HTTPStatus/RangeMismatch/ContentEncoding/Internal` | `src/LNKTask.h:22-27` | B1 | B3 预检 416 [真机验证] |
| 15 | media 在重定向失败/空 URL/curl init 失败时**必定结束**（`lnk_finishMediaIfNeeded:`，修复永久挂起） | `src/LNKClient.m:917-924`；`B3-PREFLIGHT.md:35-38` | **B3** | B3-main log:28-29 [真机验证] |
| 16 | `LNKMediaResponse` 仍无 `LNKMetrics`（不暴露 TLS 分段时延） | `B1-IMPLEMENTATION.md:106` | B1 | 声明限制 |

> 结论：B1 就完成了「媒体流最小闭环 + 背压 + identity + Range 校验 + 公平调度」；B2 验证并发/取消/TLS；B3 修复了「无 body 响应挂起」与「重定向中间 body 误投递」，并落地代理。

---

## 2. 职责边界：控制面 vs 媒体面

| 维度 | 控制面（JSON/API） | 媒体面（音频字节流） |
| :-- | :-- | :-- |
| 传输对象 | eapi、歌词、歌单、封面 URL | 音频 CDN 字节 |
| LNK 模式 | 正式 `sendRequest`/`GET`/`downloadRequest` | 实验 `mediaStreamRequest` |
| 关键要求 | 头完整、可解压、可重定向、凭证控制 | identity、Range、背压、可取消、低内存 |
| 冲突点 | 正式版 `CURLOPT_ACCEPT_ENCODING ""` 自动解压（`LegacyNetworkKit/src/LNKClient.m:682` 附近）**会破坏字节偏移** | 媒体必须 `HTTP_CONTENT_DECODING=0` 且不发 `Accept-Encoding` |
| 当前状态 | 生产可用 | 仅实验版 |
| 集成建议 | 保持正式版行为 | 用实验版媒体分支；**两套行为必须按请求类型分流，不能全局改** |

> **硬约束**：控制面允许自动解压；媒体面禁止。Kumone 的可行性报告已把「`CURLOPT_ACCEPT_ENCODING ""` 的偏移风险」列为必须解决的问题（`Kumone-LocalAudioProxy-Feasibility.md:347`）。Lumone 必须在 `LMNetworkClient` 层把两类请求彻底分开。

---

## 3. TLS 证书校验

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 校验开关 | `CURLOPT_SSL_VERIFYPEER=1`、`VERIFYHOST=2`，无关闭开关 | `LegacyNetworkKit/src/LNKClient.m:683-687` [源码确认] |
| 错误细分 | 自定义 OpenSSL 校验回调捕获 `X509_V_ERR_*` 并映射为 `LNKTLSError` | `src/lnk_tls.h:1-44`；`src/LNKClient.m:586-599` [源码确认] |
| 到现代主机的实测 | samplelib（TLS1.3）、Kalimba（TLS1.2+）成功；badssl 自签名/过期负例被拒 | B2 #7/25；`b2-full.log:34-36` [真机验证] |
| **到网易云（NetEase）的实测** | **未验证**：无任何日志出现 163 主机 | 审计结论 [未验证] |
| 证书 pinning | 无 | [源码确认] |
| 结论 | 通用 TLS1.2/1.3 能力真机成立；**NetEase 专项未证**，必须在 P2 用真实 eapi 请求验证「TLS 版本/加密套件/证书链」全流程 | — |

**关于「系统栈 vs LNK」**：Kumone 现状是「系统 `NSURLConnection` 直连 + 失败降级 http」。Lumone 应采用 **「系统优先 + LNK HTTPS 兜底，绝不发明文」**（见 §5）。这需要实测：网易云接口在 iOS6 系统栈下是否可连（历史上 `interface.music.163.com:443` 曾握手成功，但需在 Lumone 重新确认），若成功则控制面优先系统栈（省 TLS 开销），失败再走 LNK。

---

## 4. CA Bundle 更新机制

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 位置 | `LegacyNetworkKit/resources/ca-bundle.crt`（189,475 B，113 个 `BEGIN CERTIFICATE`）；PoC 内 `Resources/ca-bundle.crt` 字节一致 | `LegacyNetworkKit.mk:41-43`；`README.md:44-46` [源码确认] |
| curl 使用方式 | 仅 `CURLOPT_CAINFO` 指向该文件（`fileSystemRepresentation`）；`init` 从主 bundle 自动找 `ca-bundle.crt`，否则调用方须设 `caBundlePath` | `src/LNKClient.m:367-369,685-686`；`README.md:60-61` [源码确认] |
| 系统信任库 | **不使用**：无 `CURLOPT_CAPATH`，无 Security.framework 锚点回退；文件缺失则 HTTPS 全失败 | `README.md:107` [源码确认] |
| 更新机制 | **无**：只能重新打包发版替换文件；无远程刷新、无过期检查、无 pinning | [源码确认]；更新流程 [未验证/未实现] |
| 运行时存在性 | B2 日志 `PASS CA bundle present in bundle /Applications/LocalAudioProxyPoC.app/ca-bundle.crt` | `b2-full.log:9` [真机验证] |

**集成要求**：
1. Lumone 必须把 `ca-bundle.crt` 作为**资源文件**打进 App 包，并在 `verify.sh` 里**硬断言存在**（Kumone 的 verify 只是打印，见 `verify.sh:44`）。
2. 必须实现**可替换机制**：至少支持「随包更新」；建议增加 `LMCAStore` 版本号与启动自检（文件缺失/证书数异常时告警），并预留「从数据分区加载更新后的 bundle」路径（无需重装即可换 CA）。
3. 证书过期是长期运行风险：113 张根证书会随时间失效，**必须有更新通道**，否则终将全站连不上。

---

## 5. 重定向安全与跨源凭证剥离

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 重定向策略 | `FOLLOWLOCATION=0`；手动处理 301/302/303/307/308，最多 20 跳；每跳用**新 easy handle**（重新握手/重校验） | `LegacyNetworkKit/src/LNKClient.m:29,681,818-886` [源码确认] |
| 跨源凭证剥离 | 跨源跳转丢弃 `authorization/cookie/origin/referer`；303 与 301/302+POST 变 GET 并移除 body 与 `Content-Type/Length` | `src/LNKClient.m:818-886,1011-1051` [源码确认] |
| 实测回显 | B2 经 httpbin 回显确认跨源后无 Authorization/Cookie/Referer/Origin | B2 §6 [真机验证] |
| 相对/协议相对/绝对 Location | 均解析 | `src/LNKClient.m:1011-1051` [源码确认] |
| 代理层 | 只把**最终** 206/200 交给 AVPlayer；中间 3xx headers/body 不外泄 | 实验版 `src/LNKClient.m:262-266,985-987`；B3 #18 [真机验证] |

**隐患**：正式版对**所有**请求统一做跨源剥离——这对控制面是正确的；但媒体面的签名 URL 有时需要 `Referer`（音源防盗链）。B3 的代理通过「音源请求头配置」注入（可行性报告 §3.6），需在 Lumone 明确：**哪些头允许跨源保留**（白名单），并保证不把凭证带到第三方域。

---

## 6. Range 映射与断点续传

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 正式版 Range | `rangeHeaderValue` 构造 `bytes=a-b`/`a-`；追加 `Range:`；resume 加 `bytes=N-`；resume 得 200 时先截断输出文件 | `LegacyNetworkKit/src/LNKRequest.m:46-55`；`src/LNKClient.m:725-740,256-271` [源码确认] |
| 实验版 Range | 记录 `rangeSatisfied`；校验 `Content-Range`；诚实 200 不伪造 206；416→HTTPStatus | `Experimental/src/LNKClient.m:781-804,886-975` [源码确认] |
| 代理 Range 映射 | 解析 `bytes=a-b`/`a-`/`-n`；多 Range 或畸形→400；`localRange` 与 `upRange` 双记录 | `KMLocalAudioProxyConnection.m:30-78,278-299` [源码确认] |
| 字节一致性 | 全量/Range/尾段切片 `memcmp` 相等；`rangeMappingMismatches=0` | B2 #9-16 / B3 #3-11、#21 [真机验证] |
| M4A 尾段 | 代理转发 `bytes=300000-` 正确 | B3 #11 [真机验证] |
| **M4A「HTTPS 下尾部优先」** | **未确立**：B3 真实 HTTPS M4A 实际请求 `32375-310050`，并非尾段；PoC A 本地 M4A 曾观察尾先中后，但不能外推到 HTTPS | `b3-main.log:133`；`lapoc-full.log:41-53` [未验证] |
| **断点续传（跨进程/断网）** | `downloadRequest` 支持 resume，但**媒体代理路径未做断点续传**；Wi-Fi 断开恢复未测 | [源码确认] + [未验证] |
| **Range 解析脏输入** | `longLongValue` 对非数字返回 0，`bytes=0-abc` 会变 `0-0` 而非 400 | `KMLocalAudioProxyConnection.m:66-76` [源码确认] |

**集成要求**：媒体代理必须（a）严格校验 Range 数字，畸形返回 400；（b）明确「上游 200 忽略 Range」时的降级（如实暴露、不伪造 206，已在实验版实现）；（c）为「签名 URL 过期后重新解析」预留 `reResolve` 回调（B3 未实现）。

---

## 7. 背压

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 机制 | 有界队列（256KB）+ 低水位 64KB + `CURL_WRITEFUNC_PAUSE` + `curl_easy_pause` + `curl_multi_wakeup` | 实验版 `src/LNKMediaStream.m:58-59,94-117`；`src/LNKClient.m:1022-1041` [源码确认] |
| 实测 | `total=524288 pause=32 resume=32 maxBuf=16384` | B2 #17 [真机验证] |
| 全局预算 2MB | 代码存在，**从未触顶** | [未验证] |
| 代理自身缓冲 | `bufMax=65536`（B3 主套件）、`57069`（长稳） | B3 [真机验证] |
| 生产级缺口 | 缓冲/水位均为编译期常量，无自适应；慢消费者会通过 pause 反压到网络线程，正确但无监控 | [源码确认] |

**结论**：背压机制正确且在真机触发过（pause=32）；但「2MB 全局预算」和「大范围网络抖动下的自适应」未验证。

---

## 8. 取消与资源释放

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 正式版取消 | `LNKTask cancel` 只置标志；写/进度回调见 `lnk_shouldStop` 返回 0/1；**卡在 DNS/connect/TLS 时不会被中断，直到超时** | `LegacyNetworkKit/src/LNKTask.m:31-38`；`src/LNKClient.m:173-174,304-306` [源码确认] |
| 实验版取消 | 每泵轮（约 50ms）检查取消；媒体在任意阶段可停 | `Experimental/src/LNKClient.m:1007-1021` [源码确认] |
| 代理下游关闭 | `peerClosed`（`recv MSG_PEEK|MSG_DONTWAIT`）→ 取消上游；5s 取消截止；`finishOnce` 单次关闭 | `KMLocalAudioProxyConnection.m:313-332,494-513,554-572` [源码确认] |
| 实测取消 | B2 #21 `aCancelled=1 doneB=1`；B3 `cancels=6`，`cancel=downstream closed` | B2/B3 [真机验证] |
| 连接泄漏 | 最终 `active connections=0` | B3 #22 [真机验证] |
| **DNS/连接阶段取消时延** | **未测**（只测了数据阶段/响应头前取消） | [未验证] |
| 线程安全瑕疵 | `_running/_forcedStop` 无锁读；`handleData/handleResponse` 在 `@synchronized(self)` 内做**阻塞 send()**，慢对端可占用 LNK 消费线程至 `SO_SNDTIMEO`(10s)，延迟取消/peer 检查 | `KMLocalAudioProxyConnection.m:341-391,214,319` [源码确认] |

**集成要求**：正式化前修「持锁阻塞 send」与「取消标志无锁读」；补测 DNS/连接阶段取消时延。

---

## 9. 多播放器并发

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 双 AVPlayer | 主/预载两路同时推进；暂停 A 时 B 继续；销毁 A 时 B 继续 | B3 #14-17 [真机验证] |
| 代理多连接 | 同 token 多 Range 并发正常，无串扰；连接上限 16 | B3 #12；`KMLocalAudioProxy.m:207,240-252` [真机验证] |
| 调度公平性 | 实验版公平调度保证新流不被长流饿死 | B2 #19-20 [真机验证] |
| **单共享 LNKClient** | 正式/实验版均为单例、单网络线程、单 `CURLM`；控制面与媒体面**共享**时，异常握手或慢 send 仍可能串行化（队头阻塞） | `KMLocalAudioProxy.m:17`；`Experimental/src/LNKClient.m:404-413` [源码确认] |
| **多 LNKClient 实例** | **未验证**：B3 只用单实例；Lumone 计划用「控制 + 媒体」两实例，需先证明 LNK 支持多实例（curl global init 幂等、CA 路径独立） | [未验证] |

**集成决策点（P1 必须验证）**：能否安全地用 **2 个 `LNKClient` 实例**（`controlClient` / `mediaClient`）？若不能，退化为「单实例 + 请求优先级」，但需评估媒体大流量是否拖慢控制面。

---

## 10. Token 生命周期

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 生成 | `SecRandomCopyBytes` 16B → 32 hex（128-bit），冲突检查 | `KMLocalAudioProxy.m:22-35,20` [源码确认] |
| TTL | 600s | `KMLocalAudioProxy.m:20` [源码确认] |
| 状态 | 未注册→404，失效→410，非 GET/HEAD→405，Range 不可解析→400 | `KMLocalAudioProxyConnection.m:200-277` [源码确认] |
| 失效处理 | token 失效只 shutdown 该 token 的连接，不影响其他 | `KMLocalAudioProxy.m:343-365,421-452` [源码确认] |
| **续期/重解析** | **未实现**：无 `reResolveBlock`；真实签名 URL 过期后 403 无自动恢复 | `KMLocalAudioProxySession.h:11-31`；`B3-IMPLEMENTATION.md:81`；可行性报告 `:262` [未验证] |
| 安全隐患 | 无速率限制/无来源校验（因仅回环，风险低）；token 泄露窗口 600s | [源码确认] |

**集成要求**：实现「资源过期 → 重新向 Provider 解析 URL → 更新 session 并重试」的闭环；否则真实网易云签名 CDN 会在 TTL 后 403。

---

## 11. Wi-Fi 断开与恢复

- **完全未验证**（`B3-FINAL-SUMMARY.md:83`、`B3-AVPLAYER-RESULTS.md:91` 明确列为待验证）。原因：设备经同一 Wi-Fi SSH 管理，远程断网有失联风险。
- 影响：断网时 `LNKTask` 的错误映射、代理的 502/504、AVPlayer 的 `Failed`→重试链路全未在真实断网下走过。
- **必须在 Lumone 集成阶段用「本地可控断网」（如关闭 AP 或 iptables 规则）真机补验**，并定义：断时暂停 / 恢复后重新 Range / 永久失败提示 三态行为。

---

## 12. RSS 与 CPU

| 指标 | 数值 | 证据 |
| :-- | :-- | :-- |
| PoC A | RSS 20.84MB，CPU 0.18s | `lapoc-full.log:111` [真机验证] |
| B2 | RSS 40.57MB（delta 29.31），CPU 0.10s | `b2-full.log:43` [真机验证] |
| B3 主套件 | RSS 26.14MB，CPU 1.67s；单播放器峰 33.52MB；双播放器峰 27.51MB | `b3-main.log:198` [真机验证] |
| B3 长稳 10 分钟 | min 16.83 / max 25.00MB，Δ8.18MB；607.96s；120 次采样 | `b3-long.log:79-86` [真机验证] |
| 55MB 上限 | 全程低于 | [真机验证] |

> 注：B2 的 40.57MB 峰值高于 B3，原因是 B2 阶段测试本身有额外缓冲/日志；以 B3 为准。长稳「请求数很少」（requests=3）说明 AVPlayer 前几段缓冲后在本地播放/Seek，仍验证了 RSS 稳定与无泄漏，但**不代表高码率长曲的持续网络压力**。

---

## 13. 代理端口与本地安全边界

| 项 | 结论 | 证据 |
| :-- | :-- | :-- |
| 监听地址 | `INADDR_LOOPBACK`（127.0.0.1），非 `0.0.0.0` | `KMLocalAudioProxy.m:179-206` [源码确认] |
| 端口 | `sin_port=0` 由内核分配，`getsockname` 取回（本轮 63121） | 同上 [真机验证] |
| 并发 | `listen(fd,16)`，超限关闭新连接 | `KMLocalAudioProxy.m:240-252` [源码确认] |
| Socket 选项 | 每连接 `SO_NOSIGPIPE=1`、`SO_RCVTIMEO=15s`、`SO_SNDTIMEO=10s`；监听 `SO_REUSEADDR` | `KMLocalAudioProxy.m:229-236,184-185` [源码确认] |
| 路径 | 仅 `/audio/<token>`，token ≥16；无任意 URL 参数（防开放代理） | `KMLocalAudioProxyConnection.m:200-277` [源码确认] |
| 响应头 | 白名单（Content-Type/Length/Range/Accept-Ranges/Connection: close），逐跳头丢弃 | `.m:414-455` [源码确认] |
| 日志脱敏 | 只记 token 前 6 位与上游 host，不记完整 URL/query/Cookie | `B3-PROXY-RESULTS.md:77` [真机验证] |
| 安全结论 | 本地回环 + 随机端口 + 随机 token + 路径白名单，构成合理的本地信任边界；**唯一缺口是 Range 解析容忍脏输入**与**无速率限制**（回环下风险低） | 综合 |

> iOS6 无 ATS，`http://127.0.0.1:PORT` 无协议层障碍（可行性报告 §1）。**不得**把代理暴露到 `0.0.0.0` 或局域网。

---

## 14. 证据分级总表（关键功能）

| 功能 | 真机验证 | 仅源码确认 | 未验证 |
| :-- | :-- | :-- | :-- |
| 通用 TLS1.2/1.3（现代主机） | ✅ samplelib/Kalimba/badssl | | |
| **TLS 到网易云（163）** | | | ✅ |
| Range 逐字节正确 | ✅ B2/B3 | | |
| M4A 尾段转发 | ✅ B3 #11 | | |
| **M4A「HTTPS 下尾部优先」** | | | ✅ |
| 双播放器并发 | ✅ B3 #14-17 | | |
| 取消（数据阶段/响应头前） | ✅ B2 #21 / B3 | | |
| **DNS/连接阶段取消时延** | | | ✅ |
| RSS/CPU | ✅ B3 + 长稳 | | |
| 背压 pause/resume | ✅ B2 #17-18 | | |
| 全局 2MB 预算触顶 | | | ✅ |
| 非 identity Content-Encoding 拒绝 | | | ✅ |
| 跨源凭证剥离 | ✅ B2 §6 | | |
| **Wi-Fi 断开/恢复** | | | ✅ |
| **声学输出** | | | ✅ |
| 代理端口/token 边界 | ✅（端口/404/410） | ✅（细节） | |
| **token 续期/URL 重解析** | | | ✅ |
| 多 LNKClient 实例 | | | ✅ |
| CA bundle 版本更新 | | ✅（仅随包替换） | ✅（更新流程） |

---

## 15. 正式集成建议

### 15.1 必须修复项（P0，未修复不得进 P3 验收）

1. **媒体分支合并策略**：不要「直接把实验版 LNKClient.m 覆盖正式版」。建议把实验版媒体能力**作为正式 LNK 的新模式合入**，或**版本化 fork 并冻结**；无论哪种，必须有「正式版行为不回归」的对照测试。
2. **控制/媒体解压隔离**：媒体请求强制 identity + `HTTP_CONTENT_DECODING=0`；控制面保持自动解压。两套分流在 `LMNetworkClient` 明确。
3. **POST `Expect:`**：正式版 POST 无 `Expect:` 处理（`LNKClient.m:703-723`），大 body 会触发 100-continue。Lumone 的 `LMRequestFactory` 对 POST 显式设 `Expect:`（空）并设 Content-Length。
4. **Range 解析严格化**：`bytes=0-abc` 必须 400，禁止静默 `0-0`。
5. **token 续期/URL 重解析**：实现 `reResolve` 闭环，覆盖真实网易云签名 URL 过期。
6. **持锁阻塞 send 修复**：`send()` 移出 `@synchronized(self)`，或改为非阻塞写 + 事件驱动。
7. **CA bundle 存在性硬断言** + 版本自检。

### 15.2 必须补测项（P0，进 P3 前）

- **NetEase 真实 TLS**：用真实 eapi 请求验证 TLS 版本/套件/证书链；确认系统栈可连则控制面优先系统栈。
- **Wi-Fi 断开/恢复**：本地可控断网，验证暂停/恢复/失败三态。
- **声学输出**：外部录音或仪器确认扬声器真实出声（B3 只有播放头代理）。
- **多 LNKClient 实例**：证明控制/媒体双实例安全。

### 15.3 可延后项（P2/P3 可选）

- HEAD 上游、Keep-Alive、多 Range、逐 token 子区间缓存。
- `LNKMediaResponse` 暴露 TLS 分段 metrics。
- 自适应缓冲/连接数、遥测。

### 15.4 集成位置（与 04 架构对齐）

- `LMNetworkClient(control)` ← 正式 LNK 整包能力；`LMNetworkClient(media)` ← 实验版媒体能力（或单实例媒体模式）。
- `LMAudioProxy*` ← 移植 `KMLocalAudioProxy*`，改名为 Lumone 命名、去掉 `B3Probe`、日志改用 `LMDiagnostics`。
- 代理端口绑定在 App 启动时一次；token 表随播放会话建立/销毁。
- `verify.sh` 增加：ca-bundle 存在、`Security` 框架链接、无动态 libcurl/ssl/crypto、无 `kumone` 字符串、代理/流符号存在、测试符号剥离。

### 15.5 明确不推荐

- **不推荐**把代理监听改为 `0.0.0.0`（安全边界破坏）。
- **不推荐**在媒体路径保留任何自动解压。
- **不推荐**在没有 NetEase TLS 实测前，宣称「现代 HTTPS 已接入」。

---

## 16. 遗留问题（进入 08）

1. NetEase 专项 TLS 未验证。
2. 实验版 LNK 与正式版分叉，合并回归风险。
3. token 续期/URL 重解析未实现。
4. Wi-Fi 断网恢复、声学输出未验证。
5. 多 LNKClient 实例未验证。
6. 取消在 DNS/连接阶段的时延未测。
7. CA bundle 无更新通道。
8. 证据不入库（`.gitignore` 排除 `evidence/`、`*.log`），不可复现。
