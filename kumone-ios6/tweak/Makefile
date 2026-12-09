export THEOS ?= /root/theos
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = KumoneAlarmHook
KumoneAlarmHook_FILES = KumoneAlarmHook.m
KumoneAlarmHook_FRAMEWORKS = Foundation UIKit
KumoneAlarmHook_CFLAGS = -fobjc-arc -Werror
KumoneAlarmHook_LDFLAGS = -lsubstrate

include $(THEOS_MAKE_PATH)/tweak.mk
