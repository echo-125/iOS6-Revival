---
name: ios6-jailbreak-app
description: 在已越狱的 iPhone 4s（iOS 6.1.3 / armv7）上从零开发、交叉编译、SSH 推送安装并在真机上自动化自测一个原生 Objective-C App。当任务涉及 iOS 6、iPhone 4s / iPhone4,1、armv7、Theos、iPhoneOS6.1.sdk、.deb 装机、dpkg / uicache / uiopen、越狱设备上运行 App 或跑真机回归时使用。
---

# 在 iOS 6.1.3 越狱设备上做出一个能跑的 App

目标机是 **iPhone 4s（`iPhone4,1`，iOS 6.1.3，32 位 `armv7`，512 MB）**，已越狱并装有 Cydia 与 OpenSSH。

本文件自带全部可复制模板与**从零搭建工具链的步骤**。假设你在一台**全新的机器**上：没有 Theos、没有 iOS SDK、没有交叉编译链、没装 `sshpass`。照第 0 步把环境装出来，再走第 1~4 步，就能得到一个在真机上能启动、能交互、能被脚本自动验证的 App。

> **不要假设目标机器上有任何本仓库的东西。** 下文凡是出现路径，都标注了它是"需要你新建/下载"还是"装好后自然存在"。

## 0. 从零装环境

整条链一共四样东西，缺一样就编不出包：**Theos 框架**、**iOS 交叉编译链**、**iPhoneOS6.1.sdk**、**几个 apt 包**。

### 0.1 宿主机前提

编译必须跑在 **Linux** 上（原生 Linux、WSL2、或 Mac 上的 Linux 虚拟机都行）。下面给的命令按 **Debian/Ubuntu** 写。

如果你的机器是 Windows，先装 WSL2 和一个 Ubuntu：

```powershell
wsl --install -d Ubuntu-26.04
```

装完确认进得去、并且是**普通用户**而不是 root（原因见 0.2）：

```bash
wsl -d Ubuntu-26.04 -- bash -lc 'whoami; uname -m'
```

**完成标准**：`whoami` 不是 `root`，`uname -m` 是 `x86_64` 或 `aarch64`。记下这个架构，0.3 要用它选工具链。

### 0.2 装 Theos

**Theos 的官方安装器会主动拒绝 root**，源码里写死了这条：

```text
Theos should NOT be installed with or run as root (su/sudo)!
  - Please re-run the installer as a non-root user.
```

所以用普通用户安装。以下命令在 WSL/Ubuntu 里直接执行（不是 PowerShell）：

```bash
# 1) 系统依赖。缺 libtinfo 会导致交叉编译链跑不起来。
sudo apt-get update
sudo apt-get install -y build-essential fakeroot rsync curl perl git \
    libxml2-utils libtinfo6 sshpass unzip zip

# 2) 用官方安装器（会自动装好 Theos + 工具链）
bash -c "$(curl -fsSL https://raw.githubusercontent.com/theos/theos/master/bin/install-theos)"
```

安装器会把 Theos 放到 `~/theos`，并往你的 `~/.bashrc` 写入 `export THEOS=~/theos`。装完**重新登录或 `source ~/.bashrc`**，然后确认：

```bash
echo "$THEOS"                        # 应指向你的 theos 目录
ls "$THEOS/makefiles/common.mk"      # 存在即框架就位
ls "$THEOS/toolchain/linux/iphone/bin/clang"   # 存在即工具链就位
```

安装器没自动装到工具链（老版本或断网）时，手动补：

```bash
# x86_64 机器：
curl -L https://github.com/L1ghtmann/llvm-project/releases/latest/download/iOSToolchain-x86_64.tar.xz \
  | tar -xJ -C "$THEOS/toolchain/"
# aarch64 机器（Apple Silicon 上的 Linux 虚拟机）：
curl -L https://github.com/L1ghtmann/llvm-project/releases/latest/download/iOSToolchain-aarch64.tar.xz \
  | tar -xJ -C "$THEOS/toolchain/"
```

解压后必须落在 `$THEOS/toolchain/linux/iphone/bin/`，Theos 就是按这个路径找编译器的。

**完成标准**：`"$THEOS/toolchain/linux/iphone/bin/clang" --version` 打印出 `clang version 11.x` 并带 `L1ghtmann/llvm-project`。

### 0.3 装 iPhoneOS 6.1 SDK（最容易卡住的一步）

**官方 SDK 源 `theos/sdks` 不提供 iOS 6.1**。它的发行版只有 10.3 及更高版本（10.3、11.4、12.4、13.7、14.5、15.6、16.5）。所以 `$THEOS/bin/install-sdk 6.1` 会直接告诉你"不提供"，这是预期行为，不是网络问题。

6.1 SDK 要从第三方归档仓库取。`qianjigui/iOS-sdks` 与 `Sn0wCooder/theos-sdks` 都收录了它，但**它们把 SDK 以分卷 zip 的形式存放**（`iPhoneOS6.1.sdk.zip.001/.002/.003`），不能直接当目录用，必须拼回去再解压。

先只把需要的那一个 SDK 拉下来（不拉整个仓库，能省几个 G）：

```bash
WORK=~/ios6-sdk-build && mkdir -p "$WORK" && cd "$WORK"
git clone --filter=blob:none --no-checkout --depth 1 \
    https://github.com/qianjigui/iOS-sdks.git sdkrepo
cd sdkrepo
git sparse-checkout init --cone
git sparse-checkout set iPhoneOS6.1.sdk
git checkout
```

