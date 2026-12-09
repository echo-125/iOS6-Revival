export THEOS ?= /root/theos
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = KumoneIOS6

KumoneIOS6_FRAMEWORKS = UIKit Foundation CoreGraphics AVFoundation MediaPlayer AudioToolbox CoreMedia

ifeq ($(ENABLE_AUTOTEST),1)
KumoneIOS6_CFLAGS = -fobjc-arc -DKM_ENABLE_AUTOTEST=1 -ISources/Models -ISources/Core -ISources/UI -ISources/Debug
else
KumoneIOS6_CFLAGS = -fobjc-arc -ISources/Models -ISources/Core -ISources/UI
endif

KumoneIOS6_FILES = \
	Sources/main.m \
	Sources/KMAppDelegate.m \
	Sources/Models/KMTrack.m \
	Sources/Models/KMPlaylist.m \
	Sources/Models/KMArtist.m \
	Sources/Models/KMAlbum.m \
	Sources/Models/KMLyricLine.m \
	Sources/Core/KMDirectCrypto.m \
	Sources/Core/KMSessionStore.m \
	Sources/Core/KMQRCodeGenerator.m \
	Sources/Core/KMLyricParser.m \
	Sources/Core/KMUnblockService.m \
	Sources/Core/KMAPIClient.m \
	Sources/Core/KMImageLoader.m \
	Sources/Core/KMLocalMusicService.m \
	Sources/Core/KMLyricIndex.m \
	Sources/Core/KMAlarmManager.m \
	Sources/Core/KMPlayerManager.m \
	Sources/Core/KMDiagnostics.m \
	Sources/UI/KMUITheme.m \
	Sources/UI/KMTrackCell.m \
	Sources/UI/KMMiniPlayerBar.m \
	Sources/UI/KMTableViewController.m \
	Sources/UI/KMPlaylistsVC.m \
	Sources/UI/KMTrackListVC.m \
	Sources/UI/KMSearchVC.m \
	Sources/UI/KMNowPlayingVC.m \
	Sources/UI/KMQueueVC.m \
	Sources/UI/KMSettingsVC.m \
	Sources/UI/KMAlarmSettingsVC.m \
	Sources/UI/KMQRLoginVC.m \
	Sources/UI/KMRootTabController.m \
	Sources/UI/KMToast.m

ifeq ($(ENABLE_AUTOTEST),1)
KumoneIOS6_FILES += Sources/Debug/KMM3Autotest.m
endif

include $(THEOS_MAKE_PATH)/application.mk

after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/Applications/KumoneIOS6.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/KumoneIOS6.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@echo "==> Generated IPA: $(abspath $(THEOS_PACKAGE_DIR))/KumoneIOS6.ipa"
