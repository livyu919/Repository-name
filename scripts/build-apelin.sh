#!/bin/sh
set -eu
: "${APELIN_PACKAGE_DIR:?run through apelin_project_build}" "${APELIN_PROJECT_ROOT:?}"
: "${APELIN_BOOTSTRAP:?}" "${APELIN_ARCHITECTURE:?}" "${APELIN_PREFIX?}"
: "${APELIN_BUILD_ID:?}" "${TMPDIR:?}" "${SDKROOT:?}"
case "$APELIN_BOOTSTRAP:$APELIN_ARCHITECTURE:$APELIN_PREFIX" in
    roothide:iphoneos-arm64e:) archs=arm64e; macro=APELIN_BOOTSTRAP_ROOTHIDE ;;
    rootless:iphoneos-arm64:/var/jb) archs='arm64 arm64e'; macro=APELIN_BOOTSTRAP_ROOTLESS ;;
    *) echo 'Unexpected bootstrap, architecture or prefix' >&2; exit 1 ;;
esac
stage=$(mktemp -d "${TMPDIR%/}/aow.XXXXXX")
trap 'rm -rf -- "${stage:?}"' EXIT
mkdir "${stage:?}/package" "${stage:?}/work"
root="$stage/package"
lib="$root$APELIN_PREFIX/Library"
prefs=AutoOnlineWallpaperPrefs
bundle="$lib/PreferenceBundles/$prefs.bundle"
mkdir -p "$root/DEBIAN" "$bundle" "$lib/LaunchDaemons" "$root$APELIN_PREFIX/usr/libexec"
cp -R layout/Library/PreferenceLoader "${lib:?}/"
sed "s|@PREFIX@|$APELIN_PREFIX|g" packaging/worker.plist > "$lib/LaunchDaemons/com.user.autoonlinewallpaper.worker.plist"
sed "s|@PREFIX@|$APELIN_PREFIX|g" packaging/imagejob.plist > "$lib/LaunchDaemons/com.user.autoonlinewallpaper.imagejob.plist"
for hook in postinst prerm; do
    sed "s|@PREFIX@|$APELIN_PREFIX|g" "packaging/$hook" > "$root/DEBIAN/$hook"
    chmod 755 "$root/DEBIAN/$hook"
done
cp Preferences/Resources/*.plist "${bundle:?}/"
cp layout/Library/PreferenceLoader/Preferences/AutoOnlineWallpaper.png "${bundle:?}/"
sed "s/^Architecture:.*/Architecture: $APELIN_ARCHITECTURE/" control > "$root/DEBIAN/control"
pkgid=$(sed -n 's/^Package: //p' control)
cd "${stage:?}/work"
export IPHONEOS_DEPLOYMENT_TARGET=17.0
case "${APELIN_CONFIGURATION:?}" in
    debug) set -- -O0 -g ;;
    release) set -- -Os ;;
    *) exit 1 ;;
esac
for arch in $archs; do
    clang -arch "$arch" "$@" -fobjc-arc -D"$macro=1" \
        "-DAPELIN_BUILD_ID=\"$APELIN_BUILD_ID\"" "-DAPELIN_PACKAGE_ID=\"${pkgid:?}\"" \
        "$APELIN_PROJECT_ROOT/Worker.m" -framework Foundation -o "worker.$arch"
    clang -arch "$arch" "$@" -fobjc-arc "$APELIN_PROJECT_ROOT/ImageJob.m" -framework UIKit -framework Foundation \
        -framework CoreFoundation -framework CoreGraphics -framework ImageIO -o "imagejob.$arch"
    clang -arch "$arch" "$@" -fobjc-arc -bundle -F"$SDKROOT/System/Library/PrivateFrameworks" -framework Preferences \
        "$APELIN_PROJECT_ROOT/Preferences/AOWRootListController.m" -framework UIKit \
        -framework Foundation -framework CoreFoundation -framework PhotosUI -framework ImageIO -framework CoreGraphics -o "prefs.$arch"
    clang -arch "$arch" "$@" -fobjc-arc -dynamiclib -install_name @rpath/AOWHomePreview.dylib "-DAPELIN_BUILD_ID=\"$APELIN_BUILD_ID\"" "$APELIN_PROJECT_ROOT/AOWHomePreview.m" -framework UIKit -framework Foundation -framework ImageIO -framework CoreGraphics -o "preview.$arch"
done
for product in worker imagejob prefs preview; do
    if [ "$archs" = arm64e ]; then
        cp "$product.arm64e" "${product:?}"
    else
        lipo -create "$product.arm64" "$product.arm64e" -output "$product"
    fi
    ldid -S "$product"
done
dest="${lib:?}/MobileSubstrate/DynamicLibraries"
mkdir -p "$dest"
install -m 755 preview "${dest:?}/AOWHomePreview.dylib"
install -m 644 "$APELIN_PROJECT_ROOT/Filter.plist" "${dest:?}/AOWHomePreview.plist"
install -m 755 imagejob "${root:?}$APELIN_PREFIX/usr/libexec/aow-image-job"
install -m 755 worker "${root:?}$APELIN_PREFIX/usr/libexec/aow-worker"
install -m 755 prefs "${bundle:?}/$prefs"
dpkg-deb --root-owner-group -b "${root:?}" "${APELIN_PACKAGE_DIR:?}/"
