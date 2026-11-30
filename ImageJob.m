#import "JobTrace.h"
#import "AOWSource.h"
#import "AOWApply.h"
#import <unistd.h>

int main(int argc, char **argv) {
    @autoreleasepool {
        if (argc != 2) return 2;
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
