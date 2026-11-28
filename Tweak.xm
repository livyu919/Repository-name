#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>

static NSString * const kDomain = @"com.user.autoonlinewallpaper";
static NSString * const kChanged = @"com.user.autoonlinewallpaper.settingschanged";
static NSString * const kTrigger = @"com.user.autoonlinewallpaper.triggernow";

static BOOL gEnabled = YES;
static BOOL gUnlockEnabled = YES;
static BOOL gLockEnabled = YES;
static BOOL gHomeEnabled = YES;
static BOOL gBusy = NO;
static NSString *gSource = @"bing";
static NSString *gURL = @"";
static NSString *gAPIKey = @"";
static NSString *gQuery = @"";
static NSString *gLocalPath = @"";
static NSTimeInterval gInterval = 0;
static NSTimeInterval gUnlockDelay = 2.0;
static NSTimeInterval gCooldown = 5.0;
static NSDate *gLastUnlockTrigger = nil;
static NSDate *gLastChange = nil;
static dispatch_source_t gTimer = nil;
static NSString *gLastLocalPath = nil;
static int gLockToken = 0;
static BOOL gDeviceLocked = NO;

static NSUserDefaults *AOWDefaults(void) {
    return [[NSUserDefaults alloc] initWithSuiteName:kDomain];
}

static void AOWPostLog(NSString *message) {
    NSLog(@"[AutoOnlineWallpaper] %@", message);
}

// 移除 [d synchronize] 防止阻塞主线程
static void AOWLoadSettings(void) {
    NSUserDefaults *d = AOWDefaults();
    gEnabled = [d objectForKey:@"enable"] ? [d boolForKey:@"enable"] : YES;
    gUnlockEnabled = [d objectForKey:@"unlockEnable"] ? [d boolForKey:@"unlockEnable"] : YES;
    gLockEnabled = [d objectForKey:@"lockScreen"] ? [d boolForKey:@"lockScreen"] : YES;
    gHomeEnabled = [d objectForKey:@"homeScreen"] ? [d boolForKey:@"homeScreen"] : YES;
    gSource = [d stringForKey:@"source"] ?: @"bing";
    gURL = [d stringForKey:@"url"] ?: @"";
    gAPIKey = [d stringForKey:@"apiKey"] ?: @"";
    gQuery = [d stringForKey:@"query"] ?: @"";
    gLocalPath = [d stringForKey:@"localPath"] ?: @"";
    gInterval = [d doubleForKey:@"interval"];
    if (gInterval < 0) gInterval = 0;
    gUnlockDelay = [d objectForKey:@"unlockDelay"] ? [d doubleForKey:@"unlockDelay"] : 2.0;
    if (gUnlockDelay < 0) gUnlockDelay = 0;
    if (gUnlockDelay > 30) gUnlockDelay = 30;
    gCooldown = [d objectForKey:@"unlockCooldown"] ? [d doubleForKey:@"unlockCooldown"] : 5.0;
    if (gCooldown < 3) gCooldown = 3;
    if (gCooldown > 120) gCooldown = 120;
}

static NSURLSession *AOWSession(void) {
    static NSURLSession *session = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = 25;
        c.timeoutIntervalForResource = 40;
        c.requestCachePolicy = NSURLRequestReloadIgnoringLocalCacheData;
        session = [NSURLSession sessionWithConfiguration:c];
    });
    return session;
}

static CGSize AOWScreenPixelSize(void) {
    __block CGSize size = CGSizeZero;
    if ([NSThread isMainThread]) {
        size = UIScreen.mainScreen.nativeBounds.size;
    } else {
        dispatch_sync(dispatch_get_main_queue(), ^{
            size = UIScreen.mainScreen.nativeBounds.size;
        });
    }
    return size;
}

