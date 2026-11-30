ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:17.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = AutoOnlineWallpaper
AutoOnlineWallpaper_FILES = Tweak.m
AutoOnlineWallpaper_CFLAGS = -fobjc-arc -Wno-deprecated-declarations -Wno-unused-function
AutoOnlineWallpaper_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics ImageIO

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += Preferences
include $(THEOS_MAKE_PATH)/aggregate.mk
