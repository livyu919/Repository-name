#import <UIKit/UIKit.h>
#import <ImageIO/ImageIO.h>
#import <objc/runtime.h>
#import <dlfcn.h>
#import <os/log.h>
#import <notify.h>

static void (*previous)(UIView *, SEL);
static char slot;
static os_log_t logHandle;
static NSHashTable<UIView *> *hosts;
static unsigned generation;
static void refresh(UIView *host) {
    UIImageView *layer = objc_getAssociatedObject(host, &slot);
    if (!layer) {
        layer = [[UIImageView alloc] initWithFrame:host.bounds];
        layer.autoresizingMask = UIViewAutoresizingFlexibleHeight | UIViewAutoresizingFlexibleWidth;
        layer.contentMode = UIViewContentModeScaleAspectFill;
        layer.clipsToBounds = YES;
        layer.userInteractionEnabled = NO;
        layer.accessibilityElementsHidden = YES;
        [host insertSubview:layer atIndex:0];
        objc_setAssociatedObject(host, &slot, layer, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [hosts addObject:host];
    }
    unsigned revision = generation;
    __weak UIImageView *target = layer;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{ @autoreleasepool {
        NSUserDefaults *prefs = [[NSUserDefaults alloc] initWithSuiteName:@"com.user.autoonlinewallpaper"];
        id on = [prefs objectForKey:@"enable"], home = [prefs objectForKey:@"homeScreen"];
        NSString *dir = @"/var/mobile/Library/AutoOnlineWallpaper/Library";
        NSArray *paths = [prefs arrayForKey:@"libraryPaths"];
        UIImage *image = nil;
        if ((!on || [on boolValue]) && (!home || [home boolValue]) && [[prefs stringForKey:@"source"] isEqual:@"local"]) for (id path in paths) {
            if (![path isKindOfClass:NSString.class] || ![[path stringByDeletingLastPathComponent] isEqual:dir]) continue;
            CGImageSourceRef s = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
            if (!s) continue;
            CGImageRef c = CGImageSourceCreateThumbnailAtIndex(s, 0, (__bridge CFDictionaryRef)@{(id)kCGImageSourceCreateThumbnailFromImageAlways:@YES,(id)kCGImageSourceCreateThumbnailWithTransform:@YES,(id)kCGImageSourceShouldCacheImmediately:@YES,(id)kCGImageSourceThumbnailMaxPixelSize:@1536});
            CFRelease(s); if (c) { image = [UIImage imageWithCGImage:c]; CGImageRelease(c); break; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (target && revision == generation) { target.image = image; os_log(logHandle,"HomePreview image attached=%{public}d",image != nil); } });
    }});
}
static void moved(UIView *v,SEL s) { previous(v,s); if (v.window) refresh(v); }
__attribute__((constructor)) static void start(void) {
    logHandle = os_log_create("com.user.autoonlinewallpaper","preview"); os_log(logHandle,"ApelinLoaded %{public}s",APELIN_BUILD_ID);
    dispatch_async(dispatch_get_main_queue(), ^{
        Class cls = NSClassFromString(@"SBRootFolderView"); SEL sel = @selector(didMoveToWindow);
        void (*hook)(Class,SEL,IMP,IMP *) = dlsym(RTLD_DEFAULT,"MSHookMessageEx");
        if (!hook || !class_getInstanceMethod(cls,sel)) return;
        hosts = [NSHashTable weakObjectsHashTable]; hook(cls,sel,(IMP)moved,(IMP *)&previous);
        int token; notify_register_dispatch("com.user.autoonlinewallpaper.settingschanged",&token,dispatch_get_main_queue(),^(int t){ ++generation; for (UIView *host in hosts.allObjects) if (host.window) refresh(host); });
    });
}
