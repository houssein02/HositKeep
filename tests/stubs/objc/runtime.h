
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
Class class_getSuperclass(Class cls);
const char *class_getName(Class cls);
Class *objc_copyClassList(unsigned int *outCount);
Method *class_copyMethodList(Class cls, unsigned int *outCount);
SEL method_getName(Method method);
BOOL sel_isEqual(SEL lhs, SEL rhs);
typedef struct objc_ivar *Ivar;
Ivar class_getInstanceVariable(Class cls, const char *name);
id object_getIvar(id object, Ivar ivar);
void object_setIvarWithStrongDefault(id object, Ivar ivar, id value);
Ivar *class_copyIvarList(Class cls, unsigned int *outCount);
const char *ivar_getTypeEncoding(Ivar ivar);
const char *ivar_getName(Ivar ivar);
ptrdiff_t ivar_getOffset(Ivar ivar);
char *method_copyReturnType(Method method);
char *method_copyArgumentType(Method method, unsigned int index);
id objc_getAssociatedObject(id object, const void *key);
void objc_setAssociatedObject(id object, const void *key, id value, unsigned long policy);
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#endif
