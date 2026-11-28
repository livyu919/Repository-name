#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>

static NSString * const kDomain = @"com.user.autoonlinewallpaper";
static NSString * const kChanged = @"com.user.autoonlinewallpaper.settingschanged";
static NSString * const kTrigger = @"com.user.autoonlinewallpaper.triggernow";

static BOOL gEnabled = YES;
static BOOL gLockEnabled = YES;
static BOOL gHomeEnabled = YES;
static BOOL gBusy = NO;
static NSString *gSource = @"bing";
static NSString *gURL = @"";
static NSString *gAPIKey = @"";
static NSString *gQuery = @"";
static NSString *gLocalPath = @"";

static void AOWPostLog(NSString *message) {
    NSLog(@"[AutoOnlineWallpaper] %@", message);
}

static void AOWLoadSettings(void) {
    NSUserDefaults *d = [[NSUserDefaults alloc] initWithSuiteName:kDomain];
    gEnabled = [d objectForKey:@"enable"] ? [d boolForKey:@"enable"] : YES;
    gLockEnabled = [d objectForKey:@"lockScreen"] ? [d boolForKey:@"lockScreen"] : YES;
    gHomeEnabled = [d objectForKey:@"homeScreen"] ? [d boolForKey:@"homeScreen"] : YES;
    gSource = [d stringForKey:@"source"] ?: @"bing";
    gURL = [d stringForKey:@"url"] ?: @"";
    gAPIKey = [d stringForKey:@"apiKey"] ?: @"";
    gQuery = [d stringForKey:@"query"] ?: @"";
    gLocalPath = [d stringForKey:@"localPath"] ?: @"";
}

static NSURLSession *AOWSession(void) {
    static NSURLSession *session = nil;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
        c.timeoutIntervalForRequest = 20;
        session = [NSURLSession sessionWithConfiguration:c];
    });
    return session;
}

static UIImage *AOWFitToScreen(UIImage *image) {
    if (!image) return nil;
    CGSize target = CGSizeZero;
    @try { target = UIScreen.mainScreen.nativeBounds.size; } @catch (NSException *e) { return image; }
    CGSize src = CGSizeMake(image.size.width * image.scale, image.size.height * image.scale);
    if (target.width <= 0 || target.height <= 0 || src.width <= 0 || src.height <= 0) return image;
    CGFloat k = MAX(target.width / src.width, target.height / src.height);
    CGSize scaled = CGSizeMake(src.width * k, src.height * k);
    @try {
        UIGraphicsImageRendererFormat *format = [[UIGraphicsImageRendererFormat alloc] init];
        format.scale = 1;
        format.opaque = YES;
        UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:target format:format];
        return [renderer imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
            [image drawInRect:CGRectMake((target.width - scaled.width) / 2, (target.height - scaled.height) / 2, scaled.width, scaled.height)];
        }];
    } @catch (NSException *e) { return image; }
}

static void AOWSetWallpaper(UIImage *image) {
    if (!image) return;
    dispatch_async(dispatch_get_main_queue(), ^{
        NSInteger locations = (gLockEnabled ? 1 : 0) | (gHomeEnabled ? 2 : 0);
        if (locations == 0) return;

        @try {
            if (@available(iOS 17.0, *)) {
                const char *frameworks[] = {
                    "/System/Library/PrivateFrameworks/SpringBoardUIServices.framework/SpringBoardUIServices",
                    "/System/Library/PrivateFrameworks/SpringBoardUI.framework/SpringBoardUI"
                };
                for (NSUInteger i = 0; i < 2; i++) {
                    void *handle = dlopen(frameworks[i], RTLD_LAZY | RTLD_LOCAL);
                    if (!handle) continue;
                    void *symbol = dlsym(handle, "SBSUIWallpaperSetImageAsWallpaperForLocations");
                    if (symbol) {
                        ((void (*)(id, NSInteger))symbol)(image, locations);
                        AOWPostLog(@"iOS 17 SBSUI 接口设置成功");
                        return;
                    }
                }
            }
            Class cls = NSClassFromString(@"SBWallpaperController");
            id controller = nil;
            SEL sharedSel = NSSelectorFromString(@"sharedInstance");
            if (cls && [cls respondsToSelector:sharedSel]) {
                controller = ((id (*)(id, SEL))objc_msgSend)(cls, sharedSel);
            }
            if (controller) {
                SEL modern = NSSelectorFromString(@"setWallpaperImage:forLocations:completionHandler:");
                if ([controller respondsToSelector:modern]) {
                    void (^completion)(void) = ^{ AOWPostLog(@"SBWallpaperController 完成"); };
                    ((void (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(controller, modern, image, (NSUInteger)locations, completion);
                }
            }
        } @catch (NSException *exception) {}
    });
}

static void AOWChangeWallpaper(void) {
    if (!gEnabled || gBusy) return;
    gBusy = YES;
    AOWLoadSettings();
    
    void (^done)(UIImage *, NSError *) = ^(UIImage *image, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            gBusy = NO;
            if (!image || error) { AOWPostLog(@"获取图片失败"); return; }
            UIImage *fitted = AOWFitToScreen(image);
            if (fitted) AOWSetWallpaper(fitted);
        });
    };

    if ([gSource isEqualToString:@"bing"]) {
        NSURL *api = [NSURL URLWithString:@"https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=1&mkt=zh-CN"];
        [[AOWSession() dataTaskWithURL:api completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
            if (error) { done(nil, error); return; }
            NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
            NSString *path = root[@"images"][0][@"url"];
            NSString *full = [path hasPrefix:@"http"] ? path : [@"https://www.bing.com" stringByAppendingString:path];
            [[AOWSession() dataTaskWithURL:[NSURL URLWithString:full] completionHandler:^(NSData *d, NSURLResponse *r, NSError *e) {
                done(d ? [UIImage imageWithData:d] : nil, e);
            }] resume];
        }] resume];
    } else if ([gSource isEqualToString:@"local"]) {
        UIImage *img = gLocalPath.length ? [UIImage imageWithContentsOfFile:gLocalPath] : nil;
        done(img, img ? nil : [NSError errorWithDomain:@"AOW" code:1 userInfo:nil]);
    } else {
        done(nil, nil);
    }
}

static void AOWDarwinCallback(CFNotificationCenterRef center, void *observer, CFStringRef name, const void *object, CFDictionaryRef userInfo) {
    NSString *n = (__bridge NSString *)name;
    dispatch_async(dispatch_get_main_queue(), ^{
        if ([n isEqualToString:kChanged]) {
            AOWLoadSettings();
        } else if ([n isEqualToString:kTrigger]) {
            AOWChangeWallpaper();
        }
    });
}

// 终极安全启动：延迟 8 秒加载，不挂载任何 notify 或 系统通知，只留最基础的 Darwin 设置通知
%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(8.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            AOWLoadSettings();
            AOWPostLog(@"Tweak 安全加载完成");
        });

        CFNotificationCenterRef center = CFNotificationCenterGetDarwinNotifyCenter();
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback, (__bridge CFStringRef)kChanged, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
        CFNotificationCenterAddObserver(center, NULL, AOWDarwinCallback, (__bridge CFStringRef)kTrigger, NULL, CFNotificationSuspensionBehaviorDeliverImmediately);
    }
}
