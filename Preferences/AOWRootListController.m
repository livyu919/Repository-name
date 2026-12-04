#import <UIKit/UIKit.h>
#import <PhotosUI/PhotosUI.h>
#import <os/log.h>
#import "../ImageProbe.h"
#import <ImageIO/ImageIO.h>
#import "../AOWApply.h"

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

static NSString * const kAOWDomain = @"com.user.autoonlinewallpaper";
static NSString * const kAOWChanged = @"com.user.autoonlinewallpaper.settingschanged";
static NSString * const kAOWLibraryDir = @"/var/mobile/Library/AutoOnlineWallpaper/Library";

static void AOWPostSettingsChanged(void) {
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), (__bridge CFStringRef)kAOWChanged, NULL, NULL, YES);
}

static NSArray<NSString *> *AOWRemoveLibraryPaths(NSArray<NSString *> *toRemove) {
    NSFileManager *fm = NSFileManager.defaultManager;
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kAOWDomain];
    id raw = [defaults objectForKey:@"libraryPaths"];
    NSArray *all = [raw isKindOfClass:NSArray.class] ? (NSArray *)raw : @[];
    NSString *prefix = [kAOWLibraryDir stringByAppendingString:@"/"];
    NSMutableArray<NSString *> *remaining = [NSMutableArray array];
    
    for (id item in all) {
        if (![item isKindOfClass:NSString.class]) continue;
        NSString *path = (NSString *)item;
        if ([toRemove containsObject:path]) {
            NSString *standard = path.stringByStandardizingPath;
            if ([standard hasPrefix:prefix]) {
                [fm removeItemAtPath:standard error:nil];
            }
        } else {
            [remaining addObject:path];
        }
    }
    
    [defaults setObject:remaining forKey:@"libraryPaths"];
    if (remaining.count == 0) {
        [defaults setObject:@"local" forKey:@"source"];
    }
    [defaults synchronize];
    
    AOWPostSettingsChanged();
    return remaining;
}

@interface AOWLibraryManagerController : UITableViewController
@property(nonatomic, strong) NSMutableArray<NSString *> *paths;
@property(nonatomic, strong) NSMutableSet<NSString *> *selectedPaths;
@end

@implementation AOWLibraryManagerController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"已导入的壁纸";
    self.tableView.allowsMultipleSelectionDuringEditing = YES;
    self.tableView.editing = YES;
    
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kAOWDomain];
    id raw = [defaults objectForKey:@"libraryPaths"];
    self.paths = [raw isKindOfClass:NSArray.class] ? [raw mutableCopy] : [NSMutableArray array];
    self.selectedPaths = [NSMutableSet set];
    
    self.navigationItem.leftBarButtonItem = [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemDone target:self action:@selector(close)];
    self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc] initWithTitle:@"删除所选" style:UIBarButtonItemStylePlain target:self action:@selector(deleteSelected)];
    
    UIBarButtonItem *deleteAllBtn = [[UIBarButtonItem alloc] initWithTitle:@"全部删除" style:UIBarButtonItemStylePlain target:self action:@selector(deleteAll)];
    deleteAllBtn.tintColor = [UIColor systemRedColor];

    self.toolbarItems = @[
        [[UIBarButtonItem alloc] initWithTitle:@"全选" style:UIBarButtonItemStylePlain target:self action:@selector(selectAll)],
        [[UIBarButtonItem alloc] initWithBarButtonSystemItem:UIBarButtonSystemItemFlexibleSpace target:nil action:nil],
        deleteAllBtn
    ];
    [self.navigationController setToolbarHidden:NO animated:NO];
}

- (void)close {
    [self dismissViewControllerAnimated:YES completion:nil];
}

- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.paths.count;
}

- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)indexPath {
    static NSString *identifier = @"AOWWallpaperCell";
    UITableViewCell *cell = [tableView dequeueReusableCellWithIdentifier:identifier];
    if (!cell) {
        cell = [[UITableViewCell alloc] initWithStyle:UITableViewCellStyleSubtitle reuseIdentifier:identifier];
    }
    NSString *path = self.paths[indexPath.row];
    cell.textLabel.text = path.lastPathComponent;
    cell.detailTextLabel.text = path;
    cell.detailTextLabel.textColor = UIColor.secondaryLabelColor;
    return cell;
}

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)indexPath {
    [self.selectedPaths addObject:self.paths[indexPath.row]];
    [self updateDeleteTitle];
}

