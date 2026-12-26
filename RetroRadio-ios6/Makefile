export THEOS ?= /root/theos

# Four mandatory iOS 6 build/package gates
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

# Reuse verified static OpenSSL 3.5.8 + libcurl 8.23 + zlib 1.3.2
LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = RetroRadio

# Data-partition install: / only has ~33 MB free, and on iOS 6 a real bundle
# directly inside /Applications is treated as a system app and skips the rounded
# SpringBoard icon mask. postinst creates /Applications/RetroRadio.app symlink.
RetroRadio_INSTALL_PATH = /var/mobile/LegacyApps

RR_SOURCES = \
	src/main.m \
	src/AppDelegate.m \
	src/Core/RRLogger.m \
	src/Core/RRPreferences.m \
	src/Model/RRStation.m \
	src/Model/RRStationStore.m \
	src/Network/RRM3UParser.m \
	src/Network/RRHTTPClient.m \
	src/Network/RRRadioBrowserAPI.m \
	src/Network/RRImageCache.m \
	src/Network/RRArtworkResolver.m \
	src/Audio/RRStreamRelay.m \
	src/Audio/RRAudioEngine.m \
	src/UI/RRTheme.m \
	src/UI/RRStationCell.m \
	src/UI/RRMiniPlayerBar.m \
	src/UI/RRNowPlayingViewController.m \
	src/UI/RRWaveMapViewController.m \
	src/UI/RRCassetteBlindBoxViewController.m \
	src/UI/RRStationListViewController.m \
	src/UI/RRFavoritesViewController.m \
	src/UI/RRSearchViewController.m \
	src/UI/RRSettingsViewController.m \
	src/UI/RRNodeProbeViewController.m \
	src/UI/RRLandscapeSkinRenderer.m \
	src/UI/RRLandscapeWidgets.m \
	src/UI/RRLandscapeRadioViewController.m \
	src/UI/RRMainTabBarController.m

RR_INCLUDES = \
	-Isrc \
	-Isrc/Core \
	-Isrc/Model \
	-Isrc/Network \
	-Isrc/Audio \
	-Isrc/UI

RetroRadio_FILES = $(RR_SOURCES) $(LNK_FILES)
RetroRadio_FRAMEWORKS = UIKit Foundation CoreGraphics ImageIO Security QuartzCore AVFoundation CoreMedia MediaPlayer AudioToolbox
RetroRadio_CFLAGS = -fobjc-arc -Werror -DRR_ENABLE_LNK=1 $(LNK_CFLAGS) $(RR_INCLUDES)
RetroRadio_LDFLAGS = $(LNK_LDFLAGS)

ifeq ($(ENABLE_AUTOTEST),1)
RetroRadio_CFLAGS += -DENABLE_AUTOTEST=1
RetroRadio_FILES += src/Core/RRAutotestRunner.m
endif

include $(THEOS_MAKE_PATH)/application.mk

before-all::
	@test -s Resources/ca-bundle.crt || cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt
