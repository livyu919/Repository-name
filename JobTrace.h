#pragma once
#import <Foundation/Foundation.h>
static void AOWRecord(NSString *key, NSString *value) {
    CFStringRef domain = CFSTR("com.user.autoonlinewallpaper.diagnostics");
    NSDictionary *record = @{@"pid": @(NSProcessInfo.processInfo.processIdentifier), @"time": @([NSDate date].timeIntervalSince1970), @"value": value};
    CFPreferencesSetAppValue((__bridge CFStringRef)key, (__bridge CFDictionaryRef)record, domain);
    CFPreferencesAppSynchronize(domain);
}
