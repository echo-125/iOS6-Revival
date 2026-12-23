# PiliPlus-ios6 - native iOS 6.1.3 / armv7 client skeleton.
# Phase 0-C: full-protocol smoke PoC for feeds, comments, TV auth, images and danmaku.
export THEOS ?= /root/theos

# Four mandatory iOS 6 build/package gates.
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

# Reuse the already-verified static OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2 kit.
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = PiliPlusIOS6

# v1.4.3: install the real bundle under /var/mobile/LegacyApps (data partition) and
# symlink /Applications/PiliPlusIOS6.app in postinst. On iOS 6, a real bundle directly
# in /Applications is treated as a system app and SpringBoard skips the rounded icon mask.
PiliPlusIOS6_INSTALL_PATH = /var/mobile/LegacyApps

PP_SOURCES = \
	Sources/App/main.m \
	Sources/App/PPAppDelegate.m \
	Sources/Core/PPNetworkClient.m \
	Sources/Core/PPCookieStore.m \
	Sources/Core/PPWbiSigner.m \
	Sources/Core/PPAppSigner.m \
	Sources/Core/PPRiskInit.m \
	Sources/Core/PPQueryCodec.m \
	Sources/Core/PPProcessMetrics.m \
	Sources/Core/PPPreferences.m \
	Sources/Core/PPSleepTimer.m \
	Sources/Core/PPProgressStore.m \
	Sources/Core/PPHeartbeatManager.m \
	Sources/Core/PPQRCodeGenerator.m \
	Sources/API/PPAPIConstants.m \
	Sources/API/PPFeedAPI.m \
	Sources/API/PPReplyAPI.m \
	Sources/API/PPAuthAPI.m \
	Sources/API/PPDynamicAPI.m \
	Sources/API/PPProfileAPI.m \
	Sources/API/PPPersonalAPI.m \
	Sources/API/PPVideoAPI.m \
	Sources/API/PPLiveAPI.m \
	Sources/Media/PPVideoProxyServer.m \
	Sources/Media/PPLiveProxyServer.m \
	Sources/Media/PPVideoAccelCache.m \
	Sources/Media/PPPlayerController.m \
	Sources/Image/PPImageCache.m \
	Sources/Image/PPImageView.m \
	Sources/UI/PPRootTabBarController.m \
	Sources/UI/PPHomeViewController.m \
	Sources/UI/PPSearchViewController.m \
	Sources/UI/PPLivePlayerViewController.m \
	Sources/UI/PPLiveRoomCell.m \
	Sources/UI/PPLiveRoomGridCell.m \
	Sources/UI/PPLiveTagBar.m \
	Sources/UI/PPLiveAreaListViewController.m \
	Sources/UI/PPLiveAreaDetailViewController.m \
	Sources/UI/PPHotSearchRankViewController.m \
	Sources/UI/PPWeeklyPickerViewController.m \
	Sources/UI/PPDynamicsViewController.m \
	Sources/UI/PPMeViewController.m \
	Sources/UI/PPSettingsViewController.m \
	Sources/UI/PPTheme.m \
	Sources/UI/PPVideoCell.m \
	Sources/UI/PPVideoDetailViewController.m \
	Sources/UI/PPQualityMenuView.m \
	Sources/UI/PPPlayerStatusHUD.m \
	Sources/UI/PPStateFooterView.m \
	Sources/UI/PPLoadingOverlayView.m \
	Sources/UI/PPReplyThreadViewController.m \
	Sources/UI/PPSpaceViewController.m \
	Sources/UI/PPSpaceCollectionViewController.m \
	Sources/UI/PPTVLoginViewController.m \
	Sources/UI/PPCookieImportViewController.m \
	Sources/UI/PPAccountManagerViewController.m \
	Sources/UI/PPImageViewerViewController.m \
	Sources/UI/PPUserVideoListViewController.m \
	Sources/UI/PPFavFolderViewController.m

PP_INCLUDES = \
	-ISources/App \
	-ISources/Core \
	-ISources/API \
	-ISources/Media \
	-ISources/Image \
	-ISources/UI

# v1.4.1 (review P2-03): the debug headers are only on the include path for the
# autotest build; release code must not depend on Sources/Debug.
PP_AUTOTEST_INCLUDES = -ISources/Debug

PiliPlusIOS6_FILES = $(PP_SOURCES) $(LNK_FILES)
PiliPlusIOS6_FRAMEWORKS = UIKit Foundation CoreGraphics ImageIO Security AVFoundation CoreMedia QuartzCore MediaPlayer
PiliPlusIOS6_LDFLAGS = $(LNK_LDFLAGS)

# ENABLE_AUTOTEST=0 (default) must not define the macro, because runtime code uses #ifdef.
ifeq ($(ENABLE_AUTOTEST),1)
PiliPlusIOS6_CFLAGS = $(LNK_CFLAGS) $(PP_INCLUDES) $(PP_AUTOTEST_INCLUDES) -DENABLE_AUTOTEST=1
    PiliPlusIOS6_FILES += Sources/Debug/PPAutotestRunner.m Sources/Debug/PPAutotestPhase1A.m Sources/Debug/PPAutotestPhase1B.m Sources/Debug/PPAutotestPhase2.m Sources/Debug/PPAutotestPhase3.m Sources/Debug/PPAutotestBugfix.m Sources/Debug/PPAutotestPerf.m Sources/Debug/PPAutotestLive.m
else
PiliPlusIOS6_CFLAGS = $(LNK_CFLAGS) $(PP_INCLUDES)
endif

include $(THEOS_MAKE_PATH)/application.mk

# Runtime trust store must ship inside PiliPlusIOS6.app.
before-all::
	@test -s Resources/ca-bundle.crt || cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt
