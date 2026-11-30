#import "JobTrace.h"
#import "AOWSource.h"
#import "AOWApply.h"
#import <unistd.h>
// The SDK exports this libSystem API without shipping its XPC header.
typedef struct _xpc_object_s *AOWEvent;
extern void xpc_set_event_stream_handler(const char *, dispatch_queue_t, void (^)(AOWEvent));

#import "ImageProbe.h"
static CFDataRef inspectPreview(CFMessagePortRef port, SInt32 message, CFDataRef data, void *info) {
    @autoreleasepool {
        uint8_t result = AOWImageInvalid;
        if ((message == 1 || message == 2) && data && CFDataGetLength(data) <= AOWProbeLimit) {
            CGImageSourceRef source = CGImageSourceCreateWithData(data, NULL);
            if (source) {
                NSDictionary *opts = @{(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@256, (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (__bridge id)kCGImageSourceShouldCacheImmediately:@YES};
                CGImageRef img = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)opts);
                if (img) {
                    result = message == 1 ? AOWSubmitted : AOWApplyDetailed([UIImage imageWithCGImage:img], NO, YES);
                    CGImageRelease(img);
                }
                CFRelease(source);
            }
        }
        return CFDataCreate(NULL, &result, 1);
    }
}
static void inspectLibrary(void) {
    CFMessagePortRef port = CFMessagePortCreateLocal(NULL, AOWProbePort, inspectPreview, NULL, NULL);
    if (port) CFMessagePortSetDispatchQueue(port, dispatch_get_main_queue());
    alarm(15);
    xpc_set_event_stream_handler("com.apple.notifyd.matching", dispatch_get_main_queue(), ^(AOWEvent event) {
        @autoreleasepool {
            NSString *library = @"/var/mobile/Library/AutoOnlineWallpaper/Library";
            NSError *error = nil;
            NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:library error:&error];
            if (!names) {
                NSError *cause = error;
                while (cause && ![cause.domain isEqual:NSPOSIXErrorDomain]) {
                    cause = cause.userInfo[NSUnderlyingErrorKey];
                }
                NSInteger code = cause.code;
                _exit(code > 0 && code < 128 ? 64 + (int)code : 7);
            }
            for (NSString *name in names) {
                if (AOWLocalImage([library stringByAppendingPathComponent:name])) _exit(0);
            }
            _exit(names.count ? 6 : 5);
        }
    });
    dispatch_main();
}

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
        if (!strcmp(argv[1], "--read-library")) inspectLibrary();
        int mask = atoi(argv[1]);
        if (mask < 1 || mask > 3) return 2;
        alarm(100);
        CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
        CFPreferencesAppSynchronize(domain);
        NSDictionary *prefs = CFBridgingRelease(CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
        AOWRecord(@"image", @"fetching");
        AOWFetch(prefs, ^(UIImage *image) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!image) { AOWRecord(@"image", @"fetch/decode failed"); _exit(3); }
                AOWRecord(@"image", @"decoded; calling setter");
                alarm(20);
                BOOL submitted = AOWApply(image, mask & 1, mask & 2);
                AOWRecord(@"image", submitted ? @"setter returned true" : @"setter returned false");
                _exit(submitted ? 0 : 4);
            });
        });
    }
    dispatch_main();
}
