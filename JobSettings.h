#pragma once
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <limits.h>
#import <stdlib.h>

// Both package helpers are installed under <bootstrap>/usr/libexec.
static NSDictionary *AOWJobSettings(void) {
    char executable[PATH_MAX], resolved[PATH_MAX];
    uint32_t size = sizeof(executable);
    if (!_NSGetExecutablePath(executable, &size) && realpath(executable, resolved)) {
        NSString *directory = @(resolved).stringByDeletingLastPathComponent;
        if ([directory hasSuffix:@"/usr/libexec"]) {
            NSString *root = directory.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            NSString *path = [root stringByAppendingPathComponent:@"var/mobile/Library/Preferences/com.user.autoonlinewallpaper.plist"];
            NSDictionary *stored = [NSDictionary dictionaryWithContentsOfFile:path];
            if (stored.count) return stored;
        }
    }
    CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
    CFPreferencesAppSynchronize(domain);
    return CFBridgingRelease(CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
}
