#import "JobTrace.h"
#import "JobSettings.h"
#import "ShortcutBridge.h"
#import <mach-o/dyld.h>
#import <spawn.h>
#import <sys/wait.h>
#import <signal.h>
#import <crt_externs.h>
#import <notify.h>
#import <unistd.h>
#import <os/log.h>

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

static unsigned lastSubmission;
static uint64_t requestID;
static BOOL acknowledged;
static int requestToken;
static void receiveReply(int token) {
    uint64_t state = 0;
    if (notify_get_state(token, &state) != NOTIFY_STATUS_OK || (state >> 3) != requestID) return;
    unsigned result = state & 7;
    if (result < AOWBridgeAccepted || result > AOWBridgeRejected) return;
    acknowledged = YES;
    lastSubmission = result;
    if (result != AOWBridgeAccepted) busy = NO;
    os_log(logger, "Shortcut bridge result=%u request=%llu", result, requestID);
    AOWRecord(@"submission", [NSString stringWithFormat:@"bridge result %u", result]);
}

static void changeWallpaper(BOOL fromUnlock) {
    if (busy || !enabled(@"enable")) return;
    NSTimeInterval now = NSProcessInfo.processInfo.systemUptime;
    if (fromUnlock && (locked || !enabled(@"unlockEnable") || now - lastStart < seconds(@"unlockCooldown", 5, 3, 120))) return;
    NSString *name = settings[@"shortcutName"];
    if ([name isKindOfClass:NSString.class] && name.length) {
        if (!lockKnown || locked || now - lastStart < 3) return;
        NSString *path = AOWBridgePath();
        uint64_t nextID = ((uint64_t)arc4random() << 24) | (arc4random() & 0xffffff);
        NSDictionary *request = @{@"id": @(nextID), @"name": name, @"uptime": @(now)};
        if (!path || ![request writeToFile:path atomically:YES]) {
            AOWRecord(@"submission", @"bridge request write failed");
            return;
        }
        requestID = nextID;
        lastStart = now;
        busy = YES;
        acknowledged = NO;
        lastSubmission = 0;
        notify_set_state(requestToken, requestID);
        uint32_t status = notify_post(AOW_RUN_NOTIFICATION);
        os_log(logger, "Shortcut bridge posted=%u request=%llu", status, requestID);
        if (status != NOTIFY_STATUS_OK) { busy = NO; return; }
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 6 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
            if (requestID == nextID && !acknowledged) {
                busy = NO;
                AOWRecord(@"submission", @"bridge acknowledgement absent; no retry");
                os_log_error(logger, "Bridge acknowledgement absent; no retry");
            }
        });
        return;
    }
}

static void reloadSettings(void) {
    generation++;
    settings = AOWJobSettings() ?: @{};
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
    if (!lockKnown || locked != (state != 0)) { generation++; }
    locked = state != 0;
    lockKnown = YES;
    if (!unlocked || !enabled(@"enable") || !enabled(@"unlockEnable")) return;
    AOWRecord(@"unlock", settings[@"shortcutName"] ? @"received, shortcut configured" : @"received, missing shortcut name");
    NSUInteger ticket = generation;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, seconds(@"unlockDelay", 2, 0, 30) * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (generation == ticket) changeWallpaper(YES);
    });
}

// Register the reply listener before posting so a fast response is not lost.
static int pingWorker(void) {
    int replyToken;
    if (notify_register_check(AOW_DOMAIN ".pong", &replyToken) != NOTIFY_STATUS_OK) return 2;
    int changed = 0;
    notify_check(replyToken, &changed);
    if (notify_post(AOW_DOMAIN ".ping") != NOTIFY_STATUS_OK) return 3;
    for (int i = 0; i < 50; ++i) {
        usleep(100000);
        if (notify_check(replyToken, &changed) == NOTIFY_STATUS_OK && changed) {
            uint64_t flags = 0;
            if (notify_get_state(replyToken, &flags) == NOTIFY_STATUS_OK) printf("worker flags=%llu\n", (unsigned long long)flags);
            return 0;
        }
    }
    return 4;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--ping")) return pingWorker();
    @autoreleasepool {
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        if (v.majorVersion != 17 || v.minorVersion > 3 || (v.minorVersion == 3 && v.patchVersion > 1)) return 0;
        logger = os_log_create(AOW_DOMAIN, "wallpaper");
        os_log(logger, "ApelinLoaded %{public}s", APELIN_BUILD_ID);
        dispatch_async(dispatch_get_main_queue(), ^{
            int token;
            int pong;
            if (notify_register_check(AOW_RUN_NOTIFICATION, &requestToken) != NOTIFY_STATUS_OK) return;
            notify_register_dispatch(AOW_REPLY_NOTIFICATION, &token, dispatch_get_main_queue(), ^(int t){ receiveReply(t); });
            if (notify_register_check(AOW_DOMAIN ".pong", &pong) == NOTIFY_STATUS_OK) {
                notify_register_dispatch(AOW_DOMAIN ".ping", &token, dispatch_get_main_queue(), ^(int t){
                    uint64_t flags = ((uint64_t)lastSubmission << 8) | 32 | (lockKnown ? 1 : 0) | (locked ? 2 : 0) | ([settings[@"shortcutName"] length] ? 4 : 0) | (busy ? 8 : 0) | (enabled(@"enable") ? 16 : 0);
                    notify_set_state(pong, flags);
                    notify_post(AOW_DOMAIN ".pong");
                });
            }
            reloadSettings();
            if (notify_register_dispatch("com.apple.springboard.lockstate", &token, dispatch_get_main_queue(), ^(int t){ readLockState(t); }) == NOTIFY_STATUS_OK) readLockState(token);
            else os_log_error(logger, "Could not subscribe to lockstate");
            uint32_t status = notify_register_dispatch(AOW_DOMAIN ".triggernow", &token, dispatch_get_main_queue(), ^(int t){
                AOWRecord(@"manual", [NSString stringWithFormat:@"received busy=%d enabled=%d lock=%d home=%d", busy, enabled(@"enable"), enabled(@"lockScreen"), enabled(@"homeScreen")]);
                changeWallpaper(NO);
            });
            AOWRecord(@"listener", [NSString stringWithFormat:@"registration %u", status]);
            notify_register_dispatch(AOW_DOMAIN ".settingschanged", &token, dispatch_get_main_queue(), ^(int t){ reloadSettings(); });
        });
    }
    CFRunLoopRun();
    return 0;
}
