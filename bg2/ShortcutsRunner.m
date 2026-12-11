#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import <notify.h>
#import <os/log.h>
#import "ShortcutBridge.h"
#include <string.h>
#include <stdlib.h>

static id client;
static id observer;
static int replyToken;
static uint64_t activeID, consumedID;
static os_log_t logHandle;
// Main queue only; expiry ends the assertion, never the runner or its busy state.
static UIBackgroundTaskIdentifier backgroundTask;
static NSTimeInterval requestStarted;
static void endBackgroundTime(NSString *reason) {
    if (backgroundTask == UIBackgroundTaskInvalid) return;
    UIBackgroundTaskIdentifier task = backgroundTask;
    backgroundTask = UIBackgroundTaskInvalid;
    os_log(logHandle, "Background time ended reason=%{public}@ request=%llu elapsed=%.3f state=%ld",
           reason, activeID, NSProcessInfo.processInfo.systemUptime - requestStarted,
           (long)UIApplication.sharedApplication.applicationState);
    [UIApplication.sharedApplication endBackgroundTask:task];
}
static void beginBackgroundTime(void) {
    requestStarted = NSProcessInfo.processInfo.systemUptime;
    backgroundTask = [UIApplication.sharedApplication beginBackgroundTaskWithName:@"AOWShortcutCompletion" expirationHandler:^{
        endBackgroundTime(@"expired");
    }];
    os_log(logHandle, "Background time requested granted=%d request=%llu state=%ld",
           backgroundTask != UIBackgroundTaskInvalid, activeID,
           (long)UIApplication.sharedApplication.applicationState);
}