- (void)tableView:(UITableView *)tableView didDeselectRowAtIndexPath:(NSIndexPath *)indexPath {
    [self.selectedPaths removeObject:self.paths[indexPath.row]];
    [self updateDeleteTitle];
}

- (void)updateDeleteTitle {
    if (self.selectedPaths.count > 0) {
        self.navigationItem.rightBarButtonItem.title = [NSString stringWithFormat:@"删除所选(%lu)", (unsigned long)self.selectedPaths.count];
    } else {
        self.navigationItem.rightBarButtonItem.title = @"删除所选";
    }
}

- (void)selectAll {
    for (NSUInteger i = 0; i < self.paths.count; i++) {
        NSIndexPath *index = [NSIndexPath indexPathForRow:i inSection:0];
        [self.tableView selectRowAtIndexPath:index animated:NO scrollPosition:UITableViewScrollPositionNone];
        [self.selectedPaths addObject:self.paths[i]];
    }
    [self updateDeleteTitle];
}

- (void)deleteSelected {
    if (self.selectedPaths.count == 0) return;
    [self confirmTitle:@"删除所选壁纸" message:@"确定删除？" handler:^{ 
        [self removePaths:self.selectedPaths.allObjects]; 
    }];
}

- (void)deleteAll {
    if (self.paths.count == 0) return;
    [self confirmTitle:@"删除全部壁纸" message:@"确定清空图库？" handler:^{ 
        [self removePaths:[self.paths copy]]; 
    }];
}

- (void)removePaths:(NSArray<NSString *> *)paths {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSArray *remaining = AOWRemoveLibraryPaths(paths);
        dispatch_async(dispatch_get_main_queue(), ^{
            self.paths = [remaining mutableCopy];
            [self.selectedPaths removeAllObjects];
            [self.tableView reloadData];
            [self updateDeleteTitle];
        });
    });
}

- (void)confirmTitle:(NSString *)title message:(NSString *)message handler:(dispatch_block_t)handler {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:title message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *a) { 
        handler(); 
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end

@interface AOWRootListController : PSListController <PHPickerViewControllerDelegate>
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

- (void)selectPhotos:(id)sender {
    PHPickerConfiguration *configuration = [[PHPickerConfiguration alloc] init];
    configuration.filter = [PHPickerFilter imagesFilter];
    configuration.selectionLimit = 0;
    PHPickerViewController *picker = [[PHPickerViewController alloc] initWithConfiguration:configuration];
    picker.delegate = self;
    [self presentViewController:picker animated:YES completion:nil];
}

- (void)picker:(PHPickerViewController *)picker didFinishPicking:(NSArray<PHPickerResult *> *)results API_AVAILABLE(ios(14.0)) {
    [picker dismissViewControllerAnimated:YES completion:nil];
    if (results.count == 0) return;

    NSString *directory = kAOWLibraryDir;
    NSFileManager *fm = [NSFileManager defaultManager];
    [fm createDirectoryAtPath:directory withIntermediateDirectories:YES attributes:@{NSFileProtectionKey:NSFileProtectionNone} error:nil];

    dispatch_group_t group = dispatch_group_create();
    NSMutableArray<NSString *> *newPaths = [NSMutableArray array];
    const NSUInteger maxBytes = 20 * 1024 * 1024;

    for (PHPickerResult *result in results) {
        NSItemProvider *provider = result.itemProvider;
        if (![provider hasItemConformingToTypeIdentifier:@"public.image"]) continue;
        dispatch_group_enter(group);
        [provider loadFileRepresentationForTypeIdentifier:@"public.image" completionHandler:^(NSURL *url, NSError *error) {
            NSString *saved = nil;
            if (url) {
                NSString *ext = url.pathExtension.length ? url.pathExtension.lowercaseString : @"jpg";
                NSString *path = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.%@", NSUUID.UUID.UUIDString, ext]];
                if ([fm copyItemAtURL:url toURL:[NSURL fileURLWithPath:path] error:nil]) {
                    NSDictionary *attrs = [fm attributesOfItemAtPath:path error:nil];
                    if ([attrs fileSize] <= maxBytes) saved = path;
                    else [fm removeItemAtPath:path error:nil];
                }
            }
            if (saved) {
                @synchronized (newPaths) { 
                    [newPaths addObject:saved]; 
                }
                dispatch_group_leave(group);
            } else if ([provider canLoadObjectOfClass:UIImage.class]) {
                [provider loadObjectOfClass:UIImage.class completionHandler:^(id<NSItemProviderReading> object, NSError *err) {
                    @autoreleasepool {
                        NSData *data = [object isKindOfClass:UIImage.class] ? UIImageJPEGRepresentation((UIImage *)object, 0.94) : nil;
                        if (data.length && data.length <= maxBytes) {
                            NSString *path = [directory stringByAppendingPathComponent:[NSString stringWithFormat:@"%@.jpg", NSUUID.UUID.UUIDString]];
                            if ([data writeToFile:path options:NSDataWritingAtomic error:nil]) {
                                @synchronized (newPaths) { 
                                    [newPaths addObject:path]; 
                                }
                            }
                        }
                    }
                    dispatch_group_leave(group);
                }];
            } else {
                dispatch_group_leave(group);
            }
        }];
    }

    dispatch_group_notify(group, dispatch_get_main_queue(), ^{
        if (!self.isViewLoaded || self.view.window == nil) return;
        if (newPaths.count == 0) { 
            [self showMessage:@"没有成功导入任何图片。"]; 
            return; 
        }
        
        NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kAOWDomain];
        id raw = [defaults objectForKey:@"libraryPaths"];
        NSMutableArray *all = [raw isKindOfClass:NSArray.class] ? [raw mutableCopy] : [NSMutableArray array];
        
        [all addObjectsFromArray:newPaths];
        [defaults setObject:all forKey:@"libraryPaths"];
        [defaults setObject:@"local" forKey:@"source"];
        [defaults synchronize];
        
        AOWPostSettingsChanged();
        [self showMessage:[NSString stringWithFormat:@"已导入 %lu 张图片，已切换至本地图库。", (unsigned long)newPaths.count]];
        [self reloadSpecifiers];
    });
}

