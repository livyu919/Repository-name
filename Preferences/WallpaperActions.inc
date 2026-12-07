- (void)viewDidLoad {
    [super viewDidLoad];
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:@"注销" style:UIBarButtonItemStylePlain target:self action:@selector(aowRespring:)];
    item.accessibilityHint = @"重新启动桌面";
    self.navigationItem.rightBarButtonItem = item;
}

- (void)aowRespring:(UIBarButtonItem *)sender {
    [self.view endEditing:YES];
    if ([FBSSystemService respondsToSelector:@selector(sharedService)] &&
        [SBSRelaunchAction respondsToSelector:@selector(actionWithReason:options:targetURL:)]) {
        FBSSystemService *service = [FBSSystemService sharedService];
        SBSRelaunchAction *action = [SBSRelaunchAction actionWithReason:@"com.user.autoonlinewallpaper.respring" options:0 targetURL:nil];
        if (action && [service respondsToSelector:@selector(sendActions:withResult:)]) {
            [service sendActions:[NSSet setWithObject:action] withResult:nil];
            return;
        }
    }
    [self showMessage:@"当前系统无法请求桌面注销。"];
}

- (void)addWallpaperShortcut:(id)sender {
    NSURL *url = [NSURL URLWithString:@"https://www.icloud.com/shortcuts/9d82701fd51e4afcac047b95b9c5cdb7"];
    [UIApplication.sharedApplication openURL:url options:@{} completionHandler:^(BOOL opened) {
        if (!opened) [self showMessage:@"无法打开快捷指令添加页，请检查是否已安装快捷指令 App。"];
    }];
}

- (void)saveCurrentWallpaper:(id)sender {
    if (self.presentedViewController) return;
    dispatch_async(dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^{
        NSString *path = AOWSelectedPhotoPath();
        UIImage *image = path ? [UIImage imageWithContentsOfFile:path] : nil;
        BOOL current = image.CGImage && [path isEqual:AOWSelectedPhotoPath()];
        dispatch_async(dispatch_get_main_queue(), ^{
            if (self.presentedViewController || !self.view.window) return;
            if (!current) {
                [self showMessage:@"无法确认当前主屏幕的配对照片原图。"];
                return;
            }
            [self aowSharePhoto:image];
        });
    });
}

- (void)aowSharePhoto:(UIImage *)image {
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[image] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = self.view;
    sheet.popoverPresentationController.sourceRect = self.view.bounds;
    sheet.completionWithItemsHandler = ^(UIActivityType activity, BOOL completed, NSArray *items, NSError *error) {
        if (error) dispatch_async(dispatch_get_main_queue(), ^{ [self showMessage:error.localizedDescription]; });
    };
    [self presentViewController:sheet animated:YES completion:nil];
}

- (void)clearWallpaperCache:(id)sender {
    // ImageJob writes only pending.jpg here. Never traverse the imported photo library.
    int directory = open("/var/mobile/Library/AutoOnlineWallpaper", O_RDONLY | O_DIRECTORY | O_NOFOLLOW);
    int status = directory < 0 ? errno : 0;
    if (directory >= 0) {
        if (unlinkat(directory, "pending.jpg", 0) < 0) status = errno;
        close(directory);
    }
    if (status == ENOENT) [self showMessage:@"没有可清理的壁纸缓存。"];
    else if (status) [self showMessage:[NSString stringWithFormat:@"清理失败：%@", [NSError errorWithDomain:NSPOSIXErrorDomain code:status userInfo:nil].localizedDescription]];
    else [self showMessage:@"已清除壁纸缓存。"];
}
