# LNKPoC — integration and acceptance harness for LegacyNetworkKit.
# Runs the P1-P3 checks on the device and writes the result to
# /var/mobile/LNKPoC.log.

export THEOS ?= /root/theos
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

LNK_ROOT = ../LegacyNetworkKit
include $(LNK_ROOT)/LegacyNetworkKit.mk

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = LNKPoC

LNKPoC_FILES = main.m AppDelegate.m RootViewController.m lnk_tests.m lnk_smoke.c $(LNK_FILES)
LNKPoC_FRAMEWORKS = UIKit Foundation CoreGraphics
LNKPoC_CFLAGS = $(LNK_CFLAGS)
LNKPoC_LDFLAGS = $(LNK_LDFLAGS)

include $(THEOS_MAKE_PATH)/application.mk

# the CA bundle is a runtime resource, not something to compile
before-all::
	@cp -f $(LNK_CA_BUNDLE) Resources/ca-bundle.crt 2>/dev/null || true