- (void)testLocalWallpaper:(id)sender {
    static BOOL pending;
    if (pending) { [self showMessage:@"上一笔测试请求尚未返回。不会重复发送。"]; return; }
    NSString *file = [[NSBundle bundleForClass:AOWRootListController.class] pathForResource:@"AutoOnlineWallpaper" ofType:@"png"];
    if (!file) { [self showMessage:@"找不到本地测试图。没有发送请求。"]; return; }
    pending = YES;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        UIImage *image = [UIImage imageWithContentsOfFile:file];
        BOOL ok = image && AOWApply(image, NO, YES);
        os_log(OS_LOG_DEFAULT, "AOW manual panel test: decoded=%d submitted=%d", image != nil, ok);
        dispatch_async(dispatch_get_main_queue(), ^{
            pending = NO;
            if (self.viewIfLoaded.window) [self showMessage:!image ? @"本地测试图读取失败。" : ok ? @"接口返回成功。请回主屏幕核对壁纸是否变成插件图标。" : @"壁纸接口不可用或拒绝了请求。"];
        });
    });
}

- (void)queryActivePoster:(id)sender {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        CFMessagePortRef port = CFMessagePortCreateRemote(NULL, AOWProbePort);
        NSString *status = @"未连接到图片服务。";
        if (port) {
            CFDataRef reply = NULL;
            SInt32 code = CFMessagePortSendRequest(port, 3, NULL, 3, 8, kCFRunLoopDefaultMode, &reply);
            CFRelease(port);
            NSData *bytes = CFBridgingRelease(reply);
            NSString *text = [[NSString alloc] initWithData:bytes ?: NSData.data encoding:NSUTF8StringEncoding];
            status = !code && text.length ? text : [NSString stringWithFormat:@"图片服务没有返回查询结果（%d）。", (int)code];
        }
        dispatch_async(dispatch_get_main_queue(), ^{ if (self.viewIfLoaded.window) [self showMessage:status]; });
    });
}

