#import "JobTrace.h"
#import <mach-o/dyld.h>
#import <spawn.h>
#import <sys/wait.h>
#import <signal.h>
#import <crt_externs.h>
#import <notify.h>
#import <unistd.h>
#import <os/log.h>
static pid_t jobPID;
static dispatch_source_t jobMonitor;
static void cancelImageJob(void) {
    if (jobPID > 0) kill(jobPID, SIGTERM);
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
    char executable[PATH_MAX];
    uint32_t size = sizeof(executable);
    if (_NSGetExecutablePath(executable, &size)) return;
    NSString *directory = @(executable).stringByDeletingLastPathComponent;
    const char *path = [directory stringByAppendingPathComponent:@"aow-image-job"].fileSystemRepresentation;
    char mask[] = { '0' + enabled(@"lockScreen") + 2 * enabled(@"homeScreen"), 0 };
    char *args[] = { (char *)path, mask, NULL };
    pid_t child;
    int error = posix_spawn(&child, path, NULL, NULL, args, *_NSGetEnviron());
    AOWRecord(@"spawn", error ? [NSString stringWithFormat:@"errno %d", error] : [NSString stringWithFormat:@"child %d", child]);
    if (error) { os_log_error(logger, "Image job spawn failed: %d", error); return; }
    busy = YES;
    jobPID = child;
    lastStart = now;
    os_log(logger, "Image job started pid=%d unlock=%d", child, fromUnlock);
    jobMonitor = dispatch_source_create(DISPATCH_SOURCE_TYPE_PROC, child, DISPATCH_PROC_EXIT, dispatch_get_main_queue());
    dispatch_source_set_event_handler(jobMonitor, ^{
        int status = 0;
        while (waitpid(child, &status, 0) < 0 && errno == EINTR) {}
        dispatch_source_cancel(jobMonitor);
        jobMonitor = nil;
        jobPID = 0;
        busy = NO;
        AOWRecord(@"exit", [NSString stringWithFormat:@"child %d status %d", child, status]);
        os_log(logger, "Image job finished status=%{public}d", status);
    });
    dispatch_resume(jobMonitor);
}

static void reloadSettings(void) {
    cancelImageJob();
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
