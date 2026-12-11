export THEOS ?= /root/theos
TARGET := iphone:clang:6.1:6.0
ARCHS := armv7
TARGET_CODESIGN_FLAGS := -Hsha1 -S

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = LumoneAlarmHook
LumoneAlarmHook_FILES = LumoneAlarmHook.m
LumoneAlarmHook_FRAMEWORKS = Foundation UIKit
LumoneAlarmHook_CFLAGS = -fobjc-arc -Werror
LumoneAlarmHook_LDFLAGS = -lsubstrate

include $(THEOS_MAKE_PATH)/tweak.mk