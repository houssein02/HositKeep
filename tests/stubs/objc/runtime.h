
#ifndef HK_STUB_RUNTIME
#define HK_STUB_RUNTIME
#import <Foundation/Foundation.h>
Class objc_getClass(const char *name);
id objc_getAssociatedObject(id object, const void *key);
void objc_setAssociatedObject(id object, const void *key, id value, unsigned long policy);
#define OBJC_ASSOCIATION_RETAIN_NONATOMIC 1
#endif
