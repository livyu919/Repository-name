#import "JobTrace.h"
#import "JobSettings.h"
#import <mach-o/dyld.h>
#import <spawn.h>
#import <sys/wait.h>
#import <signal.h>
#import <crt_externs.h>
#import <notify.h>
#import <unistd.h>
#import <os/log.h>
#define AOW_REQUEST "com.user.autoonlinewallpaper.apply-request"
static int requestToken = -1;
static void cancelImageJob(void) {
    if (requestToken >= 0) notify_set_state(requestToken, 0);
}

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
    NSString *name = settings[@"shortcutName"];
    if ([name isKindOfClass:NSString.class] && name.length) {
        if (!lockKnown || locked || now - lastStart < 3) return;
        NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
        NSString *url = [@"shortcuts://run-shortcut?name=" stringByAppendingString:encoded];
        NSString *tool = AOWInstalledPath(@"usr/bin/uiopen");
        if (!tool || access(tool.fileSystemRepresentation, X_OK)) { AOWRecord(@"shortcut", @"uiopen unavailable"); return; }
        char *args[] = { "uiopen", (char *)url.UTF8String, NULL };
        pid_t pid;
        int err = posix_spawn(&pid, tool.fileSystemRepresentation, NULL, NULL, args, *_NSGetEnviron());
        if (err) { AOWRecord(@"shortcut", [NSString stringWithFormat:@"launch error %d", err]); return; }
        lastStart = now;
        busy = YES;
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            int status = 0; pid_t result;
            do { result = waitpid(pid, &status, 0); } while (result < 0 && errno == EINTR);
            dispatch_async(dispatch_get_main_queue(), ^{ busy = NO; AOWRecord(@"shortcut", result > 0 && WIFEXITED(status) && !WEXITSTATUS(status) ? @"URL submitted" : @"URL launch failed"); });
        });
        return;
    }
    if (requestToken < 0 && notify_register_check(AOW_REQUEST, &requestToken) != NOTIFY_STATUS_OK) return;
    uint64_t mask = enabled(@"lockScreen") + 2 * enabled(@"homeScreen");
    uint64_t request = ((uint64_t)(now * 1000000) << 2) | mask;
    if (notify_set_state(requestToken, request) || notify_post(AOW_REQUEST)) { cancelImageJob(); return; }
    lastStart = now;
    os_log(logger, "Posted image request unlock=%d", fromUnlock);
}

static void reloadSettings(void) {
    cancelImageJob();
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
    if (!lockKnown || locked != (state != 0)) { generation++; cancelImageJob(); }
    locked = state != 0;
    lockKnown = YES;
    if (!unlocked || !enabled(@"enable") || !enabled(@"unlockEnable")) return;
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
        if (notify_check(replyToken, &changed) == NOTIFY_STATUS_OK && changed) return 0;
    }
    return 4;
}

int main(int argc, char **argv) {
    if (argc == 2 && !strcmp(argv[1], "--connection-check")) {
        int token;
        if (notify_register_check(AOW_DOMAIN ".connection-result", &token)) return 2;
        if (notify_set_state(token, 0) || notify_post(AOW_DOMAIN ".active-check")) return 3;
        for (int i = 0; i < 100; ++i) {
            uint64_t state = 0;
            if (!notify_get_state(token, &state) && state) {
                printf("domain-index=%u code=%d\n", (unsigned)(state >> 32), (int32_t)state);
                return 0;
            }
            usleep(100000);
        }
        return 4;
    }
    if (argc == 2 && !strcmp(argv[1], "--active-check")) return notify_post(AOW_DOMAIN ".active-check");
    if (argc == 2 && !strcmp(argv[1], "--source-check")) return notify_post(AOW_DOMAIN ".source-check");
    if (argc == 2 && !strcmp(argv[1], "--read-library")) return notify_post(AOW_DOMAIN ".read-library");
    if (argc == 2 && !strcmp(argv[1], "--ping")) return pingWorker();
    @autoreleasepool {
        NSOperatingSystemVersion v = NSProcessInfo.processInfo.operatingSystemVersion;
        if (v.majorVersion != 17 || v.minorVersion > 3 || (v.minorVersion == 3 && v.patchVersion > 1)) return 0;
        logger = os_log_create(AOW_DOMAIN, "wallpaper");
        os_log(logger, "ApelinLoaded %{public}s", APELIN_BUILD_ID);
        dispatch_async(dispatch_get_main_queue(), ^{
            int token;
            notify_register_dispatch(AOW_DOMAIN ".ping", &token, dispatch_get_main_queue(), ^(int t){ notify_post(AOW_DOMAIN ".pong"); });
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
