# WeatherIOS6（MyWeather）

iOS 6 原生风格天气应用，运行在已越狱的 iPhone 4s（iOS 6.1.3 / armv7）上。
两个数据源时代：早期只有纯 HTTP（受限于系统 TLS 1.0），现在通过
[LegacyNetworkKit](../LegacyNetworkKit/) 直连现代 HTTPS。

| 项 | 值 |
| :-- | :-- |
| 可执行文件 | `MyWeather` |
| Bundle ID | `com.you.myweather` |
| URL Scheme | `myweather://` |
| 安装位置 | `/Applications/MyWeather.app` |
| 自测日志 | `/var/mobile/WeatherIOS6.log` |
| 自测触发器 | `/var/mobile/WeatherIOS6_autotest.trigger` |

---

## 数据源

设置 → 数据源，六选一。**全部走 HTTPS**，由 LegacyNetworkKit 自带 OpenSSL 3.5.8 完成握手
（iOS 6 系统栈只支持 TLS 1.0，无法直连现代站点）。

| # | 名称 | 覆盖 | 逐时 | 逐日 | 备注 |
| :-- | :-- | :-- | :-- | :-- | :-- |
| 0 | 自动 | 全球 | ✔ | ✔ | 主源失败自动切备源 |
| 1 | Open-Meteo | 全球 | 24h | 7d | 需要经纬度 |
| 2 | 中国天气网 | 中国 | — | ✔ | 需要 cityKey，备源 |
| 3 | MET Norway | 全球 | 12h | 7d | 无需 key，逐时仅 12 条 |
| 4 | wttr.in | 全球 | 8h | 3d | 无需 key，数据粒度较粗 |
| 5 | 美国国家气象局 | 仅美国 | — | 7d | 境外城市自动退回 Open-Meteo |

**NWS 是两段式请求**：先 `/points` 拿网格地址，再拉该网格的 `forecast`。
海外坐标不做无谓请求，直接退回主源。

新增源都经过真机验证，实测输出见 `docs/` 与提交记录。

---

## 构建

```bash
cd WeatherIOS6
export THEOS=/root/theos

# 正式包（自测代码剥离）
make clean package FINALPACKAGE=1

# 自测包（编入 WIOS6_AUTOTEST 分支）
make clean package FINALPACKAGE=1 WIOS6_AUTOTEST=1
```

四条硬门禁（`TARGET_CODESIGN_FLAGS` / `gzip` / `deb_pack.sh` / `armv7`）已写进
`Makefile`，少一条只得到黑屏或 `Killed: 9`。

依赖 **LegacyNetworkKit**，通过 `include ../LegacyNetworkKit/LegacyNetworkKit.mk`
接入。构建前会自动把 `ca-bundle.crt` 拷进 `Resources/`。

---

## 真机部署

```bash
export DEVICE_IP=192.168.1.x
export DEVICE_PW=<root密码>
bash scripts/deploy_lnk.sh
```

iOS 6 的 SSH 必须带老算法与长超时：

```bash
-oConnectTimeout=25 -oStrictHostKeyChecking=no \
-oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
-oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa
```

`scp` 必须带 `-O`。`uiopen` 需要**亮屏解锁**才会真正拉起 App。

---

## 自测

触发器文件写模式名即可。宿主侧轮询日志等 `autotest: DONE`。

| 模式 | 覆盖 |
| :-- | :-- |
| `ui` | 界面控件与布局 |
| `net` | 网络：当前设置的数据源 |
| `net:<0-5>` | 网络：**临时指定数据源**（不写偏好设置） |
| `fallback` | 备源降级解析 |
| `locate` | 定位 → 取天气端到端 |
| `models` `store` `search` `settings` `homecity` `icons` | 各自模块 |

`net:<idx>` 是为真机验证新增的：这台设备没有 `defaults`/`plutil`，偏好文件是
二进制 plist，宿主无法直接改数据源，所以把索引放进触发器。

```bash
printf 'net:3\n' > /var/mobile/WeatherIOS6_autotest.trigger   # 测 MET Norway
```

判定标准：`summary: checks=N failures=0` 且 CrashReporter 无新增。

---

## 网络层迁移要点

原实现用 `NSURLConnection`，iOS 6 上 HTTPS 只能到 TLS 1.0，多数现代站点握手失败，
所以早期全部退化为纯 HTTP。迁移到 LegacyNetworkKit 后：

- 四个 URL 全部改为 `https://`
- `startRequestWithURL:` 改为发 `LNKRequest`，**delegate 回调形状保持不变**，
  上层解析代码零改动
- `geocoding` 的后台同步搜索同样改走 LNK

**踩过的坑**：原 `NSURLConnection` 路径每个回调都用 `isCurrentConnection:` 守卫，
要求 `connection != nil`。LNK 路径没有活连接对象，`connection != nil` 恒为 false，
导致所有响应被静默丢弃（表现为"请求成功但测试超时"）。修法是把解析逻辑抽成
`parseBufferAsResponse` 直接调用，状态码处理在 `handleResponse` 里等价重实现。

---

## 已知限制

- 中国天气网与 NWS 不提供逐时数据，UI 会显示空曲线
- wttr.in 的 `lang=zh` 对部分描述无效，非中文描述会被丢弃并用条件码生成中文，
  避免中文界面里出现英文
- 根分区（`/`）常年 97–98% 满，装包前先确认剩余空间
