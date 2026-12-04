#import <Foundation/Foundation.h>
#import <objc/message.h>
#import <dlfcn.h>
#import <unistd.h>
int main(int argc,char **argv) { @autoreleasepool {
 if(argc!=2)return 2;
 alarm(15);
 if(!dlopen("/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit",RTLD_LAZY))return 3;
 @try {
 Class initialization=NSClassFromString(@"WFInitialization");
 SEL setup=NSSelectorFromString(@"initializeProcessWithDatabase:skipDeletingTemporaryFiles:");
 if([initialization respondsToSelector:setup]) {
  NSInteger status=((NSInteger(*)(id,SEL,BOOL,BOOL))objc_msgSend)(initialization,setup,YES,YES);
  printf("initialization status: %ld\n",(long)status);
 }
 Class cls=NSClassFromString(@"WFDatabase");
 SEL get=NSSelectorFromString(@"defaultDatabase"), find=NSSelectorFromString(@"uniqueVisibleReferenceForWorkflowName:");
 if(![cls respondsToSelector:get])return 4;
 id db=((id(*)(id,SEL))objc_msgSend)(cls,get);
 printf("default database: %s; lookup supported: %s\n",db?object_getClassName(db):"nil",[db respondsToSelector:find]?"yes":"no");
 if(![db respondsToSelector:find])return 5;
 id reference=((id(*)(id,SEL,id))objc_msgSend)(db,find,@(argv[1]));
 printf("matching reference: %s\n",reference?"found":"not found");
 return reference?0:6;
 } @catch(NSException *e) { printf("exception: %s\n",e.name.UTF8String);return 7; }
} }
