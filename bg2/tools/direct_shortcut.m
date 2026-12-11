#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
@interface AOWRunObserver : NSObject
@property(atomic) BOOL finished;
@property(atomic) int resultCode;
@end
@implementation AOWRunObserver
- (void)workflowRunnerClient:(id)client didStartRunningWorkflowWithProgress:(id)progress { puts("delegate: started"); }
- (void)workflowRunnerClient:(id)client didFinishRunningWorkflowWithError:(NSError *)error cancelled:(BOOL)cancelled {
 printf("delegate: finished; cancelled=%d; error=%s\n",cancelled,error?error.description.UTF8String:"none");
 self.resultCode=error || cancelled?10:0; self.finished=YES;
}
- (void)workflowRunnerClient:(id)client didFinishRunningWorkflowWithOutput:(id)output error:(NSError *)error cancelled:(BOOL)cancelled {
 [self workflowRunnerClient:client didFinishRunningWorkflowWithError:error cancelled:cancelled];
}
- (void)workflowRunnerClient:(id)client didFinishRunningWorkflowWithAllResults:(id)results error:(NSError *)error cancelled:(BOOL)cancelled {
 [self workflowRunnerClient:client didFinishRunningWorkflowWithError:error cancelled:cancelled];
}
@end
int main(int argc,char **argv) { @autoreleasepool {
 if(argc!=2 && !(argc==3 && !strcmp(argv[2],"--run")))return 2;
 setbuf(stdout,NULL); alarm(35);
 if(!dlopen("/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit",RTLD_LAZY))return 3;
 @try {
 Class cls=NSClassFromString(@"WFWorkflowDatabaseRunDescriptor");
 SEL initializer=NSSelectorFromString(@"initWithName:");
 if(![cls instancesRespondToSelector:initializer])return 4;
 id descriptor=((id(*)(id,SEL,id))objc_msgSend)([cls alloc],initializer,@(argv[1]));
 id defaultRequest=[NSClassFromString(@"WFWorkflowRunRequest") new];
 NSUInteger mode=((NSUInteger(*)(id,SEL))objc_msgSend)(defaultRequest,NSSelectorFromString(@"presentationMode"));
 id request=((id(*)(id,SEL,id,NSUInteger))objc_msgSend)([NSClassFromString(@"WFWorkflowRunRequest") alloc],NSSelectorFromString(@"initWithInput:presentationMode:"),[NSClassFromString(@"WFContentCollection") new],mode);
 for(NSString *field in @[@"runSource",@"queueIdentifier",@"extensionResourceClasses",@"listenerEndpoints",@"parentBundleIdentifier",@"unableToDecodeInputError"]) {
  SEL getter=NSSelectorFromString(field);
  id before=((id(*)(id,SEL))objc_msgSend)(defaultRequest,getter);
  id after=((id(*)(id,SEL))objc_msgSend)(request,getter);
  printf("%s: default=%s explicit=%s\n",field.UTF8String,before?[[before description] UTF8String]:"nil",after?[[after description] UTF8String]:"nil");
 }
 if(!descriptor || !request)return 5;
 NSString * __unsafe_unretained *source=(NSString * __unsafe_unretained *)dlsym(RTLD_DEFAULT,"WFWorkflowRunSourceCommandLine");
 if(!source || !*source) { puts("command-line run source unavailable"); return 11; }
 ((void(*)(id,SEL,id))objc_msgSend)(request,NSSelectorFromString(@"setRunSource:"),*source);
 printf("using system command-line source: %s\n",[*source UTF8String]);
 AOWRunObserver *observer=[AOWRunObserver new]; observer.resultCode=9;
 id client=[NSClassFromString(@"WFWorkflowRunnerClient") alloc];
 client=((id(*)(id,SEL,id,id))objc_msgSend)(client,NSSelectorFromString(@"initWithDescriptor:runRequest:"),descriptor,request);
 if(!client)return 8;
 ((void(*)(id,SEL,id))objc_msgSend)(client,NSSelectorFromString(@"setDelegate:"),observer);
 puts("client and delegate constructed");
 if(argc==2) { puts("dry run: no shortcut started"); return 0; }
 ((void(*)(id,SEL))objc_msgSend)(client,NSSelectorFromString(@"start"));
 puts("start returned");
 NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:25];
 while(!observer.finished && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
 if(!observer.finished)puts("completion timed out; execution outcome unknown");
 return observer.resultCode;
 } @catch(NSException *e) { printf("exception: %s: %s\n",e.name.UTF8String,e.reason.UTF8String); return 6; }
} }
