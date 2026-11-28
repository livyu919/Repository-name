#import <UIKit/UIKit.h>
#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>

static NSString * const kDomain = @"com.user.autoonlinewallpaper";
static BOOL gBusy = NO;

static void AOWPostLog(NSString *message) {
    NSLog(@"[AutoOnlineWallpaper] %@", message);
}

static void AOWSetWallpaper(UIImage *image) {
    if (!image) return;
    dispatch_async(dispatch_get_main_queue(), ^{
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
                        ((void (*)(id, NSInteger))symbol)(image, 3);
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
                    ((void (*)(id, SEL, id, NSUInteger, id))objc_msgSend)(controller, modern, image, (NSUInteger)3, completion);
                }
            }
        } @catch (NSException *exception) {}
    });
}

static void AOWTestDownload(void) {
    AOWPostLog(@"15秒倒计时结束，开始测试下载 Bing 壁纸...");
    NSURL *api = [NSURL URLWithString:@"https://www.bing.com/HPImageArchive.aspx?format=js&idx=0&n=1&mkt=zh-CN"];
    NSURLSessionConfiguration *c = [NSURLSessionConfiguration ephemeralSessionConfiguration];
    c.timeoutIntervalForRequest = 20;
    NSURLSession *session = [NSURLSession sessionWithConfiguration:c];
    
    [[session dataTaskWithURL:api completionHandler:^(NSData *data, NSURLResponse *response, NSError *error) {
        if (error || !data) { AOWPostLog(@"获取 Bing 接口失败"); return; }
        NSDictionary *root = [NSJSONSerialization JSONObjectWithData:data options:0 error:nil];
        NSString *path = root[@"images"][0][@"url"];
        if (!path) { AOWPostLog(@"解析 Bing 接口失败"); return; }
        
        NSString *full = [path hasPrefix:@"http"] ? path : [@"https://www.bing.com" stringByAppendingString:path];
        AOWPostLog([NSString stringWithFormat:@"准备下载图片: %@", full]);
        
        [[session dataTaskWithURL:[NSURL URLWithString:full] completionHandler:^(NSData *imgData, NSURLResponse *imgResponse, NSError *imgError) {
            if (imgError || !imgData) { AOWPostLog(@"下载图片失败"); return; }
            UIImage *image = [UIImage imageWithData:imgData];
            if (image) {
                AOWPostLog(@"图片下载成功，开始替换壁纸！");
                AOWSetWallpaper(image);
            }
        }] resume];
    }] resume];
}

// 延迟 15 秒执行，保证 SpringBoard 完全启动完毕
%ctor {
    @autoreleasepool {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(15.0 * NSEC_PER_SEC)), dispatch_get_main_queue(), ^{
            if (!gBusy) {
                gBusy = YES;
                AOWTestDownload();
            }
        });
    }
}
