#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <notify.h>
#import <dlfcn.h>

static NSString * const kDomain = @"com.user.autoonlinewallpaper";
static NSString * const kChanged = @"com.user.autoonlinewallpaper.settingschanged";
static NSString * const kTrigger = @"com.user.autoonlinewallpaper.triggernow";
static NSString * const kLog = @"[AutoOnlineWallpaper]";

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
    NSLog(@"%@ %@", kLog, message);
}

static void AOWLoadSettings(void) {
    NSUserDefaults *d = AOWDefaults();
    [d synchronize];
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
    if (gCooldown > 120 alloc) gCoold]own = 120;
    AOWPost initLog([NSString stringWithFormat:@"配置已加载];
：enabled=%d source=%@ interval=   %.0f unlockDelay=%.1f format cooldown=%.1.scf",
                gEnabled, gSource, gInterval, gUnlockDelayale, gCooldown]);
}

static NSURL =Session *AOWSession(void) {
    static NSURLSession * session = nil;
    static dispatch1_once_t once;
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
    UIGraphicsImageRendererFormat *format = [[UIGraphicsImageRendererFormat;
    format.opaque = YES;
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
    return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        [image drawInRect:CGRectMake((target.width - scaled.width) / 2,
                                     (target.height - scaled.height) / 2,
                                     scaled.width, scaled.height)];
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
                AOWPostLog([NSString stringWithFormat:@"iOS 17：通过 SBSUIWallpaperSetImageAsWallpaperForLocations 设置，locations=%ld", (long)locations]);
                return YES;
            }
        }

        Class previewClass = NSClassFromString(@"SBSUIWallpaperPreviewViewController");
        SEL initSelector = NSSelectorFromString(@"initWithImage:");
        SEL setSelector = NSSelectorFromString(@"setWallpaperForLocations:");
        if (previewClass && [previewClass instancesRespondToSelector:initSelector] &&
            [previewClass instancesRespondToSelector:setSelector]) {
            id preview = ((id (*)(id, SEL, id))objc_msgSend)([previewClass alloc], initSelector, image);
            if (preview) {
                ((void (*)(id, SEL, NSInteger))objc_msgSend)(preview, setSelector, locations);
                AOWPostLog([NSString stringWithFormat:@"iOS 17：调用 SBSUIWallpaperPreviewViewController，locations=%ld", (long)locations]);
                return YES;
            }
        }
        AOWPostLog(@"iOS 17 PosterBoard setter 未找到；继续尝试 SBWallpaperController 兼容接口");
    }
    return NO;
}

