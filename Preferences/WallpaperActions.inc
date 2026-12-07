- (void)viewDidLoad {
    [super viewDidLoad];
    UIBarButtonItem *item = [[UIBarButtonItem alloc] initWithTitle:@"一键注销" style:UIBarButtonItemStylePlain target:self action:@selector(aowRespring:)];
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
    static UIImage *(*currentHomeImage)(void);
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        void *framework = dlopen("/System/Library/PrivateFrameworks/SpringBoardUIServices.framework/SpringBoardUIServices", RTLD_LAZY | RTLD_LOCAL);
        if (framework) currentHomeImage = dlsym(framework, "SBSUIWallpaperGetCurrentHomeScreenImage");
    });
    UIImage *image = currentHomeImage ? currentHomeImage() : nil;
    if (![image isKindOfClass:UIImage.class] || image.size.width <= 0 || image.size.height <= 0) {
        [self showMessage:@"系统未能读取当前主屏幕壁纸。"];
        return;
    }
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
