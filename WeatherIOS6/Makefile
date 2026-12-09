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

APPLICATION_NAME = MyWeather

MyWeather_FILES = main.m \
	AppDelegate.m \
	RootViewController.m \
	CityPagerController.m \
	WeatherViewController.m \
	CityListController.m \
	WeatherService.m \
	WeatherStyle.m \
	WeatherModels.m \
	CityStore.m \
	TemperatureChartView.m \
	SunArcView.m \
	LocationService.m \
	RegionIndex.m \
	Settings.m \
	SettingsViewController.m \
	ModuleDetailViewController.m \
	HomeCityPickerController.m
# CoreLocation 用于定位；QuartzCore 用于渐变与圆角
MyWeather_FRAMEWORKS = UIKit Foundation CoreGraphics QuartzCore CoreLocation
MyWeather_CFLAGS = -fobjc-arc
# 真机自测代码默认剥离；需要跑自测时：make WIOS6_AUTOTEST=1 ...
ifeq ($(WIOS6_AUTOTEST),1)
MyWeather_CFLAGS += -DWIOS6_AUTOTEST=1
endif

include $(THEOS_MAKE_PATH)/application.mk

# 顺带产出可直接分发的 .ipa。app 会装到 /Applications/MyWeather.app。
after-package::
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
	@mkdir -p "$(THEOS_OBJ_DIR)/ipa_tmp/Payload"
	@cp -a "$(THEOS_STAGING_DIR)/Applications/MyWeather.app" "$(THEOS_OBJ_DIR)/ipa_tmp/Payload/"
	@cd "$(THEOS_OBJ_DIR)/ipa_tmp" && zip -qr "$(abspath $(THEOS_PACKAGE_DIR))/MyWeather.ipa" Payload
	@rm -rf "$(THEOS_OBJ_DIR)/ipa_tmp"
