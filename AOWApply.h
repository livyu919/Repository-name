#pragma once

#import <UIKit/UIKit.h>
#import <dispatch/dispatch.h>
#import <dlfcn.h>

// iOS 17.0 arm64e: SpringBoardUIServices takes the image in x0 and the
// location mask in x1, constructs default options, and returns the setter's
// Boolean result. SBFStringForWallpaperLocations(1/2/3) reports lock/home/both.
typedef NS_ENUM(uint8_t, AOWApplyStatus) {
    AOWImageInvalid = 0, AOWSubmitted = 1, AOWFrameworkUnavailable = 2,
    AOWFunctionUnavailable = 3, AOWSetterDeclined = 4
};

static AOWApplyStatus AOWApplyDetailed(UIImage *image, BOOL lock, BOOL home) {
    const NSUInteger locations = (lock ? 1u : 0u) | (home ? 2u : 0u);
    if (!image || !locations) return AOWImageInvalid;

    typedef BOOL (*SetWallpaper)(UIImage *, NSUInteger);
    static void *framework;
    static SetWallpaper setWallpaper;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        // Retain the framework handle for the lifetime of the cached function.
        framework = dlopen("/System/Library/PrivateFrameworks/"
                                 "SpringBoardUIServices.framework/SpringBoardUIServices",
                                 RTLD_LAZY | RTLD_LOCAL);
        if (framework) {
            setWallpaper = (SetWallpaper)dlsym(framework, "SBSUIWallpaperSetImageAsWallpaperForLocations");
        }
    });
    if (!framework) return AOWFrameworkUnavailable;
    if (!setWallpaper) return AOWFunctionUnavailable;
    return setWallpaper(image, locations) ? AOWSubmitted : AOWSetterDeclined;
}

static BOOL AOWApply(UIImage *image, BOOL lock, BOOL home) {
    return AOWApplyDetailed(image, lock, home) == AOWSubmitted;
}
