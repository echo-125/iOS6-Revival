# LegacyNetworkKit

给 iOS 5/6（armv7）用的现代 HTTPS 网络库。自带 OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2，
全部静态链接进 App —— 系统那套只到 TLS 1.0 的栈完全不参与。

| 项 | 值 |
| :-- | :-- |
| 架构 | armv7（iPhone 4s 验证） |
| 最低系统 | iOS 6.0（`-miphoneos-version-min=6.0`） |
| 语言 | Objective-C（ARC）+ C99 |
| 运行时依赖 | 仅系统 dylib，无自建动态库 |
| 许可证 | 原创；依赖全部宽松许可，可闭源 |

---

## 为什么需要它

iOS 6 自带 `OpenSSL 0.9.8zg`（2015）与一套只支持 TLS 1.0 的网络栈。真机实测：

```
api.met.no       tlsv1 alert protocol version
wttr.in          tlsv1 alert protocol version
api.weather.gov  tlsv1 alert protocol version
api.open-meteo.com  tlsv1 alert protocol version
```

四个现代站点在设备原生栈下**全部握手失败**。LegacyNetworkKit 把这些请求
改到自带的 OpenSSL 3.5.8 上，同样四个站点全部成功（实测 `tls=825ms`）。

---

## 接入

任意 Theos 应用工程：

```makefile
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

MyApp_FILES   += $(LNK_FILES)
MyApp_CFLAGS  += $(LNK_CFLAGS)
MyApp_LDFLAGS += $(LNK_LDFLAGS)

# CA bundle 是运行时资源，必须进 App 包
before-all::
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt
```

代码里：

```objc
#import "LegacyNetworkKit.h"

[[LNKClient sharedClient] GET:@"https://api.example.com/x"
    completion:^(LNKResponse *r, NSData *data, NSError *e) {
        // 已在主线程
    }];
```

`LNKClient` 会自动在 App 包里找 `ca-bundle.crt`。找不到就必须显式设
`client.caBundlePath`，否则所有 HTTPS 请求都会因无根证书而失败。

---

## 接口

```objc
// 基础
- (LNKTask *)sendRequest:(LNKRequest *)req completion:(LNKCompletionBlock)cb;
- (LNKTask *)GET:(NSString *)url completion:(LNKCompletionBlock)cb;
- (LNKTask *)GETJSON:(NSString *)url completion:(void (^)(id, NSError *))cb;

// 文件（支持断点续传）
- (LNKTask *)downloadRequest:(LNKRequest *)req toPath:(NSString *)path
                  resumeFrom:(long long)offset
                    progress:(LNKProgressBlock)progress
                  completion:(void (^)(NSString *, NSError *))cb;

// 流式（SSE / 长轮询）
- (LNKTask *)streamRequest:(LNKRequest *)req
                    onData:(void (^)(NSData *))onData
                    onLine:(void (^)(NSString *))onLine
                onComplete:(void (^)(NSError *))onComplete;
```

`LNKRequest`：`url` / `method` / `headers` / `body` / `timeout` / `connectTimeout` / `byteRange`
`LNKResponse`：`statusCode` / `finalURL` / `headers` / `httpVersion` / `metrics` / `body`
`LNKMetrics`：`dns` / `connect` / `tls` / `firstByte` / `total` / `bytesReceived` / `bytesSent`

**线程约定**：`sendRequest` / `GET` / `download` 的 completion **在主线程**；
`streamRequest` 的 `onData` / `onLine` **在网络线程**（流式回调不该排到 UI 后面），
跨线程使用请自行拷贝。

---

## TLS 安全

**校验永远开启，没有任何关闭开关。**

```objc
CURLOPT_SSL_VERIFYPEER = 1L   // 证书链
CURLOPT_SSL_VERIFYHOST = 2L   // 主机名
CURLOPT_CAINFO = ca-bundle.crt
CURLOPT_FOLLOWLOCATION = 0L   // 手动跟随，每跳重新校验
```

根证书为 `resources/ca-bundle.crt`（curl.se `cacert.pem`，113 张）。

### 错误细分

libcurl 把所有证书问题归为一个 code 60，无法区分原因。本库通过
`CURLOPT_SSL_CTX_FUNCTION` 拿到 `SSL_CTX`，装自定义 verify callback，
在 OpenSSL 内部捕获原始 `X509_V_ERR_*`：

