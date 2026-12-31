
#ifndef HK_STUB_RUNTIME
#define HK_STUB_RUNTIME
#import <Foundation/Foundation.h>
typedef struct objc_method *Method;
typedef id (*IMP)(id, SEL, ...);
Class objc_getClass(const char *name);
Class object_getClass(id object);
Method class_getInstanceMethod(Class cls, SEL name);
Method class_getClassMethod(Class cls, SEL name);
IMP method_getImplementation(Method method);
const char *method_getTypeEncoding(Method method);
IMP class_replaceMethod(Class cls, SEL name, IMP imp, const char *types);
BOOL class_addMethod(Class cls, SEL name, IMP imp, const char *types);
id objc_getAssociatedObject(id object, const void *key);
void objc_setAssociatedObject(id object, const void *key, id value, unsigned long policy);
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#endif