拼回分卷并解压（`unzip` 不认 `.001` 这种分卷命名，必须先 `cat` 拼成一个完整 zip）：

```bash
cd ~/ios6-sdk-build
cat sdkrepo/iPhoneOS6.1.sdk/iPhoneOS6.1.sdk.zip.00{1,2,3} > combined.zip
mkdir -p sdk-out
unzip -q combined.zip -d sdk-out
# 结果：sdk-out/iPhoneOS6.1.sdk/
```

装进 Theos：

```bash
mkdir -p "$THEOS/sdks"
cp -a ~/ios6-sdk-build/sdk-out/iPhoneOS6.1.sdk "$THEOS/sdks/"
```

**完成标准**：下面三条全部成立，缺一条都别往下走。

```bash
ls "$THEOS/sdks/iPhoneOS6.1.sdk/SDKSettings.plist"   # SDK 元数据在
ls "$THEOS/sdks/iPhoneOS6.1.sdk/usr/lib"             # 库目录在
du -sh "$THEOS/sdks/iPhoneOS6.1.sdk"                 # 约 500 MB 量级
```

如果解压出来只有几百 KB，说明分卷没拼全——回头检查 `ls sdkrepo/iPhoneOS6.1.sdk/` 是不是有三个分片，并确认你的 `cat` 覆盖了全部。

### 0.4 四个 apt 包各自负责什么

装漏了会以"看起来像代码错误"的方式报错，所以单独说清楚：

| 包 | 少了会怎样 |
| :-- | :-- |
| `fakeroot` | `deb_pack.sh` 跑不起来，打包直接失败 |
| `sshpass` | 无法免交互 SSH 到手机，装机步骤全断 |
| `libxml2-utils` | 没有 `xmllint`，`verify.sh` 的 plist 检查报 `command not found` |
| `libtinfo6` | 交叉编译链的 `clang` 起不来，报缺共享库 |

**第 0 步总完成标准**：下面四条命令**全部有输出且不报错**，才算环境可用——在这之前不要开始写业务代码。

```bash
"$THEOS/toolchain/linux/iphone/bin/clang" --version | head -1
ls "$THEOS/sdks/iPhoneOS6.1.sdk/SDKSettings.plist"
command -v sshpass dpkg-deb fakeroot xmllint curl git unzip
sshpass -V | head -1
```

### 0.5 四个硬约束（违反任何一条都只会得到黑屏或闪退）

| 门禁 | 必须做的 | 违反的后果 |
| :-- | :-- | :-- |
| **SHA-1 签名** | `TARGET_CODESIGN_FLAGS := -Hsha1 -S` | 内核直接杀掉进程，表现为 `Killed: 9` |
| **gzip 压缩** | `THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip` | 设备上的 `dpkg` 不认 `xz`/`zstd`，装不上 |
| **打包换权** | `_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh` | WSL 的 `/mnt/d` 是 DrvFS，目录权限 `0777`，`dm.pl` 报 `bad permissions 777` |
| **armv7 + iOS 6.0** | `TARGET := iphone:clang:6.1:6.0` 且 `ARCHS := armv7` | 装上了也启动不了 |

语言只能是 **Objective-C（或 C/C++）**。Swift、SwiftUI、Flutter、React Native、Xamarin 在这台机器上**没有运行时的可能**，不要尝试。

> 上面四条写进每个工程的 `Makefile`。如果你**在 Mac 上**、或**从 Windows 原生运行**而不是 WSL 下的 Linux，`deb_pack.sh` 那条可以去掉（不再是 DrvFS），但另外三条一条都不能少。本文件其余部分按 Linux/WSL 写。

---

## 1. 建工程：复制这 10 个文件

在任意你放代码的目录下建出下面的结构，例如 `~/projects/HelloIOS6`。把模板里的 `APPNAME` 全部替换成你的 App 名（纯 ASCII，例如 `MyApp`），`com.example.myapp` 换成你的 bundle id（小写，全局唯一——它会成为 `/Applications/` 下的目录名和私有文件的命名空间）。

```text
HelloIOS6/
├── Makefile
├── control
├── main.m
├── AppDelegate.h
├── AppDelegate.m
├── RootViewController.h
├── RootViewController.m
├── Resources/Info.plist
├── layout/DEBIAN/postinst
└── scripts/deb_pack.sh
```

### Makefile

```makefile
# 不要写死 /root/theos：用当前用户的 $HOME，这样谁 clone 到哪都能编。
# 已经 export THEOS 的机器会用环境变量里的值（?= 只在未设置时生效）。
export THEOS ?= $(HOME)/theos
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = APPNAME

APPNAME_FILES = main.m AppDelegate.m RootViewController.m
APPNAME_FRAMEWORKS = UIKit Foundation CoreGraphics
APPNAME_CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/application.mk

after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/Applications/APPNAME.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/APPNAME.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
```

- 用不到的框架不要留着：`AVFoundation` 要用音频才加，**且必须同时加 `CoreMedia`**（`AVFoundation` 只前向声明 `CMTime`，否则链接报 `_CMTimeGetSeconds` 未定义）。
- 新增源文件要手动加进 `APPNAME_FILES`，Theos 不会自动扫描。
- `application.mk` 会把 App 装到 `/Applications/APPNAME.app`，这是能被 SpringBoard 识别的唯一位置。

### control

