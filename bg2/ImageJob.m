#import "JobTrace.h"
#import "JobSettings.h"
#import "AOWSource.h"
#import "AOWApply.h"
#import <unistd.h>
// The SDK exports this libSystem API without shipping its XPC header.
typedef struct _xpc_object_s *AOWEvent;
extern void xpc_set_event_stream_handler(const char *, dispatch_queue_t, void (^)(AOWEvent));

#import <notify.h>
extern const char *xpc_dictionary_get_string(AOWEvent, const char *);
#import "ImageProbe.h"

static void handleApplyRequest(void) {
    static int token = -1;
    static uint64_t running;
    if (token < 0 && notify_register_check("com.user.autoonlinewallpaper.apply-request", &token)) return;
    uint64_t request = 0;
    if (notify_get_state(token, &request) || !(request & 3) || request == running) return;
    if (running) return; // Completion picks up the latest pending request.
    running = request;
    alarm(100);
    CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
    CFPreferencesAppSynchronize(domain);
    NSDictionary *prefs = AOWJobSettings();
    if (!prefs.count) _exit(41); // No readable source settings. Never guess a source.
    AOWFetch(prefs, ^(UIImage *image) {
        dispatch_async(dispatch_get_main_queue(), ^{
            uint64_t current = 0;
            notify_get_state(token, &current);
            running = 0;
            alarm(15);
            if (current != request) { if (current) handleApplyRequest(); return; }
            if (image) AOWApplyDetailed(image, request & 1, (request & 2) != 0);
        });
    });
}
static NSString *lastConnectionError;
static CFDataRef inspectPreview(CFMessagePortRef port, SInt32 message, CFDataRef data, void *info) {
    @autoreleasepool {
        if (message == 4) return CFBridgingRetain([(lastConnectionError ?: @"pending") dataUsingEncoding:NSUTF8StringEncoding]);
        if (message == 3) {
            NSBundle *bundle = [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/PosterBoardServices.framework"];
            NSError *error = nil;
            NSString *status = @"framework unavailable";
            if ([bundle loadAndReturnError:&error]) {
                id service = [[NSClassFromString(@"PRSService") alloc] init];
                NSString * __unsafe_unretained const *role = (NSString * __unsafe_unretained const *)dlsym(RTLD_DEFAULT, "PRSPosterRoleLockScreen");
                SEL query = NSSelectorFromString(@"fetchActivePosterForRole:error:");
                status = @"query unavailable";
                if (role && *role && [service respondsToSelector:query]) {
                    id (*fetch)(id, SEL, id, NSError *__autoreleasing *) = (void *)[service methodForSelector:query];
                    id active = fetch(service, query, *role, &error);
                    status = active ? @"active configuration found" : @"active configuration unavailable";
                }
            }
            if (error) status = [status stringByAppendingFormat:@" (%@ %ld: %@)", error.domain, (long)error.code, error.localizedDescription];
            return CFBridgingRetain([status dataUsingEncoding:NSUTF8StringEncoding]);
        }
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
            const char *name = xpc_dictionary_get_string(event, "XPCEventName");
            if (!name) return;
            if (!strcmp(name, "activeCheck")) {
                NSBundle *bundle = [NSBundle bundleWithPath:@"/System/Library/PrivateFrameworks/PosterBoardServices.framework"];
                if (![bundle load]) _exit(50);
                id service = [[NSClassFromString(@"PRSService") alloc] init];
                SEL interfaceSelector = NSSelectorFromString(@"_serviceInterfaceWithError:");
                if (![service respondsToSelector:interfaceSelector]) _exit(73);
                NSError *connectionError = nil;
                id (*getInterface)(id, SEL, NSError *__autoreleasing *) = (void *)[service methodForSelector:interfaceSelector];
                id proxy = getInterface(service, interfaceSelector, &connectionError);
                AOWRecord(@"connection", [NSString stringWithFormat:@"proxy=%d error=%@:%ld underlying=%@", proxy != nil, connectionError.domain ?: @"none", (long)connectionError.code, connectionError.userInfo[NSUnderlyingErrorKey] ?: @"none"]);
                if (!proxy) {
                    NSError *cause = connectionError;
                    NSMutableArray *chain = [NSMutableArray array];
                    for (int i = 0; cause && i < 4; ++i) {
                        [chain addObject:[NSString stringWithFormat:@"%@:%ld (%@)", cause.domain, (long)cause.code, cause.localizedDescription]];
                        cause = cause.userInfo[NSUnderlyingErrorKey];
                    }
                    lastConnectionError = [chain.count ? [chain componentsJoinedByString:@" <- "] : @"no NSError supplied" copy];
                    int token;
                    if (notify_register_check("com.user.autoonlinewallpaper.connection-result", &token) == NOTIFY_STATUS_OK) {
                        NSArray *domains = @[@"", @"PRSService", NSPOSIXErrorDomain, NSCocoaErrorDomain, NSMachErrorDomain];
                        NSUInteger domain = [domains indexOfObject:connectionError.domain ?: @""];
                        uint64_t state = ((uint64_t)(domain == NSNotFound ? 255 : domain + 1) << 32) | (uint32_t)connectionError.code;
                        notify_set_state(token, state);
                        notify_cancel(token);
                    }
                    alarm(12);
                    return;
                }
                SEL fetch = NSSelectorFromString(@"fetchActivePosterConfiguration:");
                if (![service respondsToSelector:fetch]) _exit(51);
                SEL selected = NSSelectorFromString(@"fetchSelectedConfiguration:");
                if (![service respondsToSelector:selected]) _exit(53);
                // Observe only the first (configuration) argument. Do not assume
                // undocumented additional callback arguments are NSError objects.
                void (^reply)(id) = ^(id active) {
                    BOOL hasActive = active != nil;
                    void (^finish)(id) = ^(id choice) {
                        (void)[service class];
                        if (hasActive || choice) _exit(60 + (hasActive ? 2 : 0) + (choice ? 1 : 0));
                        // Ask the synchronous API inside this very job, before its
                        // connection goes away. Do not rely on a second client.
                        NSString * __unsafe_unretained const *role = (NSString * __unsafe_unretained const *)dlsym(RTLD_DEFAULT, "PRSPosterRoleLockScreen");
                        SEL queryRole = NSSelectorFromString(@"fetchActivePosterForRole:error:");
                        if (!role || !*role || ![service respondsToSelector:queryRole]) _exit(64);
                        NSError *error = nil;
                        id (*query)(id, SEL, id, NSError *__autoreleasing *) = (void *)[service methodForSelector:queryRole];
                        id result = query(service, queryRole, *role, &error);
                        AOWRecord(@"roleQuery", [NSString stringWithFormat:@"result=%d error=%@:%ld underlying=%@", result != nil, error.domain ?: @"none", (long)error.code, error.userInfo[NSUnderlyingErrorKey] ?: @"none"]);
                        if (result) _exit(65);
                        SEL list = NSSelectorFromString(@"fetchPosterConfigurations:");
                        if (![service respondsToSelector:list]) _exit(68);
                        void (^listed)(id) = ^(id rows) {
                            (void)[service class];
                            if (!rows) _exit(69);
                            if (![rows respondsToSelector:@selector(count)]) _exit(70);
                            _exit([rows count] ? 72 : 71);
                        };
                        void (*listAll)(id, SEL, id) = (void *)[service methodForSelector:list];
                        listAll(service, list, listed);
                    };
                    void (*query)(id, SEL, id) = (void *)[service methodForSelector:selected];
                    query(service, selected, finish);
                };
                void (*invoke)(id, SEL, id) = (void *)[service methodForSelector:fetch];
                invoke(service, fetch, reply);
                return;
            }
            if (!strcmp(name, "sourceCheck")) {
                CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
                CFPreferencesAppSynchronize(domain);
                NSDictionary *prefs = AOWJobSettings();
                if (!prefs.count) _exit(41);
                alarm(100);
                AOWFetch(prefs, ^(UIImage *image) { _exit(image ? 0 : 42); });
                return;
            }
            if (!strcmp(name, "applyRequest")) { handleApplyRequest(); return; }
            if (strcmp(name, "libraryProbe")) return;
            NSString *library = AOWInstalledPath(@"var/mobile/Library/AutoOnlineWallpaper/Library");
            if (!library) _exit(7);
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
        BOOL diagnostic = !strcmp(argv[1], "--connection-error");
        if (diagnostic || !strcmp(argv[1], "--query-active-poster")) {
            CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, AOWProbePort);
            if (!remote) { puts("service unavailable"); return 3; }
            CFDataRef reply = NULL;
            SInt32 code = CFMessagePortSendRequest(remote, diagnostic ? 4 : 3, NULL, 3, 8, kCFRunLoopDefaultMode, &reply);
            CFRelease(remote);
            if (code || !reply) { printf("service request failed %d\n", (int)code); return 4; }
            fwrite(CFDataGetBytePtr(reply), 1, CFDataGetLength(reply), stdout);
            puts(""); CFRelease(reply); return 0;
        }
        if (!strcmp(argv[1], "--read-library")) inspectLibrary();
        int mask = atoi(argv[1]);
        if (mask < 1 || mask > 3) return 2;
        alarm(100);
        CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
        CFPreferencesAppSynchronize(domain);
        NSDictionary *prefs = AOWJobSettings();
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