static BOOL typeMatches(const char *type, char expected) {
    if (!type) return NO;
    while (*type && strchr("rnNoORV", *type)) type++;
    return expected == '@' ? type[0] == '@' && type[1] != '?' : type[0] == expected && !type[1];
}
static BOOL methodMatches(Class cls, SEL sel, const char *types) {
    Method m = cls ? class_getInstanceMethod(cls, sel) : NULL;
    size_t n = strlen(types);
    if (!m || method_getNumberOfArguments(m) != n + 1) return NO;
    char *t = method_copyReturnType(m);
    BOOL ok = typeMatches(t, types[0]); free(t);
    for (unsigned i = 0; ok && i < n + 1; i++) {
        t = method_copyArgumentType(m, i);
        ok = typeMatches(t, i == 0 ? '@' : i == 1 ? ':' : types[i-1]); free(t);
    }
    return ok;
}
static struct objc_method_description protocolMethod(Protocol *p, SEL s) {
    struct objc_method_description d = {0};
    if (!p) return d;
    d = protocol_getMethodDescription(p, s, YES, YES);
    if (!d.types) d = protocol_getMethodDescription(p, s, NO, YES);
    if (d.types) return d;
    unsigned n = 0;
    Protocol *__unsafe_unretained *parents = protocol_copyProtocolList(p, &n);
    for (unsigned i = 0; i < n && !d.types; i++) d = protocolMethod(parents[i], s);
    free(parents); return d;
}
static void reply(uint64_t identifier, unsigned result) {
    notify_set_state(replyToken, (identifier << 3) | result);
    notify_post(AOW_REPLY_NOTIFICATION);
    os_log(logHandle, "Bridge result=%u request=%llu", result, identifier);
}
static void finish(id sender, NSError *error, BOOL cancelled) {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!client || sender != client) return;
        os_log(logHandle, "Runner terminal request=%llu elapsed=%.3f cancelled=%d error=%d state=%ld",
               activeID, NSProcessInfo.processInfo.systemUptime - requestStarted, cancelled, error != nil,
               (long)UIApplication.sharedApplication.applicationState);
        reply(activeID, error || cancelled ? AOWBridgeFailed : AOWBridgeFinished);
        endBackgroundTime(@"completed");
        client = nil; observer = nil; activeID = 0;
    });
}
@interface AOWShortcutObserver : NSObject
@end
@implementation AOWShortcutObserver
- (void)workflowRunnerClient:(id)sender didStartRunningWorkflowWithProgress:(id)progress {
    os_log(logHandle, "Runner reported start");
}
- (void)workflowRunnerClient:(id)sender didFinishRunningWorkflowWithError:(NSError *)error cancelled:(BOOL)cancelled { finish(sender, error, cancelled); }
- (void)workflowRunnerClient:(id)sender didFinishRunningWorkflowWithOutput:(id)output error:(NSError *)error cancelled:(BOOL)cancelled { finish(sender, error, cancelled); }
- (void)workflowRunnerClient:(id)sender didFinishRunningWorkflowWithAllResults:(id)results error:(NSError *)error cancelled:(BOOL)cancelled { finish(sender, error, cancelled); }
@end
static BOOL delegateValid(void) {
    Protocol *p = objc_getProtocol("WFWorkflowRunnerClientDelegate");
    const char *names[] = {
        "workflowRunnerClient:didStartRunningWorkflowWithProgress:",
        "workflowRunnerClient:didFinishRunningWorkflowWithError:cancelled:",
        "workflowRunnerClient:didFinishRunningWorkflowWithOutput:error:cancelled:",
        "workflowRunnerClient:didFinishRunningWorkflowWithAllResults:error:cancelled:"
    };
    for (unsigned i = 0; i < 4; i++) {
        SEL s = sel_registerName(names[i]);
        struct objc_method_description d = protocolMethod(p, s);
        if (!d.types) return NO;
        NSMethodSignature *a = [NSMethodSignature signatureWithObjCTypes:d.types];
        NSMethodSignature *b = [AOWShortcutObserver instanceMethodSignatureForSelector:s];
        if (!a || !b || a.numberOfArguments != b.numberOfArguments || !typeMatches(a.methodReturnType, b.methodReturnType[0])) return NO;
        for (NSUInteger j = 0; j < a.numberOfArguments; j++)
            if (!typeMatches([a getArgumentTypeAtIndex:j], [b getArgumentTypeAtIndex:j][0])) return NO;
    }
    return YES;
}
static id prepare(NSString *name) {
    Class db = NSClassFromString(@"WFDatabase");
    SEL getDB = NSSelectorFromString(@"defaultDatabase");
    SEL lookup = NSSelectorFromString(@"uniqueVisibleReferenceForWorkflowName:");
    if (!methodMatches(object_getClass(db), getDB, "@")) return nil;
    id database = ((id(*)(id,SEL))objc_msgSend)(db, getDB);
    if (!methodMatches(object_getClass(database), lookup, "@@") || !((id(*)(id,SEL,id))objc_msgSend)(database, lookup, name)) return nil;
    Class req = NSClassFromString(@"WFWorkflowRunRequest");
    Class desc = NSClassFromString(@"WFWorkflowDatabaseRunDescriptor");
    Class content = NSClassFromString(@"WFContentCollection");
    Class runner = NSClassFromString(@"WFWorkflowRunnerClient");
    SEL mode = NSSelectorFromString(@"presentationMode");
    SEL initReq = NSSelectorFromString(@"initWithInput:presentationMode:");
    SEL initDesc = NSSelectorFromString(@"initWithName:");
    SEL initRunner = NSSelectorFromString(@"initWithDescriptor:runRequest:");
    SEL sourceSel = NSSelectorFromString(@"setRunSource:");
    NSString *__unsafe_unretained *source = (NSString *__unsafe_unretained *)dlsym(RTLD_DEFAULT, "WFWorkflowRunSourceCommandLine");
    if (!req || !desc || !content || !runner || !source || !*source ||
        !methodMatches(object_getClass(req), @selector(new), "@") ||
        !methodMatches(req, mode, "Q") || !methodMatches(req, initReq, "@@Q") ||
        !methodMatches(req, sourceSel, "v@") || !methodMatches(desc, initDesc, "@@") ||
        !methodMatches(runner, initRunner, "@@@") ||
        !methodMatches(runner, NSSelectorFromString(@"setDelegate:"), "v@") ||
        !methodMatches(runner, NSSelectorFromString(@"start"), "v") || !delegateValid()) return nil;
    id defaults = [req new], input = [content new];
    if (!defaults || !input) return nil;
    NSUInteger presentation = ((NSUInteger(*)(id,SEL))objc_msgSend)(defaults, mode);
    id descriptor = ((id(*)(id,SEL,id))objc_msgSend)([desc alloc], initDesc, name);
    id request = ((id(*)(id,SEL,id,NSUInteger))objc_msgSend)([req alloc], initReq, input, presentation);
    if (!descriptor || !request) return nil;
    ((void(*)(id,SEL,id))objc_msgSend)(request, sourceSel, *source);
    return ((id(*)(id,SEL,id,id))objc_msgSend)([runner alloc], initRunner, descriptor, request);
}
static void receive(int token) {
    uint64_t identifier = 0;
    if (notify_get_state(token, &identifier) != NOTIFY_STATUS_OK || !identifier || identifier >> 56 || identifier == consumedID) return;
    // Consume on receipt, never replay on app activation or at process launch.
    consumedID = identifier;
    if (client) { reply(identifier, AOWBridgeRejected); return; }
    NSString *path = AOWBridgePath();
    NSDictionary *request = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    id name = request[@"name"], stamp = request[@"uptime"], rid = request[@"id"];
    if (![rid isKindOfClass:NSNumber.class] || [rid unsignedLongLongValue] != identifier ||
        ![name isKindOfClass:NSString.class] || ![name length] || ![stamp isKindOfClass:NSNumber.class]) { reply(identifier, AOWBridgeRejected); return; }
    double age = NSProcessInfo.processInfo.systemUptime - [stamp doubleValue];
    if (!isfinite(age) || age < 0 || age > 5) { reply(identifier, AOWBridgeRejected); return; }
    BOOL entered = NO;
    @try {
        // Background delivery is experimental: this does not wake a suspended/terminated app.
        client = prepare(name);
        if (!client) { reply(identifier, AOWBridgeRejected); return; }
        activeID = identifier;
        beginBackgroundTime();
        observer = [AOWShortcutObserver new];
        ((void(*)(id,SEL,id))objc_msgSend)(client, NSSelectorFromString(@"setDelegate:"), observer);
        reply(identifier, AOWBridgeAccepted);
        entered = YES;
        ((void(*)(id,SEL))objc_msgSend)(client, NSSelectorFromString(@"start"));
    } @catch (NSException *exception) {
        os_log_error(logHandle, "Runner exception %{public}@ entered=%d", exception.name, entered);
        endBackgroundTime(@"exception");
        if (!entered) { client = nil; observer = nil; activeID = 0; reply(identifier, AOWBridgeRejected); }
        // After entering start, outcome is unknown. Keep busy until a terminal callback.
    }
}
__attribute__((constructor)) static void initializeBridge(void) {
    @autoreleasepool {
        if (![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.shortcuts"]) return;
        logHandle = os_log_create("com.user.autoonlinewallpaper", "shortcuts-bridge");
        os_log(logHandle, "ApelinLoaded %{public}s", APELIN_BUILD_ID);
        dispatch_async(dispatch_get_main_queue(), ^{
            backgroundTask = UIBackgroundTaskInvalid;
            if (notify_register_check(AOW_REPLY_NOTIFICATION, &replyToken) != NOTIFY_STATUS_OK) return;
            int token;
            notify_register_dispatch(AOW_RUN_NOTIFICATION, &token, dispatch_get_main_queue(), ^(int t){ receive(t); });
        });
    }
}
