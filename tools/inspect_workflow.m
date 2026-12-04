#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
int main(int argc, char **argv) {
 @autoreleasepool {
  if (!dlopen("/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit", RTLD_LAZY)) { puts("framework unavailable"); return 2; }
  for (int i=1;i<argc;i++) {
   Class cls=NSClassFromString(@(argv[i]));
   printf("CLASS %s %s\n",argv[i],cls?"present":"missing");
   if (!cls) continue;
   for(int meta=0;meta<2;meta++) {
    unsigned count=0; Method *methods=class_copyMethodList(meta?object_getClass(cls):cls,&count);
    for(unsigned n=0;n<count;n++) printf("%c %s %s\n",meta?'+':'-',sel_getName(method_getName(methods[n])),method_getTypeEncoding(methods[n]));
    free(methods);
   }
  }
 }
 return 0;
}
