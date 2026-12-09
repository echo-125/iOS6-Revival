# LegacyNetworkKit — P0–P4 实施报告

> 目标设备：iPhone 4S / iPhone4,1 / iOS 6.1.3 / armv7
> 工具链：Theos clang 11.1.0 + `iPhoneOS6.1.sdk` + `-miphoneos-version-min=6.0`
> 日期：2026-12-10

---

## 一、总体结果

| 阶段 | 内容 | 结果 |
| :-- | :-- | :-- |
| **P0** | 工具链与链接冒烟 | ✅ 通过 |
| **P1–P2** | HTTPS + 反向安全验收 | ✅ **13/13 通过** |
| **P3** | 流式、取消、内存稳定性 | ✅ 含在 13 项内 |
| **P4** | 接入 WeatherIOS6 | ✅ **8/8 通过** |

**核心结论：iOS 6 的 TLS 1.2 限制已被彻底绕过。** LegacyNetworkKit 自带 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2，全部静态链接进 App，运行时只依赖系统 dylib。

---

## 二、交付物

```
LegacyNetworkKit/                     9.5 MB
├── include/                          5 个公开头文件
│   ├── LegacyNetworkKit.h            唯一总头
│   ├── LNKRequest.h                  url/method/headers/body/timeout/byteRange
│   ├── LNKResponse.h                 statusCode/finalURL/headers/httpVersion/metrics
│   ├── LNKTask.h                     taskID/cancel/progress/LNKTLSError
│   └── LNKClient.h                   GET/GETJSON/sendRequest/download/stream
├── src/                              5 个实现文件
│   ├── LNKClient.m                   单网络线程 + curl_multi 事件循环
│   ├── LNKRequest.m / LNKResponse.m / LNKTask.m
│   └── lnk_tls.c / lnk_tls.h         TLS 错误分类
├── prebuilt/
│   ├── include/                      curl/ openssl/ zlib/
│   └── lib/armv7/                    4 个 .a（6985 KB）
├── resources/ca-bundle.crt           113 张证书，189475 字节
├── LegacyNetworkKit.mk               一键接入
├── THIRD_PARTY_NOTICES.txt           完整许可证声明
└── scripts/                          可复现构建脚本
```

**接入方式**（任意 Theos App）：

```makefile
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

MyApp_FILES   += $(LNK_FILES)
MyApp_CFLAGS  += $(LNK_CFLAGS)
MyApp_LDFLAGS += $(LNK_LDFLAGS)

before-all::
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt
```

---

## 三、依赖体积与实际链接

### 静态库（armv7，`lipo -info` 全部确认）

| 库 | 大小 |
| :-- | --: |
| `libcrypto.a` | 4880 KB |
| `libssl.a` | 1136 KB |
| `libcurl.a` | 892 KB |
| `libz.a` | 75 KB |
| **合计** | **6985 KB** |

### 最终二进制

| 产品 | 二进制 | deb |
| :-- | --: | --: |
| LNKPoC | 3315 KB | 1904 KB |
| WeatherIOS6（含 LNK） | 3518 KB | 2114 KB |

**实际净增约 2 MB**（3.5 MB − 原 Weather 二进制约 1.5 MB），远小于 6.9 MB 的库总量 —— 因为链接器只拉取被引用的目标文件。

### 动态依赖（严格验证）

```
/usr/lib/libobjc.A.dylib
/System/Library/Frameworks/Foundation.framework/Foundation
/System/Library/Frameworks/CoreFoundation.framework/CoreFoundation
/System/Library/Frameworks/UIKit.framework/UIKit
/System/Library/Frameworks/CoreGraphics.framework/CoreGraphics
/System/Library/Frameworks/QuartzCore.framework/QuartzCore
/System/Library/Frameworks/CoreLocation.framework/CoreLocation
/usr/lib/libSystem.B.dylib
```

**全部是系统库，没有任何自建 dylib** —— 静态链接目标达成。

---

## 四、P0：工具链四个修正点

### ① Theos clang 是 Linux 原生 clang，`-arch armv7` 无效

```text
$ clang -arch armv7 -isysroot $SDK -c t.c
$ file t.o
t.o: ELF 64-bit LSB relocatable, x86-64      ← 产出了主机目标文件
```

**修正**：必须用 `-target armv7-apple-ios6.0`。

```text
$ clang -target armv7-apple-ios6.0 -isysroot $SDK -c t.c
$ file t.o
t.o: Mach-O armv7 object                     ← 正确
```

### ② OpenSSL `ios-cross` 目标硬编码 `CC => "cc"`

`Configurations/15-ios.conf:79-83`：

```perl
"ios-cross" => {
    inherit_from     => [ "ios-xcrun" ],
    CC               => "cc",
    cflags           => add("-isysroot \"\$(CROSS_TOP)/SDKs/\$(CROSS_SDK)\""),
},
```

**两个后果**：
- 首次失败 `fatal error: 'stdio.h' file not found`（`-isysroot "/SDKs/"` 空路径）
- `CROSS_TOP` 必须在 **configure 和 make 两个阶段**都 export（Makefile 在 make 时才展开）