```objc
typedef NS_ENUM(NSInteger, LNKTLSError) {
    LNKTLSErrorCertExpired,
    LNKTLSErrorCertNotYetValid,
    LNKTLSErrorUnknownCA,
    LNKTLSErrorHostnameMismatch,
    LNKTLSErrorChainIncomplete,
    LNKTLSErrorRevoked,
    LNKTLSErrorOther
};
```

真机实测：

| 站点 | 结果 |
| :-- | :-- |
| `self-signed.badssl.com` | `UnknownCA`，`reason=self-signed certificate` |
| `expired.badssl.com` | `CertExpired`，`reason=certificate has expired` |
| `wrong.host.badssl.com` | 失败，分类落 `Other`（已知局限） |

### 重定向

上限 20 跳。跨源跳转剥离 `Authorization` / `Cookie` / `Origin` / `Referer`；
303 与 301/302+POST 转 GET 并清 body。每一跳用全新 handle，重新握手校验。

---

## 体积

| 静态库 | 大小 |
| :-- | --: |
| `libcrypto.a` | 4880 KB |
| `libssl.a` | 1136 KB |
| `libcurl.a` | 892 KB |
| `libz.a` | 75 KB |
| 合计 | **6985 KB** |

实际二进制增量约 **2 MB**（链接器只拉取被引用的目标文件）。

---

## 构建依赖库

依赖源码**必须在 WSL 原生 ext4** 编译，不要放 `/mnt/d`（DrvFS 的 0777 权限会
让 OpenSSL 的打包流程失败）。

```bash
bash scripts/fetch_deps.sh      # 下载 + SHA256 校验
bash scripts/zlib_build.sh      # zlib 1.3.2
bash scripts/openssl_build.sh   # OpenSSL 3.5.8
bash scripts/curl_build.sh      # libcurl 8.23
bash scripts/copy_artifacts.sh  # 产物拷回 prebuilt/
```

### 四个必踩的坑

**① Theos 的 clang 是 Linux 原生 clang，`-arch armv7` 无效**

它会产出 x86-64 ELF。必须用 `-target armv7-apple-ios6.0`。

**② OpenSSL `ios-cross` 硬编码 `CC => "cc"`**

`Configurations/15-ios.conf` 里写死了，且 `-isysroot` 用
`$(CROSS_TOP)/SDKs/$(CROSS_SDK)`，在 **make 阶段**才展开。
所以 `CROSS_TOP` 要在 configure 和 make **两个阶段**都 export。
建一个 shim 目录放 `cc` 包装脚本指向 Theos clang 是最省事的解法。

**③ `$TC/ar` 是旧 cctools**

会去调不存在的 `aarch64-apple-darwin14-ranlib`。必须换 `llvm-ar` / `llvm-ranlib`。

**④ SDK 自带 zlib 太老**

iOS 6.1 SDK 是 zlib 1.2.5（`ZLIB_VERNUM 0x1250`，无 `z_const`），
而 curl 8.23 要求 `>= 0x1252`。必须自编 zlib。

---

## 已知限制

- **无 HTTP/2 与 Brotli**：需另编 nghttp2 + brotli，本机还缺 cmake/pkg-config
- **无 libpsl**：cookie 域判定用 curl 默认实现
- **`wrong.host` 分类精度**：落 `Other` 而非 `HostnameMismatch`
- **流式回调不在主线程**（设计如此，见上文线程约定）

---

## 目录

```
LegacyNetworkKit/
├── include/          5 个公开头文件
├── src/              实现（LNKClient.m 是核心）
├── prebuilt/
│   ├── include/      curl/ openssl/ zlib/
│   └── lib/armv7/    4 个 .a
├── resources/        ca-bundle.crt
├── scripts/          可复现构建
├── LegacyNetworkKit.mk
├── THIRD_PARTY_NOTICES.txt
└── REPORT.md         P0–P4 实施报告（含 21 项真机验收数据）
```

## 许可证

原创代码。依赖全部宽松许可（OpenSSL Apache-2.0、curl MIT 类、zlib、Mozilla CA bundle
MPL-2.0），**可闭源分发**。详见 `THIRD_PARTY_NOTICES.txt`。

**不含任何 GPL 代码** —— 本库从零编写，未复制任何 copyleft 项目源码。