```text
Package: com.example.myapp
Name: APPNAME
Version: 0.0.1
Architecture: iphoneos-arm
Description: 一句话说明这个 App 是干什么的
Maintainer: yourname
Author: yourname
Section: Utilities
```

### Resources/Info.plist

`CFBundleExecutable` 必须与 `APPLICATION_NAME` 一致。**`CFBundleURLTypes` 一定要配**——这是 iOS 6 上唯一不需要注入就能从 SSH 远程拉起 App 的办法（见第 4 步）。

```xml
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
	<key>CFBundleDevelopmentRegion</key>
	<string>zh_CN</string>
	<key>CFBundleDisplayName</key>
	<string>APPNAME</string>
	<key>CFBundleExecutable</key>
	<string>APPNAME</string>
	<key>CFBundleIdentifier</key>
	<string>com.example.myapp</string>
	<key>CFBundleInfoDictionaryVersion</key>
	<string>6.0</string>
	<key>CFBundleName</key>
	<string>APPNAME</string>
	<key>CFBundlePackageType</key>
	<string>APPL</string>
	<key>CFBundleShortVersionString</key>
	<string>0.0.1</string>
	<key>CFBundleSignature</key>
	<string>????</string>
	<key>CFBundleSupportedPlatforms</key>
	<array>
		<string>iPhoneOS</string>
	</array>
	<key>CFBundleVersion</key>
	<string>1</string>
	<key>CFBundleURLTypes</key>
	<array>
		<dict>
			<key>CFBundleURLName</key>
			<string>com.example.myapp</string>
			<key>CFBundleURLSchemes</key>
			<array>
				<string>myapp</string>
			</array>
		</dict>
	</array>
	<key>LSRequiresIPhoneOS</key>
	<true/>
	<key>MinimumOSVersion</key>
	<string>6.0</string>
	<key>UIDeviceFamily</key>
	<array>
		<integer>1</integer>
	</array>
	<key>UIRequiredDeviceCapabilities</key>
	<array>
		<string>armv7</string>
	</array>
	<key>UISupportedInterfaceOrientations</key>
	<array>
		<string>UIInterfaceOrientationPortrait</string>
	</array>
</dict>
</plist>
```

想上图标就再放 `Resources/Icon.png`（57×57）与 `Resources/Icon@2x.png`（114×114），并在 plist 加：

```xml
	<key>CFBundleIconFiles</key>
	<array>
		<string>Icon.png</string>
		<string>Icon@2x.png</string>
	</array>
	<key>UIPrerenderedIcon</key>
	<true/>
```

### layout/DEBIAN/postinst

装完必须刷新图标缓存，否则桌面上看不见。**这个文件和所有 `.sh` 都必须是 LF 换行**，否则设备上的 `/bin/sh` 会报 `: not found`。

```sh
#!/bin/sh
su mobile -c /usr/bin/uicache >/dev/null 2>&1 || /usr/bin/uicache >/dev/null 2>&1 || true
exit 0
```

### scripts/deb_pack.sh

原样复制即可（它按参数找 staging 目录，不认死工程名）。这是 DrvFS 权限门禁的解法：套一层 `fakeroot`，把权限归一化后再交给 `dm.pl`。

它通过 `$THEOS` 环境变量定位 `dm.pl`，**不写死路径**，所以任何机器都能用。`make` 会把 `THEOS` 传进来；如果你手动单独跑它，先 `export THEOS=...`。

```bash
#!/usr/bin/env bash
set -euo pipefail

# 用 $THEOS 找 dm.pl，不要写死 /root/theos —— 别人的 Theos 不在那个位置。
if [[ -z "${THEOS:-}" || ! -d "$THEOS" ]]; then
	echo "deb_pack.sh: \$THEOS 未设置或不存在（当前：'${THEOS:-<empty>}'）" >&2
	echo "  export THEOS=/path/to/theos  然后再试" >&2
	exit 1
fi
DMPL="$THEOS/vendor/dm.pl/dm.pl"
if [[ ! -f "$DMPL" ]]; then
	echo "deb_pack.sh: 找不到 $DMPL，Theos 可能没初始化子模块（git submodule update --init）" >&2
	exit 1
fi

args=("$@")
staging=""
for ((i = 0; i < ${#args[@]}; i++)); do
	if [[ "${args[$i]}" == "-b" && $((i + 1)) -lt ${#args[@]} ]]; then
		staging="${args[$((i + 1))]}"
		break
	fi
done

if [[ -z "$staging" || ! -d "$staging" ]]; then
	echo "deb_pack.sh: could not locate staging directory in args: $*" >&2
	exit 1
fi

mkdir -p "$(dirname "${args[${#args[@]}-1]}")"

exec fakeroot -- bash -c '
	set -euo pipefail
	dmpl="$1"
	staging="$2"
	shift 2
	find "$staging" -type d -exec chmod 0755 {} +
	find "$staging" -type f -exec chmod 0644 {} +
	if [[ -f "$staging/DEBIAN/postinst" ]]; then
		chmod 0755 "$staging/DEBIAN/postinst"
	fi
	for exe in "$staging"/Applications/*.app/*; do
		if [[ -f "$exe" && "$(basename "$exe")" == "$(basename "$(dirname "$exe")" .app)" ]]; then
			chmod 0755 "$exe"
		fi
	done
	exec "$dmpl" "$@"
' _ "$DMPL" "$staging" "$@"
```

### main.m / AppDelegate.h / AppDelegate.m

