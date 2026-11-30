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
        AOWFetch(prefs, ^(UIImage *image) {
            dispatch_async(dispatch_get_main_queue(), ^{
                if (!image) _exit(3);
                alarm(20);
                _exit(AOWApply(image, mask & 1, mask & 2) ? 0 : 4);
            });
        });
    }
    dispatch_main();
}
