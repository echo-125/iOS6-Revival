# 由 ios6 工作区脚手架生成。占位符已替换完毕。
# THEOS 用 ?= 兜底：已 export 的机器用环境变量，否则回落到 ~/theos。
export THEOS ?= /root/theos

TARGET := iphone:clang:6.1:6.0
ARCHS := armv7

# 四条硬门禁，少一条只得到黑屏 / Killed: 9
TARGET_CODESIGN_FLAGS := -Hsha1 -S
THEOS_PLATFORM_DEB_COMPRESSION_TYPE := gzip
_THEOS_PLATFORM_DPKG_DEB := ./scripts/deb_pack.sh

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = __APPNAME__

__APPNAME___FILES = main.m AppDelegate.m RootViewController.m
__APPNAME___FRAMEWORKS = UIKit Foundation CoreGraphics
__APPNAME___CFLAGS = -fobjc-arc

include $(THEOS_MAKE_PATH)/application.mk

# 顺带产出可直接分发的 .ipa。app 会装到 /Applications/__APPNAME__.app。
after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/Applications/__APPNAME__.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/__APPNAME__.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
