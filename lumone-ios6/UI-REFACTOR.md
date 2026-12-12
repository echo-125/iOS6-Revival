# Lumone iOS 6 — Obsidian Studio UI 重构（2026-12-12）

> 目标：零打包增量热推真机，完成暗夜数播风 UI 全面重构与既有 UI 缺陷修复。
> 结论：**PASS**。真机热推纯净二进制，`suite=all` 108/108、UI 门禁全绿、登录态存活。

---

## 1. 交付状态

- 设备：iPhone 4s (iPhone4,1) / iOS 6.1.3 / armv7，`/var/mobile/LegacyApps/LumoneIOS6.app`
- 部署方式：增量编译 + `ldid -Hsha1 -S` + SSH 原子覆盖（`LumoneIOS6.new` → `mv -f`），**未生成 `.deb`/`.ipa`**
- 最终纯净二进制：`FINALPACKAGE=1 ENABLE_AUTOTEST=0`，3,801,648 bytes，sha256 `67fad20996c5c14ff5c766b979dda584d7a252d38c3e5ab15329d9dfb6403051`（与设备侧 openssl 校验一致，`evidence/ui/binary-sha256.txt`）
- 冷启动日志：`session: loggedIn=1`、`PROXY listening 127.0.0.1:64832`、`ui: root ready rss=15.4 MB`，无新增 CrashReporter（`evidence/ui/device-launch.log`）
- 与 `kumone-ios6` / `KumoneAlarmHook` 共存，未触碰封版工程

## 2. 视觉与交互重构

1. **基础系统**（`LMTheme` / `LMIconFactory` / `LMImageLoader` / `LMMiniPlayerBar` / `LMNavController`）
   - 暗夜调色板：`#0B0C0F / #15171D / #1C2029 / #F2B43B / #38BDF8` 等 21 个不透明色 token。
   - 全部圆角卡片、胶囊、56pt 圆形琥珀播控、占位封面、浅灰 `›`、Tab 选中光带均在 CoreGraphics 中一次性预烘焙并缓存；滚动路径零 `cornerRadius/shadow/masksToBounds/borderWidth`。
   - 导航栏纯平 `#0D0E11` + 1px 底线，标题左对齐 18pt Medium；TabBar 纯平 + 24×2.5pt 琥珀光带；MiniPlayer 48pt、38pt 封面、2pt 顶部进度线（≤2Hz）。
2. **播放页 / 歌词**
   - 固定 44pt 顶栏：`∨` 收起、居中传输徽章（HTTPS 代理/直连/酷狗/酷我/pyncmd/本地曲库）、睡眠与队列。
   - 248pt 固定视窗：248×248 预烘焙 10pt 封面，点击 0.15s 交叉淡入歌词。
   - 歌词严格居中：当前句 17pt 琥珀、译文 13pt、非当前句 14pt 弱化，行高 44pt、上下 102pt inset，裁剪在视窗内；右下 `译` 胶囊切换译文。
   - 5 键对称主控、56pt 圆形播放键、心形收藏、280pt 进度与两端 Menlo 时间。
3. **发现 / 搜索 / 本地 / 歌单**
   - 发现：顶栏日期胶囊，2+3 快捷卡（每日推荐带琥珀微光带/日历、私人 FM/电波、心动/雷达/云盘），`我的歌单` 分组头 + 64pt 列表行。
   - 搜索：移除 `UISearchBar`，100% 自绘深色胶囊输入框、深色键盘、清空/取消、4 分段。自动化断言确认全树无系统搜索栏。
   - 本地：导航右侧「扫描」，44pt 工具条（`▶ 播放全部` + 计数 + 排序态胶囊），56pt 曲目行。
4. **我的页与二级页**
   - 资料卡（首字母圆徽章/昵称/绿红状态点/`›`）+ 三组卡片（曲库与服务、播放与存储、系统与诊断），分组卡片预烘焙、内缩 1px 细线，所有 Cell 不使用系统 `DisclosureIndicator`。
   - 音源管理增加存活状态点（存活/不可用/未测，持久化）与「探活」；队列/闹钟/扫码统一纯平导航、胶囊按钮与返回/关闭键。

## 3. 自动化与门禁

- `suite=all`：**checks=108 failures=0**（`evidence/ui/autotest-all.log`），无新增 CrashReporter。
- P4 新增 10 组硬断言（平面导航/Tab、自绘搜索、2+3 卡片、歌单分组头、本地工具条/占位图、我的分组卡/无系统箭头、5 键与圆形播控、传输徽章、歌词居中裁剪、音源状态点、滚动路径 opaque），p4: **42/42**。
- 切歌主线程（清理后台代理流后稳态）：**max 6.61 ms**（<12ms）。
- 运行内存：suite 结束 47.89 MB（<55MB）；冷启动 root ready 15.4 MB。
- UI/二进制轻量门禁（`scripts/ui_gate.sh`，`evidence/ui/gate.log`）：
  - ARM V7 / EXECUTE / PIE、`LC_VERSION_MIN_IPHONEOS 6.0`、`ldid` sha1；
  - iOS 7+ 禁用符号 6 项全 0、无动态 libcurl/libssl/libcrypto、Security.framework 已链接；
  - `LMAutotest`/`LMTestSuite`/`debugForceDailyFailure` 剥离为 0；
  - `Sources/UI` 零 `layer.cornerRadius/masksToBounds/shadowOpacity/borderWidth`、零 clearColor 背景、零 `UISearchBar`；
  - 无 `kumone` 字面量、`INADDR_ANY`、`AVPlayer.volume`。

