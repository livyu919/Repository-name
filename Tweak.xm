#import <UIKit/UIKit.h>
#import <notify.h>
#import <os/log.h>
#import "JobSettings.h"

// All state belongs to the main queue. The initial sample only establishes a baseline.
static BOOL known, locked;
static NSUInteger generation;
static NSTimeInterval lastOpen = -DBL_MAX;

static NSInteger seconds(NSDictionary *prefs, NSString *key, NSInteger fallback, NSInteger low, NSInteger high) {
    id value = prefs[key];
    return [value respondsToSelector:@selector(integerValue)] ? MIN(high, MAX(low, [value integerValue])) : fallback;
}

static BOOL unlockEnabled(NSDictionary *prefs) {
    for (NSString *key in @[@"enable", @"unlockEnable"]) {
        id value = prefs[key];
        if (value && (![value respondsToSelector:@selector(boolValue)] || ![value boolValue])) return NO;
    }
    return YES;
}

static void lockChanged(int token) {
    uint64_t state;
    if (notify_get_state(token, &state) != NOTIFY_STATUS_OK) return;
    BOOL previouslyLocked = known && locked;
    if (known && locked == (state != 0)) return;
    known = YES;
    locked = state != 0;
    NSUInteger ticket = ++generation;
    if (!previouslyLocked || locked) return;
    NSDictionary *prefs = AOWJobSettings();
    if (!unlockEnabled(prefs)) return;
    NSInteger delay = seconds(prefs, @"unlockDelay", 2, 0, 30);
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, delay * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        uint64_t current;
        if (ticket != generation || notify_get_state(token, &current) != NOTIFY_STATUS_OK || current) return;
        NSDictionary *latest = AOWJobSettings();
        NSString *name = latest[@"shortcutName"];
        if (!unlockEnabled(latest) || ![name isKindOfClass:NSString.class] || ![name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
        NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
        if (now - lastOpen < seconds(latest, @"unlockCooldown", 5, 3, 120)) return;
        NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
        if (!encoded) return;
        NSURL *url = [NSURL URLWithString:[@"shortcuts://run-shortcut?name=" stringByAppendingString:encoded]];
        if (!url) return;
        lastOpen = now;
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted) {
            os_log(OS_LOG_DEFAULT, "AOW unlock run-shortcut URL accepted=%{public}d", accepted);
        }];
    });
}

__attribute__((constructor)) static void registerUnlock(void) {
    os_log(os_log_create(APELIN_PACKAGE_ID, "unlock"), "ApelinLoaded %{public}s", APELIN_BUILD_ID);
    dispatch_async(dispatch_get_main_queue(), ^{
        int token;
        if (notify_register_dispatch("com.user.autoonlinewallpaper.triggernow", &token, dispatch_get_main_queue(), ^(int t) {
            NSDictionary *prefs = AOWJobSettings();
            NSString *name = prefs[@"shortcutName"];
            if (!unlockEnabled(prefs) || ![name isKindOfClass:NSString.class] || ![name stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].length) return;
            NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
            NSURL *url = encoded ? [NSURL URLWithString:[@"shortcuts://run-shortcut?name=" stringByAppendingString:encoded]] : nil;
            if (!url) return;
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted) {
                os_log(os_log_create(APELIN_PACKAGE_ID, "unlock"), "Manual shortcut URL accepted=%{public}d", accepted);
            }];
        }) != NOTIFY_STATUS_OK) return;
        if (notify_register_dispatch("com.apple.springboard.lockstate", &token, dispatch_get_main_queue(), ^(int t){ lockChanged(t); }) == NOTIFY_STATUS_OK) lockChanged(token);
    });
}
