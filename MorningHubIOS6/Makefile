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

# 源码按职责分目录（src/App、src/Core、src/Audio、src/Alarm、src/UI、src/Autotest）。
# Theos 的编译规则支持子目录源文件（规则里自带 mkdir -p $(dir $@)），
# 所以这里直接写相对路径即可，不需要额外处理 obj 目录层级。
MH_SRC := src

MorningHubIOS6_FILES = \
	$(MH_SRC)/App/main.m \
	$(MH_SRC)/App/AppDelegate.m \
	$(MH_SRC)/App/RootViewController.m \
	$(MH_SRC)/Core/MHConfig.m \
	$(MH_SRC)/Core/MHAPI.m \
	$(MH_SRC)/Core/MHLog.m \
	$(MH_SRC)/Core/MHModels.m \
	$(MH_SRC)/Core/MHDataStore.m \
	$(MH_SRC)/Audio/MHAudioCache.m \
	$(MH_SRC)/Audio/MHFeedCache.m \
	$(MH_SRC)/Audio/MHAudioPlayer.m \
	$(MH_SRC)/Audio/MHPlaylistStore.m \
	$(MH_SRC)/Alarm/AlarmScheduler.m \
	$(MH_SRC)/UI/MHStyle.m \
	$(MH_SRC)/UI/MHStateView.m \
	$(MH_SRC)/UI/MHToast.m \
	$(MH_SRC)/UI/BriefingViewController.m \
	$(MH_SRC)/UI/NewsViewController.m \
	$(MH_SRC)/UI/BriefingDetailViewController.m \
	$(MH_SRC)/UI/FeedDetailViewController.m \
	$(MH_SRC)/UI/BroadcastScriptViewController.m \
	$(MH_SRC)/UI/ArchiveViewController.m \
	$(MH_SRC)/UI/AlarmViewController.m \
	$(MH_SRC)/UI/MonitorViewController.m \
	$(MH_SRC)/UI/BedsideViewController.m \
	$(MH_SRC)/UI/SettingsViewController.m \
	$(MH_SRC)/UI/MHQueueEditorViewController.m \
	$(MH_SRC)/QR/MHQRScannerViewController.m \
	$(MH_SRC)/QR/quirc/quirc.c \
	$(MH_SRC)/QR/quirc/decode.c \
	$(MH_SRC)/QR/quirc/identify.c \
	$(MH_SRC)/QR/quirc/version_db.c \
	$(MH_SRC)/Autotest/MHAutotest.m \
	$(LNK_FILES)

# AVFoundation 与 CoreMedia 必须成对链接：AVFoundation 只前向声明 CMTime，
# 少了 CoreMedia 链接就报 _CMTimeGetSeconds 未定义。
# CoreVideo 用于从 AVCaptureVideoDataOutput 的 CVPixelBuffer 读取亮度平面做二维码解码。
# AudioToolbox 用于扫码成功时的短振动提示。
MorningHubIOS6_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore \
	AVFoundation CoreMedia CoreVideo AudioToolbox MediaPlayer

# 源码搬到 src/ 子目录后，各文件之间仍用扁平 `#import "MHAPI.h"` 互相引用
# （53 个文件、上百处 import 全是扁平的，不改成路径形式）。
# 因此必须把每个源码目录都加进头文件搜索路径，否则编译时找不到头。
# 用 -I 而不是 -iquote：LegacyNetworkKit 的头也走同一种扁平引用。
MH_SRC_DIRS = $(MH_SRC)/App $(MH_SRC)/Core $(MH_SRC)/Audio \
	$(MH_SRC)/Alarm $(MH_SRC)/UI $(MH_SRC)/QR $(MH_SRC)/QR/quirc $(MH_SRC)/Autotest
MH_SRC_IFLAGS = $(addprefix -I,$(MH_SRC_DIRS))

MorningHubIOS6_CFLAGS = -fobjc-arc $(MH_SRC_IFLAGS) $(LNK_CFLAGS)
MorningHubIOS6_LDFLAGS = $(LNK_LDFLAGS)

# 真机自测代码默认剥离（自测模式只在显式打开时编进去）。
ifeq ($(MH_AUTOTEST),1)
MorningHubIOS6_CFLAGS += -DMH_AUTOTEST=1
endif

include $(THEOS_MAKE_PATH)/application.mk

# ===========================================================================
# P3 锁屏后台播报：两个 CLI 可执行文件
# ---------------------------------------------------------------------------
# 都用 TOOL 类型编成独立可执行文件，装进 App bundle（数据分区，不占 /）。
# 关键约束：
#   * **不链接 UIKit** —— CLI 没有 UI，链 UIKit 只会白白胖 1MB 并引入无关符号；
#   * mh_alarmd 需要 AVFoundation + CoreMedia（AVAudioPlayer 依赖 CMTime）；
#   * 两者都走 LegacyNetworkKit（自带 OpenSSL 3.5.8），与 App 同一套 HTTPS 栈。
# ===========================================================================

TOOL_NAME = mh_sync
mh_sync_INSTALL_PATH = /var/mobile/LegacyApps/MorningHubIOS6.app
mh_sync_FILES = cli/mh_sync.m
mh_sync_FRAMEWORKS = Foundation
mh_sync_CFLAGS = -fobjc-arc
include $(THEOS_MAKE_PATH)/tool.mk

TOOL_NAME = mh_alarmd
mh_alarmd_INSTALL_PATH = /var/mobile/LegacyApps/MorningHubIOS6.app
mh_alarmd_FILES = cli/mh_alarmd.m $(LNK_FILES)
mh_alarmd_FRAMEWORKS = Foundation AVFoundation CoreMedia
mh_alarmd_CFLAGS = -fobjc-arc $(LNK_CFLAGS)
mh_alarmd_LDFLAGS = $(LNK_LDFLAGS)
include $(THEOS_MAKE_PATH)/tool.mk

# CA bundle 是运行时资源，必须进 App 包，否则所有 HTTPS 请求都因无根证书失败。
# 提示音在构建期生成（scripts/gen_chime.py），不进版本库。
before-all::
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt
	@python3 scripts/gen_chime.py Resources/alarm_chime.caf

# 顺带产出 .ipa（内容就是数据分区那份 .app）。
after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/var/mobile/LegacyApps/MorningHubIOS6.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/MorningHubIOS6.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
