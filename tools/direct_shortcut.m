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
 // Do not guess presentation-mode enum values or start a runner here.
 return descriptor?0:5;
 } @catch(NSException *e) { printf("exception: %s\n",e.name.UTF8String); return 6; }
} }
