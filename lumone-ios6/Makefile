# LumoneIOS6 — independent iOS 6.1.3 client. Same hard gates as the workspace
# requires; installs into the data partition and is symlinked into /Applications.
export THEOS ?= /root/theos

TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

# LegacyNetworkKit is consumed as a static library (OpenSSL/libcurl/zlib).
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LumoneIOS6
LumoneIOS6_INSTALL_PATH = /var/mobile/LegacyApps

LM_SOURCES = \
	main.m \
	Sources/App/LMAppDelegate.m \
	Sources/App/LMRouter.m \
	Sources/Foundation/LMDiagnostics.m \
	Sources/Storage/LMStoragePaths.m \
	Sources/Storage/LMSessionStore.m \
	Sources/Storage/LMDiskCache.m \
	Sources/Crypto/LMCrypto.m \
	Sources/Crypto/LMQRCodeGenerator.m \
	Sources/Models/LMTrack.m \
	Sources/Models/LMPlaylist.m \
	Sources/Models/LMArtist.m \
	Sources/Models/LMAlbum.m \
	Sources/Models/LMLyricLine.m \
	Sources/Models/LMPlaybackResource.m \
	Sources/Network/LMCredentialPolicy.m \
	Sources/Network/LMNetworkClient.m \
	Sources/Providers/LMProviderRegistry.m \
	Sources/Providers/NetEase/LMNetEaseProvider.m \
	Sources/Providers/NetEase/LMNetEaseAuth.m \
	Sources/Providers/Unblock/LMUnblockAggregator.m \
	Sources/Providers/Unblock/LMSourceBodian.m \
	Sources/Providers/Unblock/LMSourceMigu.m \
	Sources/Providers/Unblock/LMSourcePyNcmd.m \
	Sources/Providers/Unblock/LMSourceKuwo.m \
	Sources/Providers/Unblock/LMSourceKugou.m \
	Sources/Library/LMLibraryService.m \
	Sources/Lyrics/LMLyricParser.m \
	Sources/Lyrics/LMLyricIndex.m \
	Sources/Lyrics/LMLyricService.m \
	Sources/Media/LMImageLoader.m \
	Sources/Media/LMAudioProxy.m \
	Sources/Media/LMAudioProxySession.m \
	Sources/Media/LMAudioProxyConnection.m \
	Sources/Media/LMMediaEngine.m \
	Sources/Media/LMNowPlayingCenter.m \
	Sources/Media/LMPlaybackCoordinator.m \
	Sources/Library/LMLocalMusicService.m \
	Sources/Alarm/LMAlarmManager.m \
	Sources/UI/Theme/LMTheme.m \
	Sources/UI/Components/LMIconFactory.m \
	Sources/UI/Components/LMToast.m \
	Sources/UI/Components/LMSegmented.m \
	Sources/UI/Components/LMProgressSlider.m \
	Sources/UI/Components/LMTrackRow.m \
	Sources/UI/Components/LMPlaylistRow.m \
	Sources/UI/Components/LMMiniPlayerBar.m \
	Sources/UI/Components/LMBaseTableVC.m \
	Sources/UI/Components/LMLyricView.m \
	Sources/UI/Components/LMBackButton.m \
	Sources/UI/Screens/LMNavController.m \
	Sources/UI/Screens/LMRootTabController.m \
	Sources/UI/Screens/LMDiscoverVC.m \
	Sources/UI/Screens/LMSearchVC.m \
	Sources/UI/Screens/LMTrackListVC.m \
	Sources/UI/Screens/LMQueueVC.m \
	Sources/UI/Screens/LMLocalMusicVC.m \
	Sources/UI/Screens/LMSourceManagerVC.m \
	Sources/UI/Screens/LMMeVC.m \
	Sources/UI/Screens/LMAlarmSettingsVC.m \
	Sources/UI/Screens/LMNowPlayingVC.m \
	Sources/UI/Screens/LMQRLoginVC.m

LM_INCLUDES = -ISources/App -ISources/Foundation -ISources/Storage \
	-ISources/Crypto -ISources/Models -ISources/Network \
	-ISources/Providers -ISources/Providers/NetEase -ISources/Providers/Unblock -ISources/Library -ISources/Alarm \
	-ISources/Lyrics -ISources/Media \
	-ISources/UI/Theme -ISources/UI/Components -ISources/UI/Screens -ISources/Debug

LumoneIOS6_FILES = $(LM_SOURCES) $(LNK_FILES)
LumoneIOS6_FRAMEWORKS = UIKit Foundation CoreGraphics Security QuartzCore AVFoundation MediaPlayer CoreMedia
LumoneIOS6_LDFLAGS = $(LNK_LDFLAGS)

ifeq ($(ENABLE_AUTOTEST),1)
LumoneIOS6_CFLAGS = $(LNK_CFLAGS) $(LM_INCLUDES) -DLM_ENABLE_AUTOTEST=1
LumoneIOS6_FILES += Sources/Debug/LMAutotest.m Sources/Debug/LMTestSuite.m
else
LumoneIOS6_CFLAGS = $(LNK_CFLAGS) $(LM_INCLUDES)
endif

include $(THEOS_MAKE_PATH)/application.mk

# The CA bundle is a runtime resource; it must be inside the .app.
before-all::
	@mkdir -p Resources
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt 2>/dev/null || true

after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/var/mobile/LegacyApps/LumoneIOS6.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/LumoneIOS6.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@echo "==> Generated IPA: $(abspath $(THEOS_PACKAGE_DIR))/LumoneIOS6.ipa"