- (void)exportImportedWallpaper:(id)sender {
    NSURL *directory = [NSURL fileURLWithPath:kAOWLibraryDir isDirectory:YES];
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *files = [NSFileManager.defaultManager contentsOfDirectoryAtURL:directory includingPropertiesForKeys:@[NSURLIsRegularFileKey] options:NSDirectoryEnumerationSkipsHiddenFiles error:nil];
        NSURL *selection = nil;
        for (NSURL *file in files) {
            NSNumber *regular = nil;
            [file getResourceValue:&regular forKey:NSURLIsRegularFileKey error:nil];
            if (!regular.boolValue) continue;
            CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)file, NULL);
            if (!source) continue;
            BOOL valid = CGImageSourceGetCount(source) > 0;
            CFRelease(source);
            if (valid) { selection = file; break; }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.viewIfLoaded.window) return;
            if (!selection) { [self showMessage:@"没有找到可导出的图库图片。"]; return; }
            UIDocumentPickerViewController *picker = [[UIDocumentPickerViewController alloc] initForExportingURLs:@[selection] asCopy:YES];
            [self presentViewController:picker animated:YES completion:nil];
        });
    });
}

- (void)verifyImportedPreview:(id)sender {
    [self sendImportedPreviewToHome:NO];
}

- (void)applyImportedPreview:(id)sender {
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kAOWLibraryDir error:nil];
        NSUInteger start = names.count ? arc4random_uniform((uint32_t)names.count) : 0;
        NSData *jpeg = nil;
        for (NSUInteger i = 0; i < names.count && !jpeg; i++) {
            NSString *path = [kAOWLibraryDir stringByAppendingPathComponent:names[(start+i) % names.count]];
            CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)[NSURL fileURLWithPath:path], NULL);
            if (!source) continue;
            NSDictionary *options = @{(id)kCGImageSourceThumbnailMaxPixelSize:@2400, (id)kCGImageSourceCreateThumbnailFromImageAlways:@YES, (id)kCGImageSourceCreateThumbnailWithTransform:@YES};
            CGImageRef image = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)options);
            CFRelease(source);
            if (image) { jpeg = UIImageJPEGRepresentation([UIImage imageWithCGImage:image], 0.9); CGImageRelease(image); }
        }
        dispatch_async(dispatch_get_main_queue(), ^{
            if (!self.viewIfLoaded.window) return;
            if (!jpeg.length) { [self showMessage:@"图库里没有可读取的照片，请先导入。 "]; return; }
            [UIPasteboard.generalPasteboard setItems:@[@{@"public.jpeg":jpeg}] options:@{UIPasteboardOptionLocalOnly:@YES, UIPasteboardOptionExpirationDate:[NSDate dateWithTimeIntervalSinceNow:120]}];
            NSString *name = [@"本地图库换壁纸" stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"shortcuts://run-shortcut?name=%@&input=clipboard", name]];
            [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted){ if (!accepted) [self showMessage:@"无法打开快捷指令 App。 "]; }];
        });
    });
}

