#pragma once
#import <Foundation/Foundation.h>
#import <dlfcn.h>
#define AOW_RUN_NOTIFICATION "com.user.autoonlinewallpaper.shortcut.run.bg1"
#define AOW_REPLY_NOTIFICATION "com.user.autoonlinewallpaper.shortcut.reply.bg1"
static NSString *AOWBridgePath(void) {
#ifdef APELIN_BOOTSTRAP_ROOTHIDE
    static const char anchor;
    Dl_info info;
    if (!dladdr(&anchor, &info) || !info.dli_fname) return nil;
    NSArray *parts = [@(info.dli_fname) componentsSeparatedByString:@"/"];
    for (NSUInteger i = 0; i < parts.count; i++) {
        if ([parts[i] hasPrefix:@".jbroot-"]) {
            NSString *root = [[parts subarrayWithRange:NSMakeRange(0, i + 1)] componentsJoinedByString:@"/"];
            return [root stringByAppendingString:@"/var/mobile/Library/Preferences/com.user.autoonlinewallpaper.request.plist"];
        }
    }
    return nil;
#else
    return @"/var/jb/var/mobile/Library/Preferences/com.user.autoonlinewallpaper.request.plist";
#endif
}
// Notification state encodes a request ID and result. No queued replay at launch.
enum { AOWBridgeAccepted = 1, AOWBridgeFinished = 2, AOWBridgeFailed = 3, AOWBridgeRejected = 4 };
