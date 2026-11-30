#import <UIKit/UIKit.h>
#import <notify.h>
#import <unistd.h>
#import <os/log.h>
#import "AOWSource.h"
#import "AOWApply.h"

#ifndef APELIN_BUILD_ID
#define APELIN_BUILD_ID "standalone"
#endif
#define AOW_DOMAIN "com.user.autoonlinewallpaper"
// All scheduling state is confined to the main queue.
static os_log_t logger;
static NSDictionary *settings;
static dispatch_source_t intervalTimer;
static BOOL busy, locked, lockKnown;
static NSUInteger generation;
static NSTimeInterval lastStart = -1000;

static BOOL enabled(NSString *key) {
    id value = settings[key];
    return !value || ([value respondsToSelector:@selector(boolValue)] && [value boolValue]);
}

static NSInteger seconds(NSString *key, NSInteger fallback, NSInteger min, NSInteger max) {
    id value = settings[key];
    NSInteger number = [value respondsToSelector:@selector(integerValue)] ? [value integerValue] : fallback;
    return MIN(max, MAX(min, number));
}

static void changeWallpaper(BOOL fromUnlock) {
    if (busy || !enabled(@"enable") || (!enabled(@"lockScreen") && !enabled(@"homeScreen"))) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (fromUnlock && (locked || !enabled(@"unlockEnable") || now - lastStart < seconds(@"unlockCooldown", 5, 3, 120))) return;
    busy = YES;
    lastStart = now;
    NSUInteger ticket = generation;
    os_log(logger, "Fetching wallpaper (unlock=%d)", fromUnlock);
    AOWFetch(settings, ^(UIImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            busy = NO;
            if (ticket != generation || !enabled(@"enable")) return;
            if (!image) { os_log_error(logger, "Wallpaper download or decode failed"); return; }
            // Bound a stalled private API call to this worker's lifetime.
            alarm(20);
            BOOL submitted = AOWApply(image, enabled(@"lockScreen"), enabled(@"homeScreen"));
            alarm(0);
            if (submitted) os_log(logger, "Wallpaper request submitted");
            else os_log_error(logger, "Wallpaper interface unavailable or request failed");
        });
    });
}

static void reloadSettings(void) {
    generation++;
    CFPreferencesAppSynchronize(CFSTR(AOW_DOMAIN));
    settings = CFBridgingRelease(CFPreferencesCopyMultiple(NULL, CFSTR(AOW_DOMAIN), kCFPreferencesCurrentUser, kCFPreferencesAnyHost)) ?: @{};
    if (intervalTimer) { dispatch_source_cancel(intervalTimer); intervalTimer = nil; }
    NSInteger interval = seconds(@"interval", 0, 0, INT32_MAX);
    if (enabled(@"enable") && interval >= 60) {
        intervalTimer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, dispatch_get_main_queue());
        uint64_t ns = (uint64_t)interval * NSEC_PER_SEC;
        dispatch_source_set_timer(intervalTimer, dispatch_time(DISPATCH_TIME_NOW, ns), ns, NSEC_PER_SEC);
        dispatch_source_set_event_handler(intervalTimer, ^{ changeWallpaper(NO); });
        dispatch_resume(intervalTimer);
    }
}

static void readLockState(int token) {
    uint64_t state;
    if (notify_get_state(token, &state) != NOTIFY_STATUS_OK) return;
    BOOL unlocked = lockKnown && locked && !state;
    if (!lockKnown || locked != (state != 0)) generation++;
    locked = state != 0;
    lockKnown = YES;
    if (!unlocked || !enabled(@"enable") || !enabled(@"unlockEnable")) return;
    NSUInteger ticket = generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds(@"unlockDelay", 2, 0, 30) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == ticket) changeWallpaper(YES);
    });
}

int main(void) {
    @autoreleasepool {
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        if (v.majorVersion != 17 || v.minorVersion > 3 || (v.minorVersion == 3 && v.patchVersion > 1)) return 0;
        logger = os_log_create(AOW_DOMAIN, "wallpaper");
        os_log(logger, "ApelinLoaded %{public}s", APELIN_BUILD_ID);
        dispatch_async(dispatch_get_main_queue(), ^{
            reloadSettings();
            int token;
            if (notify_register_dispatch("com.apple.springboard.lockstate", &token, dispatch_get_main_queue(), ^(int t){ readLockState(t); }) == NOTIFY_STATUS_OK) readLockState(token);
            else os_log_error(logger, "Could not subscribe to lockstate");
            notify_register_dispatch(AOW_DOMAIN ".triggernow", &token, dispatch_get_main_queue(), ^(int t){ changeWallpaper(NO); });
            notify_register_dispatch(AOW_DOMAIN ".settingschanged", &token, dispatch_get_main_queue(), ^(int t){ reloadSettings(); });
        });
    }
    CFRunLoopRun();
    return 0;
}
