#pragma once
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <dlfcn.h>
#import <limits.h>
#import <stdlib.h>

// Both package helpers are installed under <bootstrap>/usr/libexec.
static NSString *AOWInstalledPath(NSString *relativePath) {
#ifdef APELIN_BOOTSTRAP_ROOTHIDE
    Dl_info image;
    if (dladdr((const void *)&AOWInstalledPath, &image) && image.dli_fname) {
        NSArray *parts = [@(image.dli_fname) pathComponents];
        for (NSUInteger i = 0; i < parts.count; i++) {
            if ([parts[i] hasPrefix:@".jbroot-"]) {
                NSString *root = [NSString pathWithComponents:[parts subarrayWithRange:NSMakeRange(0, i + 1)]];
                return [root stringByAppendingPathComponent:relativePath];
            }
        }
    }
#endif
    char executable[PATH_MAX], resolved[PATH_MAX];
    uint32_t size = sizeof(executable);
    if (!_NSGetExecutablePath(executable, &size) && realpath(executable, resolved)) {
        NSString *directory = @(resolved).stringByDeletingLastPathComponent;
        if ([directory hasSuffix:@"/usr/libexec"]) {
            NSString *root = directory.stringByDeletingLastPathComponent.stringByDeletingLastPathComponent;
            return [root stringByAppendingPathComponent:relativePath];
        }
    }
    return nil;
}

static NSDictionary *AOWJobSettings(void) {
    NSString *path = AOWInstalledPath(@"var/mobile/Library/Preferences/com.user.autoonlinewallpaper.plist");
    NSDictionary *stored = path ? [NSDictionary dictionaryWithContentsOfFile:path] : nil;
    if (!stored.count) {
        CFStringRef domain = CFSTR("com.user.autoonlinewallpaper");
        CFPreferencesAppSynchronize(domain);
        stored = CFBridgingRelease(CFPreferencesCopyMultiple(NULL, domain, kCFPreferencesCurrentUser, kCFPreferencesAnyHost));
    }
    return stored ?: @{};
}