static UIImage *AOWFitToScreen(UIImage *image) {
    CGSize target = AOWScreenPixelSize();
    CGSize src = CGSizeMake(image.size.width * image.scale, image.size.height * image.scale);
    if (target.width <= 0 || target.height <= 0 || src.width <= 0 || src.height <= 0) return image;
    CGFloat k = MAX(target.width / src.width, target.height / src.height);
    CGSize scaled = CGSizeMake(src.width * k, src.height * k);
    UIGraphicsImageRendererFormat *format = [[UIGraphicsImageRendererFormat alloc] init];
    format.scale = 1;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake((target.width - scaled.width) / 2, (target.height - scaled.height) / 2, scaled.width, scaled.height)];
    }];
}

static BOOL AOWSetWallpaperIOS17(UIImage *image, NSInteger locations) {
    if (@available(iOS 17.0, *)) {
        const char *frameworks[] = {
            "/System/Library/PrivateFrameworks/SpringBoardUIServices.framework/SpringBoardUIServices",
            "/System/Library/PrivateFrameworks/SpringBoardUI.framework/SpringBoardUI"
        };
        for (NSUInteger i = 0; i < sizeof(frameworks) / sizeof(frameworks[0]); i++) {
            void *handle = dlopen(frameworks[i], RTLD_LAZY | RTLD_LOCAL);
            if (!handle) continue;
            void *symbol = dlsym(handle, "SBSUIWallpaperSetImageAsWallpaperForLocations");
            if (symbol) {
                ((void (*)(id, NSInteger))symbol)(image, locations);
                AOWPostLog(@"通过 SBSUI 底层接口设置成功");
                return YES;
            }
        }
    }
    return NO;
}

static void AOWSetWallpaper(UIImage *image) {
    if (!image) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger locations = (gLockEnabled ? 1 : 0) | (gHomeEnabled ? 2 : 0);
        if (locations == 0) return;

        if (@available(iOS 17.0, *)) {
            if (AOWSetWallpaperIOS17(image, locations)) return;
        }

        Class cls = NSClassFromString(@"SBWallpaperController");
        id controller = nil;
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        if (cls && [cls respondsToSelector:sharedSel]) {
            controller = ((id (*)(id, SEL))objc_msgSend)(cls, sharedSel);
        }
        if (!controller) return;
        
        SEL modern = NSSelectorFromString(@"setWallpaperImage:forLocations:completionHandler:");
        if ([controller respondsToSelector:modern]) {
            void (^completion)(void) = ^{ AOWPostLog(@"SBWallpaperController 完成"); };
            ((void (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(controller, modern, image, (NSUInteger)locations, completion);
        }
    });
}

static id AOWParseJSON(NSData *data) {
    if (!data.length) return nil;
    return [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
}
static NSDictionary *AOWDict(id obj) { return [obj isKindOfClass:NSDictionary.class] ? obj : nil; }
static NSString *AOWString(id obj) { return ([obj isKindOfClass:NSString.class] && [(NSString *)obj length]) ? obj : nil; }
static NSError *AOWError(NSInteger code, NSString *message) {
    return [NSError errorWithDomain:@"AOW" code:code userInfo:@{NSLocalizedDescriptionKey:message}];
}

static void AOWDownloadImageURL(NSURL *url, void (^completion)(UIImage *image, NSError *error)) {
    if (!url || !url.scheme.length) { completion(nil, AOWError(10, @"无效网址")); return; }
    [[AOWSession() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (code < 200 || code >= 300) { completion(nil, AOWError(11, @"服务器状态异常")); return; }
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        if (!image) { completion(nil, AOWError(12, @"不是有效图片")); return; }
        completion(image, nil);
    }] resume];
}

static void AOWFetchBing(void (^completion)(UIImage *, NSError *)) {
    NSURL *api = [NSURL URLWithString:@"https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mkt=zh-CN"];
    [[AOWSession() dataTaskWithURL:api completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSDictionary *root = AOWDict(AOWParseJSON(data));
        id images = root[@"images"];
        if (![images isKindOfClass:NSArray.class] || [(NSArray *)images count] == 0) { completion(nil, AOWError(20, @"解析失败")); return; }
        NSArray *list = images;
        NSString *path = AOWString(AOWDict(list[arc4random_uniform((uint32_t)list.count)])[@"url"]);
        if (!path) { completion(nil, AOWError(20, @"解析失败")); return; }
        NSString *full = [path hasPrefix:@"http"] ? path : [@"https://www.bing.com" stringByAppendingString:path];
        NSString *uhd = [full containsString:@"1920x1080"] ? [full stringByReplacingOccurrencesOfString:@"1920x1080" withString:@"UHD"] : full;
        AOWDownloadImageURL([NSURL URLWithString:uhd], ^(UIImage *image, NSError *err) {
            if (image || [uhd isEqualToString:full]) { completion(image, err); return; }
            AOWDownloadImageURL([NSURL URLWithString:full], completion);
        });
    }] resume];
}

