#import "JobTrace.h"
#import "AOWSource.h"
#import "AOWApply.h"
#import <unistd.h>
// The SDK exports this libSystem API without shipping its XPC header.
typedef struct _xpc_object_s *AOWEvent;
extern void xpc_set_event_stream_handler(const char *, dispatch_queue_t, void (^)(AOWEvent));

static void inspectLibrary(void) {
    alarm(15);
    xpc_set_event_stream_handler("com.apple.notifyd.matching", dispatch_get_main_queue(), ^(AOWEvent event) {
        @autoreleasepool {
            CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
            CFPreferencesAppSynchronize(domain);
            id paths = CFBridgingRelease(CFPreferencesCopyAppValue(CFSTR("libraryPaths"), domain));
            if (![paths isKindOfClass:NSArray.class] || ![paths count]) _exit(5);
            _exit(AOWLocalImage([paths firstObject]) ? 0 : 6);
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
