#pragma once
#import <Foundation/Foundation.h>
#import <mach-o/dyld.h>
#import <limits.h>
#import <stdlib.h>

// Both package helpers are installed under <bootstrap>/usr/libexec.
static NSString *AOWInstalledPath(NSString *relativePath) {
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
    {
        NSMutableDictionary *mapped = [stored mutableCopy] ?: [NSMutableDictionary dictionary];
        mapped[@"source"] = @"local";
        NSString *library = @"/var/mobile/Library/AutoOnlineWallpaper/Library";
        NSMutableArray *paths = [NSMutableArray array];
        id selected = stored[@"libraryPaths"];
        if ([selected isKindOfClass:NSArray.class]) [paths addObjectsFromArray:selected];
        if ([stored[@"localPath"] isKindOfClass:NSString.class]) [paths addObject:stored[@"localPath"]];
        NSMutableOrderedSet *resolved = [NSMutableOrderedSet orderedSet];
        for (id item in paths) {
            if (![item isKindOfClass:NSString.class]) continue;
            NSString *candidate = item;
            if ([[candidate stringByDeletingLastPathComponent] isEqual:library]) {
                NSString *copy = AOWInstalledPath([candidate substringFromIndex:1]);
                if (copy && [NSFileManager.defaultManager isReadableFileAtPath:copy]) [resolved addObject:copy];
                else [resolved addObject:candidate];
            } else [resolved addObject:candidate];
        }
        mapped[@"libraryPaths"] = resolved.array;
        return mapped;
    }

}
