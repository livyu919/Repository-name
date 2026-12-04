#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
int main(void){ @autoreleasepool {
 dlopen("/System/Library/Frameworks/CoreServices.framework/CoreServices",RTLD_LAZY);
 Class c=NSClassFromString(@"LSApplicationProxy");
 SEL s=NSSelectorFromString(@"applicationProxyForIdentifier:");
 if(![c respondsToSelector:s])return 2;
 id proxy=((id(*)(id,SEL,id))objc_msgSend)(c,s,@"com.apple.shortcuts");
 s=NSSelectorFromString(@"bundleURL");
 if(![proxy respondsToSelector:s])return 3;
 NSURL *url=((id(*)(id,SEL))objc_msgSend)(proxy,s);
 NSDictionary *info=[NSDictionary dictionaryWithContentsOfURL:[url URLByAppendingPathComponent:@"Info.plist"]];
 if(!info)return 4;
 for(NSString *key in @[@"CFBundleIdentifier",@"CFBundleExecutable",@"UIBackgroundModes",@"BGTaskSchedulerPermittedIdentifiers"])printf("%s: %s\n",key.UTF8String,[[info[key] description] UTF8String] ?: "absent");
 } return 0; }
