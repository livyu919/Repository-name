#import <Foundation/Foundation.h>
#import <objc/runtime.h>
#import <dlfcn.h>
int main(int argc, char **argv) {
 @autoreleasepool {
  if (!dlopen("/System/Library/PrivateFrameworks/WorkflowKit.framework/WorkflowKit", RTLD_LAZY)) { puts("framework unavailable"); return 2; }
  if(argc==3 && !strcmp(argv[1],"--find")) {
   unsigned count=0; Class *classes=objc_copyClassList(&count);
   for(unsigned i=0;i<count;i++) {
    const char *name=class_getName(classes[i]);
    if(strstr(name,argv[2])) printf("%s [%s]\n",name,class_getImageName(classes[i]) ?: "unknown");
   }
   free(classes); return 0;
  }
  if(argc==3 && !strcmp(argv[1],"--protocol")) {
   Protocol *p=objc_getProtocol(argv[2]);
   printf("protocol %s: %s\n",argv[2],p?"present":"missing");
   if(!p)return 2;
   for(int required=0;required<2;required++) {
    unsigned count=0;
    struct objc_method_description *methods=protocol_copyMethodDescriptionList(p,required,YES,&count);
    for(unsigned i=0;i<count;i++)printf("%s %s\n",sel_getName(methods[i].name),methods[i].types);
    free(methods);
   }
   return 0;
  }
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
