#import <UIKit/UIKit.h>
#import <notify.h>

@interface PSViewController : UIViewController
@end
@interface PSListController : PSViewController {
@protected
    NSMutableArray *_specifiers;
}
- (NSMutableArray *)loadSpecifiersFromPlistName:(NSString *)name target:(id)target;
- (void)reloadSpecifiers;
- (id)readPreferenceValue:(id)specifier;
- (void)setPreferenceValue:(id)value specifier:(id)specifier;
@end

static NSString * const kAOWChanged = @"com.user.autoonlinewallpaper.settingschanged";

static void AOWPostSettingsChanged(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)kAOWChanged, NULL, NULL, YES);
}
@interface AOWRootListController : PSListController
@end

@implementation AOWRootListController

- (id)intervalMinutes:(id)specifier {
    NSInteger seconds = [[super readPreferenceValue:specifier] integerValue];
    return seconds >= 60 ? [NSString stringWithFormat:@"%g", seconds / 60.0] : @"0";
}

- (void)setIntervalMinutes:(id)value specifier:(id)specifier {
    NSScanner *scanner = [NSScanner scannerWithString:[value description] ?: @""];
    double minutes = 0;
    if ([scanner scanDouble:&minutes] && scanner.isAtEnd && isfinite(minutes) && minutes >= 0 && minutes <= INT32_MAX / 60.0) {
        NSInteger seconds = minutes == 0 ? 0 : MAX(60, (NSInteger)llround(minutes * 60.0));
        [super setPreferenceValue:@(seconds) specifier:specifier];
        AOWPostSettingsChanged();
    }
    dispatch_async(dispatch_get_main_queue(), ^{ [self reloadSpecifiers]; });
}

- (NSArray *)specifiers {
    if (!_specifiers) {
        _specifiers = [self loadSpecifiersFromPlistName:@"Root" target:self];
    }
    return _specifiers;
}

- (void)addShortcut:(id)sender {
    NSURL *url = [NSURL URLWithString:@"https://www.icloud.com/shortcuts/43cc7c5a495c4c388f73579b714f1f90"];
    if (!url) return;
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL success) {
        if (!success) dispatch_async(dispatch_get_main_queue(), ^{
            [self showMessage:@"打开快捷指令 App 失败。请确认已安装快捷指令。"];
        });
    }];
}

- (void)triggerNow:(id)sender {
    [self.view endEditing:YES];
    for (id specifier in [self specifiers]) {
        if (![[specifier propertyForKey:@"key"] isEqual:@"shortcutName"]) continue;
        NSString *name = [self readPreferenceValue:specifier];
        if (![name isKindOfClass:NSString.class] || !name.length) break;
        for (id option in [self specifiers]) {
            if ([[option propertyForKey:@"key"] isEqual:@"enable"] && ![[self readPreferenceValue:option] boolValue]) {
                [self showMessage:@"请先开启插件。"];
                return;
            }
        }
        if (notify_post("com.user.autoonlinewallpaper.triggernow") != NOTIFY_STATUS_OK) {
            [self showMessage:@"无法通知壁纸后台服务。"];
        }
        return;
    }
    [self showMessage:@"请先填写快捷指令名称。"];
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"锁屏画报" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
