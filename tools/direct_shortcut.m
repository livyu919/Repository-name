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
 if(!descriptor || !archive)return 5;
 id client=[NSClassFromString(@"WFWorkflowRunnerClient") alloc];
 client=((id(*)(id,SEL,id,id))objc_msgSend)(client,NSSelectorFromString(@"initWithDescriptor:runRequest:"),descriptor,request);
 if(!client)return 8;
 __block BOOL finished=NO;
 __block int resultCode=9;
 void (^completion)(id)=^(id result) {
  SEL errorSelector=NSSelectorFromString(@"error");
  NSError *runError=[result respondsToSelector:errorSelector]?((id(*)(id,SEL))objc_msgSend)(result,errorSelector):nil;
  printf("completion class: %s; error: %s\n",result?object_getClassName(result):"nil",runError?runError.description.UTF8String:"none");
  resultCode=result && !runError?0:10; finished=YES;
 };
 setbuf(stdout,NULL);
 alarm(35);
 id token=((id(*)(id,SEL,id,id,id))objc_msgSend)(client,NSSelectorFromString(@"runWorkflowWithRequest:descriptor:completion:"),request,descriptor,completion);
 printf("request submitted; token: %s\n",token?object_getClassName(token):"nil");
 NSDate *deadline=[NSDate dateWithTimeIntervalSinceNow:25];
 while(!finished && deadline.timeIntervalSinceNow>0) [[NSRunLoop currentRunLoop] runUntilDate:[NSDate dateWithTimeIntervalSinceNow:0.1]];
 if(!finished)puts("completion timed out; execution outcome unknown");
 return resultCode;
 } @catch(NSException *e) { printf("exception: %s\n",e.name.UTF8String); return 6; }
} }
