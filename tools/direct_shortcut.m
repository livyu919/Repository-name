#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
int main(int argc,char **argv) { @autoreleasepool {
 if(argc!=2)return 2;
 alarm(10);
 if(!dlopen("/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit",RTLD_LAZY))return 3;
 @try {
 Class descriptorClass=NSClassFromString(@"WFWorkflowDatabaseRunDescriptor");
 SEL initializer=NSSelectorFromString(@"initWithName:");
 if(![descriptorClass instancesRespondToSelector:initializer])return 4;
 id descriptor=((id(*)(id,SEL,id))objc_msgSend)([descriptorClass alloc],initializer,@(argv[1]));
 printf("named run descriptor: %s\n",descriptor?"created":"nil");
 // Inspect the default request; do not submit it or guess enum meanings.
 id request=[NSClassFromString(@"WFWorkflowRunRequest") new];
 if(!request)return 7;
 SEL modeSelector=NSSelectorFromString(@"presentationMode");
 NSUInteger mode=((NSUInteger(*)(id,SEL))objc_msgSend)(request,modeSelector);
 printf("default request created; presentation mode: %lu\n",(unsigned long)mode);
 NSError *error=nil;
 NSData *archive=[NSKeyedArchiver archivedDataWithRootObject:descriptor requiringSecureCoding:YES error:&error];
 printf("descriptor secure encoding: %s\n",archive?"passed":"failed");
 return descriptor && archive?0:5;
 } @catch(NSException *e) { printf("exception: %s\n",e.name.UTF8String); return 6; }
} }
