ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:15.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AutoOnlineWallpaper
AutoOnlineWallpaper_FILES = Tweak.xm
AutoOnlineWallpaper_FILTER = Bundles = com.apple.springboard
AutoOnlineWallpaper_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function
AutoOnlineWallpaper_FRAMEWORKS = UIKit Foundation CoreFoundation

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Preferences
include $(THEOS_MAKE_PATH)/aggregate.mk