```objc
// main.m
#import <UIKit/UIKit.h>
#import "AppDelegate.h"

int main(int argc, char *argv[]) {
	@autoreleasepool {
		return UIApplicationMain(argc, argv, nil, NSStringFromClass([AppDelegate class]));
	}
}
```

```objc
// AppDelegate.h
#import <UIKit/UIKit.h>

@interface AppDelegate : UIResponder <UIApplicationDelegate>

@property (nonatomic, strong) UIWindow *window;

@end
```

```objc
// AppDelegate.m
#import "AppDelegate.h"
#import "RootViewController.h"

@implementation AppDelegate

- (BOOL)application:(UIApplication *)application didFinishLaunchingWithOptions:(NSDictionary *)launchOptions {
	self.window = [[UIWindow alloc] initWithFrame:[[UIScreen mainScreen] bounds]];
	self.window.rootViewController = [[RootViewController alloc] init];
	[self.window makeKeyAndVisible];
	return YES;
}

@end
```

### RootViewController.h / RootViewController.m

`320×480 pt` 是这台机器的逻辑分辨率。纯 frame + `autoresizingMask`，不做 Auto Layout。

```objc
// RootViewController.h
#import <UIKit/UIKit.h>

@interface RootViewController : UIViewController

@end
```

```objc
// RootViewController.m
#import "RootViewController.h"

@implementation RootViewController

- (void)viewDidLoad {
	[super viewDidLoad];
	self.view.backgroundColor = [UIColor colorWithRed:0.94 green:0.95 blue:0.97 alpha:1.0];

	CGRect bounds = self.view.bounds;

	UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(20, 80, bounds.size.width - 40, 40)];
	title.text = @"Hello, iOS 6!";
	title.font = [UIFont boldSystemFontOfSize:26.0];
	title.textAlignment = NSTextAlignmentCenter;
	title.backgroundColor = [UIColor clearColor];
	title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:title];

	UIDevice *device = [UIDevice currentDevice];
	UILabel *status = [[UILabel alloc] initWithFrame:CGRectMake(20, 140, bounds.size.width - 40, 110)];
	status.text = [NSString stringWithFormat:@"设备: %@\n系统: %@ %@\n状态: 启动成功",
		device.model, device.systemName, device.systemVersion];
	status.font = [UIFont systemFontOfSize:16.0];
	status.textColor = [UIColor darkGrayColor];
	status.textAlignment = NSTextAlignmentCenter;
	status.numberOfLines = 0;
	status.backgroundColor = [UIColor clearColor];
	status.autoresizingMask = UIViewAutoresizingFlexibleWidth;
	[self.view addSubview:status];

	UIButton *button = [UIButton buttonWithType:UIButtonTypeRoundedRect];
	button.frame = CGRectMake((bounds.size.width - 200) / 2.0, 280, 200, 44);
	[button setTitle:@"点我测试交互" forState:UIControlStateNormal];
	[button addTarget:self action:@selector(handleTap:) forControlEvents:UIControlEventTouchUpInside];
	[self.view addSubview:button];
}

- (void)handleTap:(id)sender {
	UILabel *status = nil;
	for (UIView *sub in self.view.subviews) {
		if ([sub isKindOfClass:[UILabel class]] && sub.frame.size.height > 100) {
			status = (UILabel *)sub;
		}
	}
	status.text = @"交互正常";
}

@end
```

**完成标准**：10 个文件齐备，`APPNAME` 与 `com.example.myapp` 已被真实值替换，所有 `.sh` 与 `postinst` 是 LF 换行（`grep -c $'\r'` 应为 0）。

---

## 2. 编译与静态门禁

在 Linux/WSL 里进到工程目录直接 `make`。`THEOS` 已经在 `~/.bashrc` 里导出；`Makefile` 的 `?=` 也做了兜底，所以不带前缀参数也能编。

```bash
cd ~/projects/HelloIOS6
export THEOS="${THEOS:-$HOME/theos}"
make clean package FINALPACKAGE=1
```

若从 **Windows 的 PowerShell** 调用，命令会先在 PowerShell 里被解析：`$var` 会被展开成空字符串。所以**复杂命令一律写成 `.sh` 文件再调用**，不要在 `wsl -c "..."` 里内联：

```powershell
# 推荐：脚本文件放工程里，PowerShell 只负责调用
wsl -d Ubuntu-26.04 -- bash -lc 'bash /home/<user>/projects/HelloIOS6/scripts/build.sh'
```

注意 `wsl -d <发行版>` 的发行版名要换成**你自己机器上**的（`wsl -l -v` 查），不要照抄别人的。

成功的样子（`FINALPACKAGE=0` 时版本号带 `-N+debug` 后缀）：