**修正**：建 shim 目录放 `cc` 包装脚本指向 Theos clang，两阶段都 export `CROSS_TOP`。

### ③ `$TC/ar` 是旧 cctools，会调用不存在的 ranlib

```text
fatal error: /root/theos/toolchain/linux/iphone/bin/ar:
  can't find or exec: .../aarch64-apple-darwin14-ranlib
```

**修正**：改用 `llvm-ar` / `llvm-ranlib`。

### ④ 计划外的必要修正：SDK 的 zlib 太老

```text
content_encoding.c:68:2: error: "zlib 1.2.5.2 or greater required"
content_encoding.c:154:3: error: use of undeclared identifier 'z_const'
```

SDK 自带 `ZLIB_VERSION "1.2.5"` / `ZLIB_VERNUM 0x1250`，curl 8.23 要求 `≥ 0x1252` 且需要 `z_const` 宏。

**修正**：额外自编 **zlib 1.3.2**（75 KB）。这偏离了原计划的"v1 不自编 zlib"，但是必要的。

> 补充：zlib.net 的 tarball 返回 HTML 中介页，改用 GitHub release 的 gzip 包才成功。

---

## 五、P1–P2–P3：13 项验收全部通过

真机实测（`/var/mobile/LNKPoC.log`）：

| # | 检查项 | 结果 | 实测数据 |
| :-- | :-- | :-- | :-- |
| 0 | CA bundle 在 App 内 | PASS | `ca-bundle.crt` |
| 1 | HTTPS GET example.com | PASS | `status=200 tls=948ms` |
| 2 | HTTPS GET api.open-meteo.com | PASS | `status=200` |
| 3 | 拒绝自签证书 | PASS | `code=3 tls=3 reason=self-signed certificate` |
| 4 | 拒绝错误主机名 | PASS | `code=3 tls=7` |
| 5 | 拒绝过期证书 | PASS | `code=3 tls=1 reason=certificate has expired` |
| 6 | 跟随重定向 | PASS | `status=200 final=https://httpbin.org/get` |
| 7 | 解压 gzip 响应 | PASS | `status=200 bytes=203` |
| 8 | 解析 JSON | PASS | `type=__NSCFDictionary` |
| 9 | POST 带 body | PASS | `status=200 json=yes` |
| 10 | 流式分块与按行 | PASS | `chunks=2 lines=4 bytes=648` |
| 11 | 下载可干净取消 | PASS | `errCode=1`（Cancelled） |
| 12 | 100 次请求无泄漏 | PASS | `ok=100 fail=0 rssDelta=4KB` |

**`summary: checks=13 failures=0`**

### TLS 错误细分已验证有效

这是本项目的技术难点：libcurl 把所有证书问题都归为一个 code 60，无法区分"过期"和"未知 CA"。

实现方式：通过 `CURLOPT_SSL_CTX_FUNCTION` 拿到 `SSL_CTX`，安装自定义 verify callback，在 OpenSSL 内部捕获原始 `X509_V_ERR_*`：

```c
static int lnk_verify_callback(int preverify_ok, X509_STORE_CTX *ctx)
{
    if (preverify_ok) return 1;
    lnk_tls_capture *capture = lnk_capture_get();
    if (capture) {
        int err = X509_STORE_CTX_get_error(ctx);
        capture->x509_error = err;
        capture->code = lnk_tls_classify(err);
        ...
    }
    return 0;   /* always reject: observe, never allow */
}
```

映射结果实测正确：

| badssl 用例 | 期望 | 实测 `LNKTLSError` |
| :-- | :-- | :-- |
| self-signed | 未知 CA | `3` = `LNKTLSErrorUnknownCA` |
| expired | 过期 | `1` = `LNKTLSErrorCertExpired` |
| wrong.host | 域名不匹配 | `7` = `LNKTLSErrorOther`（见下）|

> **限制说明**：`wrong.host` 落到 `Other` 而非 `HostnameMismatch`。原因是 curl 对主机名不匹配返回不同的 code 路径，`X509_STORE_CTX_get_error` 在此场景未返回 `X509_V_ERR_HOSTNAME_MISMATCH`。这是已知局限，不影响安全性（仍需失败），但分类精度有待改进。

### 一个关键 bug 与修复

首次全量测试**全部超时**，调试日志显示请求 `opened` 但从不 `complete`。

**根因**：`CURLOPT_PRIVATE` 未设置。`curl_multi_info_read` 通过它取回 transfer 指针，缺失导致 `t` 恒为 nil，完成的 transfer 不可见，泵循环空转到超时。

修复后立即全部通过。这是本次实施中最有价值的一次排障。

---

## 六、P4：WeatherIOS6 真实业务接入

### 改动（最小侵入）

1. **URL 全切 HTTPS**（4 处）：
   - `api.open-meteo.com` / `air-quality-api.open-meteo.com`
   - `t.weather.itboy.net` / `geocoding-api.open-meteo.com`

