# MorningHubIOS6 —— iOS 6.1.3 / armv7 / iPhone 4s 原生早报闹钟客户端。
#
# 门禁（skill-ios6-jailbreak-app §0.5，少一条只得到黑屏或 Killed: 9）：
#   TARGET_CODESIGN_FLAGS  SHA-1 签名
#   THEOS_PLATFORM_DEB_COMPRESSION_TYPE  gzip（设备 dpkg 不认 xz/zstd）
#   _THEOS_PLATFORM_DPKG_DEB  deb_pack.sh（DrvFS 目录 0777，dm.pl 会拒绝打包）
#   TARGET / ARCHS  armv7 + iOS 6.0
export THEOS ?= /root/theos

# LegacyNetworkKit：自带 OpenSSL 3.5.8 + libcurl 8.23 静态链接，
# 绕开设备上只支持 TLS 1.0 的 OpenSSL 0.9.8zg。严禁回退 NSURLConnection。
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

TARGET := iphone:clang:6.1:6.0
ARCHS := armv7

TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = MorningHubIOS6

# 装到数据分区（/ 只剩 30 MB），postinst 再做 /Applications 软链指向它。
MorningHubIOS6_INSTALL_PATH = /var/mobile/LegacyApps

MorningHubIOS6_FILES = main.m \
	AppDelegate.m \
	RootViewController.m \
	MHConfig.m \
	MHAPI.m \
	MHLog.m \
	MHAutotest.m \
	MHModels.m \
	MHDataStore.m \
	MHStyle.m \
	MHToast.m \
	MHAudioCache.m \
	MHAudioPlayer.m \
	AlarmScheduler.m \
	BriefingViewController.m \
	NewsViewController.m \
	BriefingDetailViewController.m \
	BroadcastScriptViewController.m \
	ArchiveViewController.m \
	AlarmViewController.m \
	MonitorViewController.m \
	BedsideViewController.m \
	SettingsViewController.m \
	$(LNK_FILES)

# AVFoundation 与 CoreMedia 必须成对链接：AVFoundation 只前向声明 CMTime，
# 少了 CoreMedia 链接就报 _CMTimeGetSeconds 未定义。
MorningHubIOS6_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore \
	AVFoundation CoreMedia MediaPlayer

MorningHubIOS6_CFLAGS = -fobjc-arc $(LNK_CFLAGS)
MorningHubIOS6_LDFLAGS = $(LNK_LDFLAGS)

# 真机自测代码默认剥离（自测模式只在显式打开时编进去）。
ifeq ($(MH_AUTOTEST),1)
MorningHubIOS6_CFLAGS += -DMH_AUTOTEST=1
endif

include $(THEOS_MAKE_PATH)/application.mk

# CA bundle 是运行时资源，必须进 App 包，否则所有 HTTPS 请求都因无根证书失败。
before-all::
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt

# 顺带产出 .ipa（内容就是数据分区那份 .app）。
after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/var/mobile/LegacyApps/MorningHubIOS6.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/MorningHubIOS6.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
