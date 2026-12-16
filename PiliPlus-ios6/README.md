# PiliPlus iOS 6 (`PiliPlus-ios6`)

面向已越狱 iPhone 4s（iOS 6.1.3 / armv7 / A5 / 512MB）的原生 Objective-C 第三方 B 站客户端。当前版本 `0.2.1`，已完成 Phase 0-B 的 720P MP4 播放 PoC，并进入 Phase 0-C 全协议零浪费冒烟阶段。

## 4-Tab 交互页面

- Tab 1：PoC 播放/探测调试台
- Tab 2：搜索（视频搜索 / 综合搜索，真实结果列表，点击结果回填 Tab 1 的 BV）
- Tab 3：动态（HTTP Polymer 动态流；匿名态显示需要登录 Cookie，支持刷新/加载更多）
- Tab 4：我的（账号状态、等级、硬币；刷新资料、重载 Cookie/PoC 注入文件、清图片缓存、返回 PoC 台）

URL Scheme 路由：

```text
piliplus://           -> Tab 1 PoC
piliplus://search     -> Tab 2 搜索
piliplus://dynamics   -> Tab 3 动态
piliplus://me         -> Tab 4 我的
```

## Phase 0-C 新增模块

- `PPFeedAPI`：Web WBI 推荐流两页、`search/type` 两个关键词、`search/all/v2`
- `PPReplyAPI`：纯 HTTP `reply/main`、`reply`、WBI `reply/wbi/main` 兜底、`reply/reply` 楼中楼
- `PPAuthAPI`：TV 扫码 `auth_code` 申请与一次 `poll`，日志仅记录 `auth_code` 前 6 位
- `PPImageCache`：B 站图片 URL 强制 HTTPS + `@320w_200h_1c.jpg`、无 Cookie/Referer 下载、JPEG 校验、UIImage 解码、内存/磁盘缓存
- `PPDanmakuProbe`：`dm/seg.so` 与 `comment.bilibili.com/{cid}.xml` 双路径诊断

## Phase 0-B 保留能力

- `PPVideoProxyServer`：127.0.0.1 并发 Range 代理、206 透传、backup_url 容灾
- `PPPlayerController`：单 AVPlayer/AVPlayerLayer 复用、720P 硬解、Seek、RSS/CPU
- `bash scripts/autotest.sh poc` 回归保持可用

## 构建

```bash
cd /mnt/d/workspace/agent/ios6/PiliPlus-ios6
bash scripts/build.sh && bash scripts/verify.sh
ENABLE_AUTOTEST=1 bash scripts/build.sh && bash scripts/verify.sh
```

## 真机

```bash
export DEVICE_IP=192.168.1.101
export DEVICE_PW=<root密码>
bash scripts/deploy.sh
bash scripts/autotest.sh proto
bash scripts/autotest.sh poc
```

`proto` 模式验证推荐流、搜索防风控、HTTP 评论、TV 扫码申请/轮询、JPG 封面与 UIImage 解码、非 gRPC 弹幕路径；不执行播放器链路。

## 约束

- API 固定 `Accept-Encoding: gzip`，禁止 Brotli
- 图片域名不注入 Cookie、不强制 Referer
- 严禁日志输出 Cookie、SESSDATA、bili_jct、access_key 或完整 auth_code
- 纯 Frame UI、零 AutoLayout、零离屏渲染、无 iOS 7+ API