- (void)sendImportedPreviewToHome:(BOOL)apply {
    NSString *title = apply ? @"测试主屏幕壁纸" : @"验证单张图片";
    UIAlertController *progress = [UIAlertController alertControllerWithTitle:title message:@"正在读取图库…" preferredStyle:UIAlertControllerStyleAlert];
    [progress addAction:[UIAlertAction actionWithTitle:@"关闭" style:UIAlertActionStyleCancel handler:nil]];
    [self presentViewController:progress animated:YES completion:nil];
    __block BOOL finished = NO;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 10 * NSEC_PER_SEC), dispatch_get_main_queue(), ^{
        if (!finished) progress.message = [progress.message stringByAppendingString:@"\n等待已超过 10 秒。"];
    });
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
        NSString *message = @"未能从插件图库生成缩略图。";
        NSArray *names = [NSFileManager.defaultManager contentsOfDirectoryAtPath:kAOWLibraryDir error:nil];
        for (NSString *name in names) {
            NSURL *url = [NSURL fileURLWithPath:[kAOWLibraryDir stringByAppendingPathComponent:name]];
            CGImageSourceRef source = CGImageSourceCreateWithURL((__bridge CFURLRef)url, NULL);
            if (!source) continue;
            NSDictionary *opts = @{(__bridge id)kCGImageSourceThumbnailMaxPixelSize:@256, (__bridge id)kCGImageSourceCreateThumbnailFromImageAlways:@YES};
            CGImageRef thumb = CGImageSourceCreateThumbnailAtIndex(source, 0, (__bridge CFDictionaryRef)opts);
            CFRelease(source);
            if (!thumb) continue;
            NSData *jpeg = UIImageJPEGRepresentation([UIImage imageWithCGImage:thumb], 0.8);
            CGImageRelease(thumb);
            if (!jpeg.length || jpeg.length > AOWProbeLimit) continue;
            dispatch_async(dispatch_get_main_queue(), ^{ progress.message = @"已生成缩略图，正在连接图片服务…"; });
            CFMessagePortRef remote = CFMessagePortCreateRemote(NULL, AOWProbePort);
            if (!remote) { message = @"已生成缩略图，未找到图片服务端口。"; break; }
            CFDataRef reply = NULL;
            SInt32 status = CFMessagePortSendRequest(remote, apply ? 2 : 1, (__bridge CFDataRef)jpeg, 2, 5, kCFRunLoopDefaultMode, &reply);
            CFRelease(remote);
            if (status != 0) message = [NSString stringWithFormat:@"图片服务通信失败（%d）。", (int)status];
            else {
                int code = reply && CFDataGetLength(reply) == 1 ? CFDataGetBytePtr(reply)[0] : -1;
                switch (code) {
                    case AOWSubmitted: message = apply ? @"主屏幕壁纸接口返回成功。请回桌面核对图库图片。" : @"图片服务已成功解码图库缩略图。"; break;
                    case AOWImageInvalid: message = @"图片服务未获得可用图片。"; break;
                    case AOWFrameworkUnavailable: message = @"图片已解码，后台服务加载壁纸框架失败。"; break;
                    case AOWFunctionUnavailable: message = @"图片已解码，壁纸框架中找不到设置函数。"; break;
                    case AOWSetterDeclined: message = @"图片已解码，系统主屏幕壁纸函数返回失败。"; break;
                    default: message = @"图片服务返回了无法识别的结果。";
                }
            }
            if (reply) CFRelease(reply);
            break;
        }
        dispatch_async(dispatch_get_main_queue(), ^{ finished = YES; progress.message = message; });
    });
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
        NSString *encoded = [name stringByAddingPercentEncodingWithAllowedCharacters:NSCharacterSet.alphanumericCharacterSet];
        NSURL *url = [NSURL URLWithString:[@"shortcuts://run-shortcut?name=" stringByAppendingString:encoded]];
        [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL accepted) {
            if (!accepted) [self showMessage:@"系统未能打开快捷指令，请检查是否已安装快捷指令 App。"];
        }];
        return;
    }
    CFNotificationCenterPostNotification(CFNotificationCenterGetDarwinNotifyCenter(), CFSTR("com.user.autoonlinewallpaper.triggernow"), NULL, NULL, YES);
    [self showMessage:@"已发送更换请求。请查看壁纸是否变化（需要开启启用插件）。"];
}

- (void)deleteAllLibraryPhotos:(id)sender {
    NSUserDefaults *defaults = [[NSUserDefaults alloc] initWithSuiteName:kAOWDomain];
    id raw = [defaults objectForKey:@"libraryPaths"];
    NSArray *paths = [raw isKindOfClass:NSArray.class] ? (NSArray *)raw : @[];
    
    if (paths.count == 0) { 
        [self showMessage:@"图库已经是空的。"]; 
        return; 
    }
    
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"一键删除全部壁纸" message:[NSString stringWithFormat:@"确定删除图库中的全部 %lu 张已导入壁纸吗？此操作不可撤销。", (unsigned long)paths.count] preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"取消" style:UIAlertActionStyleCancel handler:nil]];
    [alert addAction:[UIAlertAction actionWithTitle:@"全部删除" style:UIAlertActionStyleDestructive handler:^(UIAlertAction *action) {
        dispatch_async(dispatch_get_global_queue(QOS_CLASS_UTILITY, 0), ^{
            AOWRemoveLibraryPaths(paths);
            dispatch_async(dispatch_get_main_queue(), ^{
                [self showMessage:@"已删除全部已导入壁纸。"];
                [self reloadSpecifiers];
            });
        });
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}

- (void)manageLibrary:(id)sender {
    AOWLibraryManagerController *manager = [[AOWLibraryManagerController alloc] initWithStyle:UITableViewStyleInsetGrouped];
    UINavigationController *navigation = [[UINavigationController alloc] initWithRootViewController:manager];
    navigation.modalPresentationStyle = UIModalPresentationPageSheet;
    [self presentViewController:navigation animated:YES completion:nil];
}

- (void)showMessage:(NSString *)message {
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:@"锁屏画报" message:message preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"好" style:UIAlertActionStyleDefault handler:nil]];
    [self presentViewController:alert animated:YES completion:nil];
}

@end