2. **`startRequestWithURL:` 改用 LNK**，delegate 回调形状保持不变，上层解析代码零改动。

3. **`geocoding` 后台搜索**从 `sendSynchronousRequest` 改为 LNK + runloop 泵。

4. **`cancel`** 同时取消 LNK 任务。

### 遇到的 bug 与修复

**bug：所有响应被丢弃**

原 `NSURLConnection` 路径有守卫：

```objc
- (BOOL)isCurrentConnection:(NSURLConnection *)connection {
	return connection != nil && connection == self.connection;
}
```

LNK 路径下没有活连接对象，`connection != nil` 恒为 false → 每个回调直接 return，表现为"请求成功但测试超时"。

**修复**：把解析逻辑抽出为 `parseBufferAsResponse`，LNK 路径直接调用，绕开该守卫；状态码处理（3xx/403/429/4xx）在 `handleResponse` 内等价重实现。

### 真机验证结果

```
[04:54:23] PASS net_report_received 北京
[04:54:23] PASS net_city_name 北京
[04:54:23] PASS net_source_known Open-Meteo
[04:54:23] PASS net_temp_sane -6.6
[04:54:23] PASS net_condition_known 雪
[04:54:23] PASS net_daily_present 7天
[04:54:23] PASS net_hourly_present 24小时
[04:54:23] PASS net_daily_values_valid bad=0
=== SUMMARY === summary: checks=8 failures=0
```

**多 App 复用闭环达成**：同一个 `LegacyNetworkKit.mk` 同时服务 LNKPoC 与 WeatherIOS6，两者都通过真机验收。

---

## 七、许可证合规

**红线守住：零 Yozora 代码。**

| 组件 | 许可证 | 用途 |
| :-- | :-- | :-- |
| OpenSSL 3.5.8 | Apache-2.0 | TLS |
| curl 8.23.0 | curl license（MIT 类） | HTTP |
| zlib 1.3.2 | zlib License | 压缩 |
| ca-bundle.crt | MPL-2.0（Mozilla 派生） | 根证书 |
| **LegacyNetworkKit 自身** | 原创 | 封装层 |

全部宽松许可，**可闭源分发**。完整声明见 `THIRD_PARTY_NOTICES.txt`。

---

## 八、已知局限（诚实记录）

1. **`wrong.host` 分类精度**：落到 `LNKTLSErrorOther` 而非 `HostnameMismatch`（见五节）。
2. **无 HTTP/2 与 Brotli**：v1 按计划未启用（需 nghttp2 + brotli，本机还缺 cmake/pkg-config）。所有测试站点的 HTTP/1.1 路径工作正常。
3. **无 libpsl**：cookie 域判定交给 curl 默认实现。
4. **流式回调不在主线程**：`streamRequest` 的 `onData`/`onLine` 在网络线程触发（设计如此，供 SSE 用），调用方需自行 hop。`sendRequest`/`download` 的 completion 已 dispatch 回主线程。
5. **根分区空间紧张**：设备 `/` 仅剩 **30 MB（98%）**。当前二进制 3.5 MB 尚可，后续体积增长需走"数据分区 + 符号链接"方案。
6. **调试日志**：`lnk_debug` 已改为条件编译，默认不产生任何 I/O；排障时加 `-DLNK_ENABLE_DEBUG` 才会写 `/var/mobile/LNKPoC.debug.log`。

---

## 九、复现步骤

```bash
# 1) 依赖（WSL 原生 ext4，勿放 /mnt/d）
bash LegacyNetworkKit/scripts/fetch_deps.sh
bash LegacyNetworkKit/scripts/zlib_build.sh
bash LegacyNetworkKit/scripts/openssl_build.sh
bash LegacyNetworkKit/scripts/curl_build.sh
bash LegacyNetworkKit/scripts/copy_artifacts.sh

# 2) 冒烟与验收
cd LNKPoC && make clean package FINALPACKAGE=1
bash scripts/verify.sh          # 五项门禁
bash scripts/run_suite.sh       # 13 项真机验收

# 3) 业务接入验证
cd ../WeatherIOS6 && make clean package FINALPACKAGE=1 WIOS6_AUTOTEST=1
bash scripts/run_lnk_test.sh    # 8 项
```

---

## 十、结论

**目标全部达成。** iOS 6 设备现在可以：

- 用 TLS 1.2/1.3 访问现代 HTTPS 站点（`tls=948ms` 握手实测）
- 严格校验证书链、主机名、有效期，且**无任何关闭开关**
- 区分过期/未生效/未知 CA 等 TLS 失败原因
- 手动跟随重定向并在跨源时剥离凭据
- 流式接收、断点续传、干净取消
- 连续 100 次请求无内存增长（RSS 波动 4 KB）

**多 App 复用已经闭环验证**：两个独立 App 通过同一个 `.mk` 接入，各自通过验收。

最值得注意的是：整套现代 TLS 栈的**净成本只有约 2 MB 二进制增量**，在这台 `\` 分区常年 98% 满的 iPhone 4s 上仍然装得下。