static void AOWSetWallpaper(UIImage *image) {
    if (!image) { AOWPostLog(@"图片为空，取消设置"); return; }
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger locations = (gLockEnabled ? 1 : 0) | (gHomeEnabled ? 2 : 0);
        if (locations == 0) { AOWPostLog(@"锁屏和主屏幕均未启用"); return; }

        if (@available(iOS 17.0, *)) {
            if (AOWSetWallpaperIOS17(image, locations)) return;
        }

        Class cls = NSClassFromString(@"SBWallpaperController");
        id controller = nil;
        SEL sharedSel = NSSelectorFromString(@"sharedInstance");
        if (cls && [cls respondsToSelector:sharedSel]) {
            controller = ((id (*)(id, SEL))objc_msgSend)(cls, sharedSel);
        }
        if (!controller) {
            AOWPostLog(@"无法取得 SBWallpaperController，系统私有壁纸 API 不兼容；请用当前系统 class-dump 验证");
            return;
        }
        SEL modern = NSSelectorFromString(@"setWallpaperImage:forLocations:completionHandler:");
        SEL legacy = NSSelectorFromString(@"setImage:forWallpaperLocation:wallpaperMode:");
        if ([controller respondsToSelector:modern]) {
            void (^completion)(void) = ^{ AOWPostLog(@"SBWallpaperController 完成回调"); };
            ((void (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(controller, modern, image, (NSUInteger)locations, completion);
            AOWPostLog([NSString stringWithFormat:@"已调用 SBWallpaperController 现代接口，locations=%lu", (unsigned long)locations]);
        } else if ([controller respondsToSelector:legacy]) {
            if (gLockEnabled) ((void (*)(id, SEL, id, NSInteger, NSInteger))objc_msgSend)(controller, legacy, image, 1, 0);
            if (gHomeEnabled) ((void (*)(id, SEL, id, NSInteger, NSInteger))objc_msgSend)(controller, legacy, image, 2, 0);
            AOWPostLog(@"已调用 SBWallpaperController 旧接口");
        } else {
            AOWPostLog(@"未找到可用壁纸方法；PosterBoard 适配需要设备对应版本私有 API");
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
    return [NSError errorWithDomain:@"AutoOnlineWallpaper" code:code userInfo:@{NSLocalizedDescriptionKey:message}];
}

static void AOWDownloadImageURL(NSURL *url, void (^completion)(UIImage *image, NSError *error)) {
    if (!url || !url.scheme.length) { completion(nil, AOWError(10, @"图片网址无效")); return; }
    [[AOWSession() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSInteger code = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (code < 200 || code >= 300) {
            completion(nil, AOWError(11, [NSString stringWithFormat:@"服务器返回状态 %ld", (long)code]));
            return;
        }
        if (data.length > 30 * 1024 * 1024) {
            completion(nil, AOWError(13, @"图片过大（超过 30MB）"));
            return;
        }
        UIImage *image = data.length ? [UIImage imageWithData:data] : nil;
        if (!image) { completion(nil, AOWError(12, @"响应内容不是有效图片")); return; }
        completion(image, nil);
    }] resume];
}

static void AOWFetchBing(void (^completion)(UIImage *, NSError *)) {
    NSURL *api = [NSURL URLWithString:@"https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=8&mkt=zh-CN"];
    [[AOWSession() dataTaskWithURL:api completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (status < 200 || status >= 300) { completion(nil, AOWError(21, [NSString stringWithFormat:@"Bing HTTP 状态 %ld", (long)status])); return; }
        NSDictionary *root = AOWDict(AOWParseJSON(data));
        id images = root[@"images"];
        if (![images isKindOfClass:NSArray.class] || [(NSArray *)images count] == 0) {
            completion(nil, AOWError(20, @"无法解析 Bing 每日壁纸地址"));
            return;
        }
        NSArray *list = images;
        NSString *path = AOWString(AOWDict(list[arc4random_uniform((uint32_t)list.count)])[@"url"]);
        if (!path) { completion(nil, AOWError(20, @"无法解析 Bing 每日壁纸地址")); return; }
        NSString *full = [path hasPrefix:@"http"] ? path : [@"https://www.bing.com" stringByAppendingString:path];
        NSString *uhd = [full containsString:@"1920x1080"]
            ? [full stringByReplacingOccurrencesOfString:@"1920x1080" withString:@"UHD"]
            : full;
        AOWDownloadImageURL([NSURL URLWithString:uhd], ^(UIImage *image, NSError *err) {
            if (image || [uhd isEqualToString:full]) { completion(image, err); return; }
            AOWDownloadImageURL([NSURL URLWithString:full], completion);
        });
    }] resume];
}

static void AOWFetchUnsplash(void (^completion)(UIImage *, NSError *)) {
    if (!gAPIKey.length) { completion(nil, AOWError(30, @"Unsplash 需要填写 Access Key")); return; }
    NSString *query = gQuery.length ? gQuery : @"nature landscape";
    NSMutableCharacterSet *allowed = [NSMutableCharacterSet alphanumericCharacterSet];
    [allowed addCharactersInString:@" -_."];
    NSString *encoded = [query stringByAddingPercentEncodingWithAllowedCharacters:allowed] ?: query;
    NSString *key = [gAPIKey stringByAddingPercentEncodingWithAllowedCharacters:
                     NSCharacterSet.URLQueryAllowedCharacterSet] ?: gAPIKey;
    NSString *s = [NSString stringWithFormat:
                   @"https://api.unsplash.com/photos/random?orientation=portrait&query=%@&client_id=%@",
                   encoded, key];
    NSURL *url = [NSURL URLWithString:s];
    if (!url) { completion(nil, AOWError(32, @"Unsplash 请求地址无效，请检查关键词和 Key")); return; }
    NSMutableURLRequest *request = [NSMutableURLRequest requestWithURL:url];
    request.timeoutInterval = 25;
    [[AOWSession() dataTaskWithRequest:request completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (status < 200 || status >= 300) { completion(nil, AOWError(33, [NSString stringWithFormat:@"Unsplash HTTP 状态 %ld", (long)status])); return; }
        NSDictionary *urls = AOWDict(AOWDict(AOWParseJSON(data))[@"urls"]);
        NSString *imageURL = AOWString(urls[@"full"]) ?: AOWString(urls[@"regular"]);
        if (!imageURL) {
            completion(nil, AOWError(31, @"Unsplash 响应中没有图片地址（Key 无效或额度用尽）"));
            return;
        }
        AOWDownloadImageURL([NSURL URLWithString:imageURL], completion);
    }] resume];
}

static void AOWFetchCustom(void (^completion)(UIImage *, NSError *)) {
    NSURL *url = [NSURL URLWithString:gURL];
    if (!url || !url.scheme.length) { completion(nil, AOWError(39, @"自定义 API 地址无效")); return; }
    NSString *ext = url.pathExtension.lowercaseString;
    if ([@[@"jpg", @"jpeg", @"png", @"webp", @"heic"] containsObject:ext]) {
        AOWDownloadImageURL(url, completion);
        return;
    }
    [[AOWSession() dataTaskWithURL:url completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error) { completion(nil, error); return; }
        NSInteger status = [response isKindOfClass:NSHTTPURLResponse.class] ? ((NSHTTPURLResponse *)response).statusCode : 0;
        if (status < 200 || status >= 300) { completion(nil, AOWError(41, [NSString stringWithFormat:@"自定义 API HTTP 状态 %ld", (long)status])); return; }
        UIImage *direct = data.length ? [UIImage imageWithData:data] : nil;
        if (direct) { completion(direct, nil); return; }
        id json = AOWParseJSON(data);
        NSDictionary *d = AOWDict(json);
        if (!d && [json isKindOfClass:NSArray.class]) d = AOWDict([(NSArray *)json firstObject]);
        NSString *imageURL = AOWString(d[@"url"]) ?: AOWString(d[@"image_url"]) ?: AOWString(d[@"image"]);
        if (!imageURL) {
            completion(nil, AOWError(40, @"自定义 API 需返回图片，或 JSON 的 url/image_url/image 字段"));
            return;
        }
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
        *error = AOWError(50, @"本地图库为空或图片无法读取，请先从相册导入图片");
    }
    return image;
}

static void AOWChangeWallpaperInternal(BOOL force) {
    if (!gEnabled || gBusy) return;
    if (!gLockEnabled && !gHomeEnabled) return;
    if (!force && gLastChange && [[NSDate date] timeIntervalSinceDate:gLastChange] < gCooldown) {
        AOWPostLog(@"冷却中，跳过本次更换");
        return;
    }
    gBusy = YES;
    void (^done)(UIImage *, NSError *) = ^(UIImage *image, NSError *error) {
        UIImage *fitted = (image && !error) ? AOWFitToScreen(image) : nil;
        dispatch_async(dispatch_get_main_queue(), ^{
            gBusy = NO;
            if (!fitted) {
                AOWPostLog([NSString stringWithFormat:@"获取壁纸失败：%@",
                            error.localizedDescription ?: @"未知错误"]);
                return;
            }
            AOWSetWallpaper(fitted);
            gLastChange = [NSDate date];
        });
    };
    if ([gSource isEqualToString:@"bing"]) {
        AOWFetchBing(done);
    } else if ([gSource isEqualToString:@"unsplash"]) {
        AOWFetchUnsplash(done);
    } else if ([gSource isEqualToString:@"local"]) {
        NSError *error = nil;
        UIImage *image = AOWLoadLocalImage(&error);
        done(image, error);
    } else if ([gSource isEqualToString:@"custom"]) {
        AOWFetchCustom(done);
    } else {
        done(nil, AOWError(51, @"未知壁纸来源，请选择 bing/unsplash/custom/local"));
    }
}

static void AOWScheduleUnlockChange(void) {
    if (!gEnabled || !gUnlockEnabled) return;
    NSDate *now = [NSDate date];
    if (gLastUnlockTrigger && [now timeIntervalSinceDate:gLastUnlockTrigger] < gCooldown) {
        AOWPostLog(@"解锁事件处于冷却时间，忽略重复触发");
        return;
    }
    NSDate *previous = gLastUnlockTrigger;
    gLastUnlockTrigger = now;
    AOWPostLog([NSString stringWithFormat:@"检测到解锁，%.1f 秒后检查桌面状态", gUnlockDelay]);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gUnlockDelay * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        UIApplication *app = [UIApplication sharedApplication];
        if (!app.protectedDataAvailable || gDeviceLocked) {
            AOWPostLog(@"设备尚未回到可交互桌面状态，本次解锁更换已跳过");
            gLastUnlockTrigger = previous;
            return;
        }
        AOWPostLog(@"解锁后桌面状态确认，开始更换壁纸");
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
    dispatch_source_set_timer(gTimer,
                              dispatch_time(DISPATCH_TIME_NOW, (int64_t)(gInterval * NSEC_PER_SEC)),
                              (uint64_t)(gInterval * NSEC_PER_SEC),
                              NSEC_PER_SEC);
    dispatch_source_set_event_handler(gTimer, ^{
        if ([UIApplication sharedApplication].protectedDataAvailable) {
            AOWChangeWallpaperInternal(NO);
        }
    });
    dispatch_resume(gTimer);
}

static void AOWSettingsChanged(void) {
    AOWLoadSettings();
    AOWStartIntervalTimer();
}

static void AOWDarwinCallback(CFNotificationCenterRef center, void *observer,
                              CFStringRef name, const void *object,
                              CFDictionaryRef userInfo) {
    NSString *n = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n isEqualToString:kChanged]) {
            AOWSettingsChanged();
        } else if ([n isEqualToString:kTrigger]) {
            AOWChangeWallpaperInternal(YES);
        }
    });
}

%ctor {
    @autoreleasepool {
        AOWSettingsChanged();
        CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback,
                                        (__bridge CFStringRef)kChanged, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback,
                                        (__bridge CFStringRef)kTrigger, NULL,
                                        CFNotificationSuspensionBehaviorDeliverImmediately);
        [[NSNotificationCenter defaultCenter] addObserverForName:UIApplicationProtectedDataDidBecomeAvailable
                                                          object:nil
                                                           queue:[NSOperationQueue mainQueue]
                                                      usingBlock:^(NSNotification *note) {
            AOWScheduleUnlockChange();
        }];
        notify_register_dispatch("com.apple.springboard.lockstate", &gLockToken,
                                 dispatch_get_main_queue(), ^(int token) {
            AOWHandleLockState();
        });
        uint64_t initial = 0;
        if (notify_get_state(gLockToken, &initial) == NOTIFY_STATUS_OK) {
            gDeviceLocked = (initial != 0);
        }
        AOWPostLog(@"Tweak 已加载；解锁触发 = 数据保护解除 + lockstate 跳变。iOS 16+ 壁纸 API 需真机验证");
    }
}

%hook SpringBoard
- (void)applicationDidFinishLaunching:(id)application {
    %orig;
    AOWSettingsChanged();
}
%end