## 4. 本轮提交

```
475a54b feat(lumone-ui): Obsidian 基础视觉（暗夜调色板/预烘焙图标/平面导航与Tab/迷你播放条）
c89cf68 feat(lumone-ui): 播放页与歌词重构（Hi-Fi 传输徽章/圆形播控/居中歌词）
9321969 feat(lumone-ui): 发现/搜索/本地/歌单页重构（2+3 卡片网格、自绘搜索、紧凑工具条）
359eb2a feat(lumone-ui): 我的页分组卡片与二级页统一（音源探活/队列/闹钟/扫码）
8bbb1b7 test(lumone-ui): P4 重构断言、p3 计时隔离与轻量 UI 门禁
```

## 5. 说明与后续

- 本轮只做真机热推，**没有生成新的 `.deb` / `.ipa`**；正式发布包仍为 P6 的 2.0.0（修复前二进制），需要时按 `bash scripts/build.sh` + `bash scripts/verify.sh p6` 重建。
- 自动化已覆盖结构与静态红线；最终视觉观感请以真机截图人工确认为准（本轮未内置截图工具）。
- 回滚：重新热推旧二进制或重装 P6 的 `.deb` 即可；登录态文件未改动。

---

## 6. 实机精修轮 2（2026-12-12 19:xx，按真机截图）

1. **去掉「播放全部」蓝色 Emoji**：`LMTrackListVC` / `LMLocalMusicVC` 改为 `LMIconPlay` 深色矢量三角 `UIImage` + 居中标题（`imageEdgeInsets/titleEdgeInsets`），gate 新增 `▶ 播放全部` 零命中检查。
2. **预烘焙画布色**：`LMTheme` 增加 `LMImageCapsuleOnCanvas` / `LMImageCircleOnCanvas` / `LMImagePlaceholderCoverOnCanvas` / `LMImageToggle` 与 `LMColorCacheKey`，缓存键按底色区分；`LMImageLoader` 新增 side/radius/canvas 通用加载与 canvas-aware 本地封面预烘焙：
   - 我的资料卡头像 → `#15171D`；
   - 本地工具栏播放/排序胶囊 → `#12141A`（新增 `LMColorToolbar`）；
   - MiniPlayer 38×38 占位/封面 → `#161920`；
   - 播放页 248×248 封面/徽章/译文胶囊 → `#08090C`。
3. **我的页排版与首字符**：设置行标题固定 140pt、右侧副文案 72pt，间距 8pt；首字符跳过空格/标点/横杠，`-ecHo-X-` → `E`，并按文字尺寸在 44pt 圆徽章内水平垂直居中。
4. **闹钟页重做**：自绘深色琥珀 `LMImageToggle`（51×31，右内边距 12pt，与标题垂直居中）；移除 `UIDatePicker`，改为 `#15171D` 圆角数字时钟卡（等宽字 42pt `HH : MM`，封版轮由 Menlo 改为 `CourierNewPS-BoldMT`——iOS 6 无 Menlo，原写法会让 42pt 数字坍缩为 17pt）、小时/分钟各上下 44×30 琥珀 `+/-`（TouchDown 立即步进 + 0.14s 长按连调）、`07:00/07:30/08:00` 快捷胶囊；状态行显示下次响铃（今天/明天）与上次来源，「试听铃声」胶囊位于 MiniPlayer 之上，外层 `UIScrollView` 可滚动兼容；改动即时持久化并重排闹钟。
5. **每日推荐头图与高亮**：页头改为琥珀日历图标 + 当日 `M/d` 日期（52×52 圆角卡）；当前曲判断从「队列下标相等」改为「双方 `globalKey` 非空且字符串相等」，`爱呀` 在播时不再误亮 `被忘却的你和我`。

**精修轮验证**：p4 **45/45**（新增 Me 排版/首字符、矢量播放图标、闹钟深色时钟断言）、`suite=all` **111/111 failures=0**、切歌 max **10.78 ms**、suite RSS **44.55 MB**、gate PASS。最终纯净二进制 3,835,024 bytes，sha256 `fc6f8bcf79c8fe5782ed056dc44fdedc9b1671f14e725efc86469456d6060011`，设备冷启动 `loggedIn=1`、代理 `127.0.0.1:65018`、RSS 15.3 MB，无新增 CrashReporter。