static void AOWFetchUnsplash(void (^completion)(UIImage *, NSError *)) {
    if (!gAPIKey.length) { completion(nil, AOWError(30, @"需要 Key")); return; }
    NSString *query = gQuery.length ? gQuery : @"nature landscape";
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
    [allowed addCharactersInString:@" -_."];
    NSString *encoded = [query stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: query;
    NSString *key = [gAPIKey stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.URLQueryAllowedCharacterSet] ?: gAPIKey;
    NSString *s = [NSString stringWithFormat:@"https://api.unsplash.com/photos/random?orientation=portrait&query=%@&client_id=%@", encoded, key];
    NSURL *url = [NSURL URLWithString:s];
    if (!url) { completion(nil, AOWError(32, @"URL 错误")); return; }
    [[AOWSession() dataTaskWithRequest:[NSMutableURLRequest requestWithURL:url] completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSDictionary *urls = AOWDict(AOWDict(AOWParseJSON(data))[@"urls"]);
        NSString *imageURL = AOWString(urls[@"full"]) ?: AOWString(urls[@"regular"]);
        if (!imageURL) { completion(nil, AOWError(31, @"无图片")); return; }
        AOWDownloadImageURL([NSURL URLWithString:imageURL], completion);
    }] resume];
}

static void AOWFetchCustom(void (^completion)(UIImage *, NSError *)) {
    NSURL *url = [NSURL URLWithString:gURL];
    if (!url || !url.scheme.length) { completion(nil, AOWError(39, @"地址无效")); return; }
    NSString *ext = url.pathExtension.lowercaseString;
    if ([@[@"jpg", @"jpeg", @"png", @"webp", @"heic"] containsObject:ext]) { AOWDownloadImageURL(url, completion); return; }
    [[AOWSession() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        UIImage *direct = data.length ? [UIImage imageWithData:data] : nil;
        if (direct) { completion(direct, nil); return; }
        id json = AOWParseJSON(data);
        NSDictionary *d = AOWDict(json);
        if (!d && [json isKindOfClass:NSArray.class]) d = AOWDict([(NSArray *)json firstObject]);
        NSString *imageURL = AOWString(d[@"url"]) ?: AOWString(d[@"image_url"]) ?: AOWString(d[@"image"]);
        if (!imageURL) { completion(nil, AOWError(40, @"格式不支持")); return; }
        AOWDownloadImageURL([NSURL URLWithString:imageURL], completion);
    }] resume];
}

static UIImage *AOWLoadLocalImage(NSError **error) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSMutableArray<NSString *> *valid = [NSMutableArray array];
    id raw = [AOWDefaults() objectForKey:@"libraryPaths"];
    if ([raw isKindOfClass:NSArray.class]) {
        for (id item in (NSArray *)raw) {
            if ([item isKindOfClass:NSString.class] && [fm fileExistsAtPath:item]) {
                [valid addObject:item];
            }
        }
    }
    if (valid.count > 1 && gLastLocalPath) [valid removeObject:gLastLocalPath];
    NSString *chosen = valid.count ? valid[arc4random_uniform((uint32_t)valid.count)] : gLocalPath;
    UIImage *image = chosen.length ? [UIImage imageWithContentsOfFile:chosen] : nil;
    if (image) {
        gLastLocalPath = chosen;
    } else if (error) {
        *error = AOWError(50, @"图库为空或读取失败");
    }
    return image;
}

