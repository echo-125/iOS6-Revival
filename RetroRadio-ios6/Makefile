export THEOS ?= /root/theos

# Four mandatory iOS 6 build/package gates
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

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
	src/Model/RRStation.m \
	src/Network/RRM3UParser.m \
	src/Audio/RRStreamRelay.m \
	src/Audio/RRAudioEngine.m \
	src/UI/RRRootViewController.m

RR_INCLUDES = \
	-Isrc \
	-Isrc/Core \
	-Isrc/Model \
	-Isrc/Network \
	-Isrc/Audio \
	-Isrc/UI

RetroRadio_FILES = $(RR_SOURCES)
RetroRadio_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore AVFoundation CoreMedia MediaPlayer
RetroRadio_CFLAGS = -fobjc-arc $(RR_INCLUDES)

ifeq ($(ENABLE_AUTOTEST),1)
RetroRadio_CFLAGS += -DENABLE_AUTOTEST=1
RetroRadio_FILES += src/Core/RRAutotestRunner.m
endif

include $(THEOS_MAKE_PATH)/application.mk