```text
==> Signing APPNAME…
dm.pl: building package `com.example.myapp:iphoneos-arm' in `./packages/com.example.myapp_0.0.1_iphoneos-arm.deb'
```

**唯一允许出现的警告**是链接器那句 `ld: warning: building for iOS 6.0.0 is deprecated`。Theos 默认开 `-Werror`，一个未用变量、一个隐式声明都会让构建直接失败——这是刻意的，不要加 `-w` 绕过去。

要把输出重定向进日志文件，**先 `mkdir -p .theos`**。全新工程里 `.theos/` 还不存在，重定向会先于 `make` 失败，报错信息指向一个不存在的目录，看起来像构建问题。

`ld: warning: building for iOS 6.0.0 is deprecated` 之后若出现 `fatal error: '.../Prefix.pch' file not found`，说明 `$THEOS` 指错了目录（Theos 顶层文件不全），不是 SDK 问题——回头核对 0.2 的完成标准。

出包后立刻过静态门禁。把下面存成 `scripts/verify.sh`，然后 `bash scripts/verify.sh`。它从 `$THEOS` 取工具，**不含任何机器相关路径**：

```bash
#!/bin/bash
# 静态门禁：架构、最低版本、签名、包格式、iOS 7+ 符号。
set -u
R=$(cd "$(dirname "$0")/.." && pwd)
export THEOS="${THEOS:-$HOME/theos}"
TC="$THEOS/toolchain/linux/iphone/bin"
OTOOL="$TC/otool"
LDID="$TC/ldid"
for t in "$OTOOL" "$LDID"; do
	[ -x "$t" ] || { echo "缺少 $t —— 先按第 0 步装好工具链" >&2; exit 1; }
done
DEB=$(ls -t "$R"/packages/*.deb 2>/dev/null | head -1)
[ -n "$DEB" ] || { echo "没有 .deb，先 make package" >&2; exit 1; }
echo "=== deb: $DEB ==="

mkdir -p "$R/.theos"
T=$(mktemp -d "$R/.theos/verify.XXXXXX")
dpkg-deb -x "$DEB" "$T"
# 按「可执行文件名 == .app 目录名」定位二进制。不要用 -perm -u+x 判断：
# 在 /mnt/d 这类 DrvFS 挂载上，解包出来的每个文件都被报成 0777，按权限挑会挑中 Info.plist。
APP=$(find "$T/Applications" -maxdepth 1 -name '*.app' | head -1)
BIN="$APP/$(basename "$APP" .app)"
PLIST="$APP/Info.plist"

echo "=== mach-o header (expect ARM V7 EXECUTE PIE) ==="
$OTOOL -hv "$BIN" | tail -1

echo "=== LC_VERSION_MIN (expect version 6.0 / sdk 6.1) ==="
$OTOOL -l "$BIN" | grep -A 4 LC_VERSION_MIN

echo "=== signature (expect Hash choices=sha1) ==="
$LDID -h "$BIN" 2>&1 | grep -E 'Hash type|Hash choices|CDHash='

echo "=== forbidden iOS 7+ symbols (expect all 0) ==="
for sym in NSURLSession MPRemoteCommandCenter UIVisualEffectView NSLayoutConstraint CIQRCodeGenerator UIAlertController; do
	printf '  %-24s %s\n' "$sym" "$($OTOOL -oV "$BIN" 2>/dev/null | grep -c "$sym" || true)"
done

echo "=== Info.plist ==="
for key in CFBundleIdentifier CFBundleExecutable MinimumOSVersion; do
	printf '%s = ' "$key"
	xmllint --xpath "string(//key[text()='$key']/following-sibling::string[1])" "$PLIST" 2>&1
	echo
done

echo "=== deb compression (expect data compression gz) ==="
file "$DEB"

rm -rf "$T"
```

实测通过的输出长这样：

```text
   MH_MAGIC      ARM         V7  0x00     EXECUTE   NOUNDEFS DYLDLINK TWOLEVEL PIE
      version 6.0
      sdk 6.1
Hash type=sha1 size=20
Hash choices=sha1
  NSURLSession             0
  MPRemoteCommandCenter    0
  ...
com.example.myapp_0.0.1_iphoneos-arm.deb: Debian binary package (format 2.0), with control.tar.gz , data compression gz
```

**完成标准**：`ARM V7 EXECUTE PIE`、`version 6.0 / sdk 6.1`、`Hash choices=sha1`、禁用符号全 `0`、`data compression gz`——五项全部对上才算过。**签名必须验从 `.deb` 解出来的二进制**，`.theos/obj/` 里那份是未签名的，验它会给出误导性的结果。

---

## 3. 装机

### 3.1 先找到设备地址

**不要照抄任何别人的 IP。** 你要连的是你自己网络上那台手机。先在手机上确认它开机、连的还是同一个 Wi-Fi、并且装了 OpenSSH（Cydia 里搜 `OpenSSH`）。

宿主和手机必须在**同一个网段**。查宿主自己的地址和局域网里的候选设备：

```bash
ip -4 addr show | grep -oP 'inet \K192\.168\.[0-9.]+'    # 宿主的地址，例如 192.168.1.100
```

然后逐个试（把 `<手机IP>` 换成你实际扫到/在手机「设置→Wi-Fi→当前网络」里看到的地址）：

```bash
export DEVICE_IP=<手机IP>
export DEVICE_PW=<root密码>     # 越狱机默认常是 alpine，装过 OpenSSH 后没改过就是它

export SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"

# 连通性自检：必须打印出设备的内核信息
sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" 'uname -a'
```

期望输出类似（关键看 `iPhone4,1` 与 `Darwin`）：

```text
Darwin iPhone 13.0.0 Darwin Kernel Version 13.0.0 ... RELEASE_ARM_S5L8940X iPhone4,1 arm N94AP Darwin
```

**连不上时按这个顺序查**，不要盲目重试：

| 现象 | 原因 |
| :-- | :-- |
| `Connection timed out` | IP 不对、不在同一网段、或手机锁屏休眠了（点亮屏幕再试） |
| `no matching host key type found` | 少了 `-oHostKeyAlgorithms=+ssh-rsa` |
| `no matching key exchange method` | 少了 `-oKexAlgorithms=+diffie-hellman-group1-sha1` |
| `Permission denied` | 密码不是 `alpine`，root 密码被改过 |
| `Connection refused` | 没装 OpenSSH，或 `sshd` 没起来 |

**完成标准**：`uname -a` 打印出带 `iPhone4,1` 的 Darwin 内核行。

### 3.2 推送并安装

iOS 6 的 OpenSSH 只支持老算法，`sshd` 由 `launchd` 懒加载、锁屏时会睡，所以连接超时要给到 25 秒；`scp` 必须带 `-O`（老协议，SFTP 连不上）。

```bash
# 1) 上传
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS packages/com.example.myapp_*.deb \
    root@"$DEVICE_IP":/tmp/app.deb

# 2) 安装并刷图标
sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" \
  'dpkg -i /tmp/app.deb; rm -f /tmp/app.deb; su mobile -c /usr/bin/uicache'

# 3) 确认装上了
sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" \
  'dpkg -l | grep -i myapp; ls -l /Applications/APPNAME.app/'
```

**完成标准**：`dpkg -l` 里有你的包且版本正确，`/Applications/APPNAME.app/` 下文件齐全（`postinst` 已自动刷过图标，桌面应能看到图标）。

---

## 4. 启动与真机验证

iOS 6 **没有 `open` 命令**，也没有 `ps`。远程拉起 App 靠自己注册的 URL scheme：

```bash
# 设备必须亮屏解锁，锁屏状态下 uiopen 不会真的把 App 拉起来
sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" \
  "killall -9 APPNAME 2>/dev/null; /usr/bin/uiopen 'myapp://' 2>&1"
```

要判断"是不是真的跑起来了"，**不要指望 `ps`**（设备上没有）。两个可靠信号：

1. **App 自己写日志**。在 `didFinishLaunchingWithOptions` 里往 `/var/mobile/myapp.log` 追加一行，然后在宿主侧整文件取回：

   ```bash
   sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" 'cat /var/mobile/myapp.log 2>/dev/null'
   ```

2. **崩溃日志**。App 起来就退，答案永远在 `/var/mobile/Library/Logs/CrashReporter`：

   ```bash
   sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" 'ls -lt /var/mobile/Library/Logs/CrashReporter'
   ```

**完成标准**：日志里出现你写的启动行，且 CrashReporter 里没有新增你 App 的 `.plist`。两条都满足，才算"这个 App 在这台设备上跑起来了"——**这一步做完再写业务代码**，不要把调试延迟到功能堆完之后。

---

## 5. 迭代：别每次都走完整打包

完整打包一次要几十秒。改一行代码就想看效果时用**二进制热替换**：增量编译，只把可执行文件覆盖上去，跳过 `dpkg` 和 `.deb`。

```bash
#!/bin/bash
# scripts/dev.sh —— 秒级迭代循环
# 设备地址从环境变量取，别写死；先 export DEVICE_IP / DEVICE_PW
set -u
cd "$(dirname "$0")/.." || exit 1
: "${DEVICE_IP:?先 export DEVICE_IP=<手机IP>}"
: "${DEVICE_PW:?先 export DEVICE_PW=<root密码>}"
SSH_OPTS="-oConnectTimeout=25 -oStrictHostKeyChecking=no \
 -oKexAlgorithms=+diffie-hellman-group1-sha1,diffie-hellman-group14-sha1 \
 -oHostKeyAlgorithms=+ssh-rsa -oPubkeyAcceptedAlgorithms=+ssh-rsa"
R() { sshpass -p "$DEVICE_PW" ssh $SSH_OPTS root@"$DEVICE_IP" "$1"; }
APP_DIR=".theos/obj/armv7/APPNAME.app"

export THEOS="${THEOS:-$HOME/theos}"
# 全新工程还没有 .theos/，重定向日志前必须先建目录，否则 make 还没跑就先报错。
mkdir -p .theos
make FINALPACKAGE=0 > .theos/dev.log 2>&1 || { tail -30 .theos/dev.log; exit 1; }

R "killall -9 APPNAME 2>/dev/null || true"
sshpass -p "$DEVICE_PW" scp -O $SSH_OPTS \
    "$APP_DIR/APPNAME" root@"$DEVICE_IP":/Applications/APPNAME.app/APPNAME.new
R "cd /Applications/APPNAME.app && mv APPNAME.new APPNAME && chmod 0755 APPNAME"
R "/usr/bin/uiopen 'myapp://' 2>&1 || true"
```

`.theos/obj/armv7/` 这个中间产物路径由 Theos 决定，**用之前先确认它真的存在**：

```bash
find .theos/obj -maxdepth 2 -name '*.app' -type d
```

找不到就把 `APP_DIR` 改成实际路径（不同 Theos 版本的目录层级略有差异，有的是 `.theos/obj/debug/armv7/`）。

注意热替换**只换可执行文件**：改了 `Resources/Info.plist`、图标或新增了资源文件，必须回头走完整 `.deb` 安装。

---

## 6. 把自动化测试做进 App 里

这台设备上**跑不了 XCUITest / instruments**：没有 `screencapture`，`task_for_pid` 被拒，也没有 `ps`。唯一可行的做法是**让 App 自己当测试跑者**。

三件套：

**① 触发器**。启动时读一个文件或 URL，决定跑哪个测试模式：

```objc
// AppDelegate 的 didFinishLaunchingWithOptions 末尾
NSString *trigger = [NSString stringWithContentsOfFile:@"/var/mobile/myapp_autotest.trigger"
                                              encoding:NSUTF8StringEncoding error:NULL];
NSString *mode = [trigger stringByTrimmingCharactersInSet:[NSCharacterSet whitespaceAndNewlineCharacterSet]];
if ([mode length] > 0) {
    [self runAutotestMode:mode];
}
```

**② 断言与汇总**。模式里一步步 `check`，累积 `checks/failures`，末尾打一行固定标记 `autotest: DONE`，让宿主脚本知道该停了：

```objc
- (void)check:(NSString *)name condition:(BOOL)ok detail:(NSString *)detail {
    self.checks++;
    if (!ok) { self.failures++; }
    [self log:@"%@ %@ %@", ok ? @"PASS" : @"FAIL", name, detail ?: @""];
    // log: 追加到 /var/mobile/myapp.log
}

- (void)finish {
    [self log:@"=== SUMMARY === summary: checks=%ld failures=%ld", (long)self.checks, (long)self.failures];
    [self log:@"autotest: DONE"];
}
```

**③ 宿主侧驱动**。写 trigger → `uiopen` 拉起 → 轮询日志等 `autotest: DONE`：

```bash
R "rm -f /var/mobile/myapp.log; printf 'ui\n' > /var/mobile/myapp_autotest.trigger; \
   chmod 0644 /var/mobile/myapp_autotest.trigger; /usr/bin/uiopen 'myapp://' 2>&1 || true"

for i in $(seq 1 30); do
  sleep 4
  R 'cat /var/mobile/myapp.log 2>/dev/null' > evidence/autotest.log
  grep -q 'autotest: DONE' evidence/autotest.log && break
done
grep -E '^(PASS|FAIL) |summary:' evidence/autotest.log | tail -40
```

**完成标准**：日志里出现 `summary: checks=N failures=0` 与 `autotest: DONE`，且 CrashReporter 无新增。失败就只重跑失败的那个模式，别顺手跑全量。

需要模拟**锁屏、线控、冷启动、读锁屏界面**这类只有 SpringBoard 内部才能做到的事时，才需要额外写注入式工具：一个装在 `/usr/bin` 的命令行程序 + 一个 MobileSubstrate tweak 注入 SpringBoard，两者通过 `/var/mobile/*.trigger` 文件通信。这属于进阶项——日常功能回归只靠 trigger 文件 + `uiopen` 就够，不必引入。

---

## 7. iOS 6 的 API 账本

写代码前扫一遍。左列**不要出现**，右列是替代：

| 不能用（iOS 7+） | 用这个 |
| :-- | :-- |
| `NSURLSession` | `NSURLConnection` / `CFNetwork` |
| `MPRemoteCommandCenter` | `beginReceivingRemoteControlEvents` + `remoteControlReceivedWithEvent:` |
| `Auto Layout` / `NSLayoutConstraint` | 纯 frame + `autoresizingMask`，画布 `320×480 pt` |
| `UIVisualEffectView` | 不透明色块 |
| `UIAlertController` | `UIAlertView` |
| `CIQRCodeGenerator` | 自绘或纯 C 编码器 |
| `UIViewPropertyAnimator` / `usingSpringWithDamping:` | `CABasicAnimation` / `CAKeyframeAnimation` / `UIView animateWithDuration:` |
| `preferredStatusBarStyle` | `UIApplication setStatusBarStyle:animated:` |
| `WKWebView` | `UIWebView` |

UI 上的三条经验（不是禁令，是这台 A5 设备上会真的出问题的写法）：

- 列表用**固定行高**（`tableView.rowHeight`），不要实现 `heightForRowAtIndexPath:`——每行重新算高在滚动时肉眼可见掉帧。
- 视图默认 `opaque = YES`；`cornerRadius` + `masksToBounds` + `shadowOpacity` 的组合会触发离屏渲染，圆角和阴影**烘焙进位图**（`CGContext` 画一次），不要挂在滚动视图里的图层上。
- 后台播放要 `Info.plist` 的 `UIBackgroundModes = audio` + `AVAudioSessionCategoryPlayback`，否则切到后台即静音。

内存不设硬门限也行，但这台机器只有 512 MB：自测里用 `MACH_TASK_BASIC_INFO` 自己量 RSS 打日志（`task_for_pid` 被拒，只能自测），发现单调增长再查泄漏。

---

## 8. 设备现实：它没有你习惯的那些命令

设备上**没有**：`ps` `top` `vm_stat` `strings` `screencapture` `head` `tail` `tr` `sort` `awk` `lsof` `netstat` `md5sum` `stat` `defaults` `open`。

设备上**有**：`killall` `bash`（可用 `/dev/tcp` 做连通性测试）`uiopen` `uicache` `launchctl` `dpkg` `ssh`。

由此推出两条工作方式：

- **设备上不做任何管道过滤**。要什么就整文件 `cat` 回宿主，在 WSL 里 `grep`/`tail`。在设备上写 `cat x | tail -3` 只会得到 `tail: not found`。
- **复杂命令写成 `.sh` 文件再执行**，不要内联进 `wsl -c "..."`：PowerShell 会提前展开 `$` 变量，命令会静默地跑成别的东西。

还有三条实测踩过的坑：

- **测音频前先 `killall -9 'Music~iphone'`**，否则系统播放器占着音频通路。
- **不要在播放/启动测试前 `killall -9 SpringBoard`**。respring 之后 `mediaremoted` 有一段时间加载不了 item，每个 `AVPlayerItem` 都报 Failed，看起来像你的代码有 bug，其实是测试手法制造的假象。
- **所有落盘路径都在 `/var/mobile` 下**（`NSHomeDirectory()` 对 App 就是 `/var/mobile`）：日志、状态、缓存分别放 `/var/mobile/`、`/var/mobile/Library/Application Support/`、`/var/mobile/Library/Caches/`，文件名带 App 前缀，避免和同机其他 App 互踩。
- **截屏只能人拍**，再用 `scp` 从 `/var/mobile/Media/DCIM/100APPLE/` 拉到工作区。

---

## 9. 故障速查

| 症状 | 原因 | 处理 |
| :-- | :-- | :-- |
| 启动即闪退，CrashReporter 有 `Killed: 9` | 签名是 SHA-256 | 确认 `TARGET_CODESIGN_FLAGS := -Hsha1 -S`，重打包，验 `.deb` 里的二进制 |
| `dpkg: unsupported compression` | `.deb` 用了 xz/zstd | `THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip` |
| `dm.pl: bad permissions 777` | 没走 `deb_pack.sh` | `_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh` |
| 链接报 `_CMTimeGetSeconds` 未定义 | 少链 `CoreMedia` | `APPNAME_FRAMEWORKS` 加上 `CoreMedia` |
| 一个未用变量就构建失败 | Theos 的 `-Werror` | 修掉警告，不要关 `-Werror` |
| 装完桌面没图标 | 没刷缓存 | `su mobile -c /usr/bin/uicache` |
| `postinst` 报 `: not found` | 文件是 CRLF | 转 LF：`sed -i 's/\r$//'` |
| SSH 连接超时 | `sshd` 懒加载 / 锁屏休眠 | `ConnectTimeout=25`，点亮屏幕解锁后再连 |
| `scp` 报 protocol error | 用了 SFTP | 加 `-O` |
| `uiopen` 没反应 | 设备锁屏，或 plist 没配 URL scheme | 解锁；确认 `CFBundleURLTypes` |
| App 里网络全失败、`AVPlayerItem` 全 Failed | 刚 respring 过 | 等一两分钟再测，别改代码 |
| `tail: not found` / `awk: not found` / `head: command not found` | 在设备上做了过滤 | 整文件 `cat` 回宿主再处理 |

---

## 10. 安装这个 skill

本文件是标准 skill 布局（`SKILL.md`，YAML frontmatter + 正文）。任何支持 Agent Skills 的工具，把**整个目录**复制到它的 skill 目录即可：

| 工具 | 目标位置 |
| :-- | :-- |
| 通用（多工具共享） | `~/.agents/skills/skill-ios6-jailbreak-app/` |
| Claude Code | `~/.claude/skills/skill-ios6-jailbreak-app/` |
| 项目级（随仓库走） | `<repo>/.agents/skills/skill-ios6-jailbreak-app/` |

不支持 skill 机制的工具，直接把这个文件当普通 Markdown 喂给模型也成立——它自带全部模板，不依赖任何外部脚本或本机既有文件。

## 11. 换一台机器时的差异清单

本文件里所有路径都通过 `$THEOS` / `$HOME` / `$DEVICE_IP` 解析，没有写死任何人的目录。但**宿主操作系统不同**时，有几处必须改：

| 你的环境 | 要改什么 |
| :-- | :-- |
| **Windows + WSL2**（最常见） | 全部命令在 WSL 里跑。`wsl -d <你的发行版名>` 的发行版名用 `wsl -l -v` 查，别照抄。工程放 `/mnt/<盘>/...` 时**必须保留 `deb_pack.sh`**（DrvFS 会给出 `0777`）。 |
| **原生 Linux** | 可以直接用，`deb_pack.sh` 仍建议保留（无害，且归一化权限更稳）。 |
| **macOS** | 工具链与 SDK 的路径不同，`SDKBINPATH` 由 Theos 按平台自动选。`scp -O` 与老 KEX 参数照样需要。`sshpass` 需 `brew install hudochenkov/sshpass/sshpass`。 |
| **arm64 机器**（Apple Silicon 上的 Linux 虚拟机） | 工具链换 `iOSToolchain-aarch64.tar.xz`（见 0.2）。 |
| **没有 Cydia/OpenSSH 的机器** | 第 3、4 步走不通。改用数据线侧载 `.ipa`（需设备装 AppSync），本文件只覆盖 SSH 路径。 |

**第一次做时按这个顺序推进**，每步都过了再走下一步——跳步会让后面所有报错都指向错误的根因：

1. §0 四条完成标准全过（clang / SDK / 七个命令 / sshpass）
2. §1 十个文件就位，`APPNAME` 与 bundle id 已替换
3. §2 编译零错误，`verify.sh` 五项全绿
4. §3.1 `uname -a` 打出 `iPhone4,1`
5. §4 日志里有你写的启动行，CrashReporter 无新增
6. 之后才开始写业务功能和 §6 的自测

**换机器最容易踩的四个坑**（都是"在本机能跑、在新机器上不报明错"的类型）：

- 抄了别人的 `wsl -d <发行版名>`——名字不存在，命令直接失败
- 省略了 `deb_pack.sh` 又在 `/mnt/*` 下编译——`bad permissions 777`
- 以为官方 `install-sdk 6.1` 能装 6.1——官方源根本没有这个版本（见 0.3）
- 抄了别人的手机 IP——连不上，且超时 25 秒后才报错，很像"网络慢"