static void AOWChangeWallpaperInternal(BOOL force) {
    if (!gEnabled || gBusy) return;
    if (!force && gLastChange && [[NSDate date] timeIntervalSinceDate:gLastChange] < gCooldown) return;
    gBusy = YES;
    void (^done)(UIImage *, NSError *) = ^(UIImage *image, NSError *error) {
        UIImage *fitted = (image && !error) ? AOWFitToScreen(image) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            gBusy = NO;
            if (!fitted) return;
            AOWSetWallpaper(fitted);
            gLastChange = [NSDate date];
        });
    };
    if ([gSource isEqualToString:@"bing"]) AOWFetchBing(done);
    else if ([gSource isEqualToString:@"unsplash"]) AOWFetchUnsplash(done);
    else if ([gSource isEqualToString:@"local"]) {
        NSError *error = nil;
        UIImage *image = AOWLoadLocalImage(&error);
        done(image, error);
    } else if ([gSource isEqualToString:@"custom"]) AOWFetchCustom(done);
}

static void AOWScheduleUnlockChange(void) {
    if (!gEnabled || !gUnlockEnabled) return;
    NSDate *now = [NSDate date];
    if (gLastUnlockTrigger && [now timeIntervalSinceDate:gLastUnlockTrigger] < gCooldown) return;
    NSDate *previous = gLastUnlockTrigger;
    gLastUnlockTrigger = now;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gUnlockDelay * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
        if (![UIApplication sharedApplication].protectedDataAvailable || gDeviceLocked) {
            gLastUnlockTrigger = previous;
            return;
        }
        AOWChangeWallpaperInternal(NO);
    });
}

static void AOWHandleLockState(void) {
    uint64_t state = 0;
    if (notify_get_state(gLockToken, &state) != NOTIFY_STATUS_OK) return;
    BOOL locked = (state != 0);
    BOOL wasLocked = gDeviceLocked;
    gDeviceLocked = locked;
    if (wasLocked && !locked) AOWScheduleUnlockChange();
}

static void AOWStartIntervalTimer(void) {
    if (gTimer) { dispatch_source_cancel(gTimer); gTimer = nil; }
    if (!gEnabled || gInterval < 60) return;
    gTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
    dispatch_source_set_timer(gTimer, dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gInterval * NSEC_PER_SEC)), (uint64_t)(gInterval * NSEC_PER_SEC), NSEC_PER_SEC);
    dispatch_source_set_event_handler(gTimer, ^{
        if ([UIApplication sharedApplication].protectedDataAvailable) AOWChangeWallpaperInternal(NO);
    });
    dispatch_resume(gTimer);
}

static void AOWSettingsChanged(void) {
    AOWLoadSettings();
    AOWStartIntervalTimer();
}

static void AOWDarwinCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    NSString *n = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n isEqualToString:kChanged]) AOWSettingsChanged();
        else if ([n isEqualToString:kTrigger]) AOWChangeWallpaperInternal(YES);
    });
}

// 核心修复：延迟 2 秒加载，彻底告别注销卡机
%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(2.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AOWSettingsChanged();
        });

        CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback, (__bridge CFStringRef)kChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback, (__bridge CFStringRef)kTrigger, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationProtectedDataDidBecomeAvailable object:nil queue:[NSOperationQueue mainQueue] usingBlock:^(NSNotification *note) { 
            AOWScheduleUnlockChange(); 
        }];
        
        notify_register_dispatch("com.apple.springboard.lockstate", &gLockToken, dispatch_get_main_queue(), ^(int token) { 
            AOWHandleLockState(); 
        });
        
        uint64_t initial = 0;
        if (notify_get_state(gLockToken, &initial) == NOTIFY_STATUS_OK) gDeviceLocked = (initial != 0);
    }
}
// 删除了 %hook SpringBoard 以避免重复触发死锁
