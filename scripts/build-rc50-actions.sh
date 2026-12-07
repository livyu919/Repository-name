#!/bin/sh
set -eu
: "${APELIN_PROJECT_ROOT:?}" "${TMPDIR:?}" "${APELIN_PACKAGE_DIR:?}"
stage=$(mktemp -d "${TMPDIR%/}/aow-actions.XXXXXX")
trap 'rm -rf -- "${stage:?}"' EXIT
unzip -q LockScreenPictorial-rc50-source.zip -d "${stage:?}"
cp rc50/UnlockWorker.m "${stage:?}/Worker.m"
icons=layout/Library/PreferenceLoader/Preferences
cp "${icons:?}"/AutoOnlineWallpaper*.png "${stage:?}/${icons:?}/"
cp Preferences/SelectedPhoto.h Preferences/WallpaperActions.inc Preferences/RespringServices.h "${stage:?}/Preferences/"
cp Preferences/Resources/Root.plist "${stage:?}/Preferences/Resources/"
cd "${stage:?}"
awk '
    /^Description:/ {
        print "Description: 解锁后或按设定的时间间隔，自动运行你指定的快捷指令更换壁纸。"
        print " 首次使用可在插件设置中添加「在线更换壁纸」。这条快捷指令会先返回主屏幕，再下载并应用新壁纸。"
        description = 1
        next
    }
    description && /^[[:blank:]]/ { next }
    { description = 0; print }
' control > control.new
mv control.new control
sed -i 's/锁屏画报/在线更换壁纸/g' control Preferences/Resources/Root.plist \
    Preferences/AOWRootListController.m "$icons/AutoOnlineWallpaper.plist"
sed -i '1i #import "RespringServices.h"\n#import "SelectedPhoto.h"' Preferences/AOWRootListController.m
sed -i 's/-framework Preferences /-framework Preferences -lsqlite3 -weak_framework SpringBoardServices -weak_framework FrontBoardServices /' scripts/build-apelin.sh
sed -i 's/^Version:.*/Version: 2.2.8/; /^Section:/a Icon: https://raw.githubusercontent.com/livyu919/Repository-name/main/depictions/com.user.autoonlinewallpaper/icon.png' control
sed -i '/^#import <UIKit\/UIKit.h>/a #import <dlfcn.h>\n#import <fcntl.h>\n#import <unistd.h>\n#import <errno.h>' Preferences/AOWRootListController.m
sed -i '/^- (void)showMessage:/i #include "WallpaperActions.inc"' Preferences/AOWRootListController.m
sed -i 's|/AutoOnlineWallpaper\.png "${bundle|/AutoOnlineWallpaper*.png "${bundle|' scripts/build-apelin.sh
sh -n scripts/build-apelin.sh
APELIN_PROJECT_ROOT="${stage:?}" sh scripts/build-apelin.sh
