#import <Foundation/Foundation.h>
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <os/log.h>
#ifndef APELIN_BUILD_ID
#define APELIN_BUILD_ID "unpackaged-probe"
#endif
static void AOWInspectShortcutsEnvironment(void) {
 os_log_t log=os_log_create("com.user.autoonlinewallpaper","shortcuts-probe");
 @try {
  Class databaseClass=NSClassFromString(@"WFDatabase");
  SEL selector=NSSelectorFromString(@"defaultDatabase");
  id database=[databaseClass respondsToSelector:selector]?((id(*)(id,SEL))objc_msgSend)(databaseClass,selector):nil;
  Class runner=NSClassFromString(@"WFShortcutsAppRunnerClient");
  os_log(log,"Shortcuts probe: databaseReady=%d appRunnerAvailable=%d appState=%ld",database!=nil,runner!=Nil,(long)UIApplication.sharedApplication.applicationState);
 } @catch(NSException *exception) {
  os_log_error(log,"Shortcuts probe exception: %{public}@",exception.name);
 }
}
__attribute__((constructor)) static void AOWShortcutsProbeLoad(void) {
 @autoreleasepool {
  if(![NSBundle.mainBundle.bundleIdentifier isEqualToString:@"com.apple.shortcuts"])return;
  os_log(os_log_create("com.user.autoonlinewallpaper","shortcuts-probe"),"ApelinLoaded build=%{public}s",APELIN_BUILD_ID);
  dispatch_async(dispatch_get_main_queue(),^{
   [NSNotificationCenter.defaultCenter addObserverForName:UIApplicationDidBecomeActiveNotification object:nil queue:NSOperationQueue.mainQueue usingBlock:^(NSNotification *note){ AOWInspectShortcutsEnvironment(); }];
   AOWInspectShortcutsEnvironment();
  });
 }
}
