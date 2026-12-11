ARCHS = arm64 arm64e
TARGET = iphone:clang:latest:17.0
THEOS_PACKAGE_SCHEME = roothide

include $(THEOS)/makefiles/common.mk

TOOL_NAME = aow-worker
aow-worker_FILES = Worker.m
aow-worker_CFLAGS = -fobjc-arc
aow-worker_FRAMEWORKS = UIKit Foundation CoreFoundation CoreGraphics ImageIO
aow-worker_INSTALL_PATH = /usr/libexec
include $(THEOS_MAKE_PATH)/tool.mk
SUBPROJECTS += Preferences
include $(THEOS_MAKE_PATH)/aggregate.mk

after-stage::
	install -d "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/LaunchDaemons" "$(THEOS_STAGING_DIR)/DEBIAN"
	sed 's|@PREFIX@|$(THEOS_PACKAGE_INSTALL_PREFIX)|g' packaging/worker.plist > "$(THEOS_STAGING_DIR)$(THEOS_PACKAGE_INSTALL_PREFIX)/Library/LaunchDaemons/com.user.autoonlinewallpaper.worker.plist"
	for hook in postinst prerm; do sed 's|@PREFIX@|$(THEOS_PACKAGE_INSTALL_PREFIX)|g' packaging/$$hook > "$(THEOS_STAGING_DIR)/DEBIAN/$$hook" && chmod 755 "$(THEOS_STAGING_DIR)/DEBIAN/$$hook" || exit 1; done
