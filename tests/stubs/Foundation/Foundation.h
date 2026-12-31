
#ifndef HK_STUB_FOUNDATION
#define HK_STUB_FOUNDATION
#include <stddef.h>
#include <stdbool.h>
typedef signed char BOOL;
#define YES ((BOOL)1)
#define NO ((BOOL)0)
typedef long NSInteger;
typedef unsigned long NSUInteger;
typedef double NSTimeInterval;
typedef double CGFloat;
typedef struct { double x, y; } CGPoint;
typedef struct { double width, height; } CGSize;
typedef struct { CGPoint origin; CGSize size; } CGRect;
static inline double CGRectGetWidth(CGRect r){return r.size.width;}
static inline double CGRectGetMidX(CGRect r){return r.origin.x+r.size.width/2;}
#define CGRectZero ((CGRect){{0,0},{0,0}})
typedef void (^dispatch_block_t)(void);
typedef long dispatch_once_t;
static inline void dispatch_once(dispatch_once_t *p, dispatch_block_t b){ if(!*p){*p=1;b();} }
#define NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_END
#define NS_ENUM(_t,_n) enum _n; typedef enum _n _n; enum _n
@class NSString, NSArray, NSDictionary, NSNumber, NSNotificationCenter, NSUserDefaults, NSIndexPath;
@protocol NSObject
@end
@interface NSObject <NSObject>
+ (Class)class;
- (BOOL)isKindOfClass:(Class)c;
+ (instancetype)alloc;
- (instancetype)init;
+ (instancetype)new;
@end
@interface NSString : NSObject
+ (instancetype)stringWithUTF8String:(const char *)s;
- (BOOL)isEqualToString:(NSString *)s;
- (BOOL)containsString:(NSString *)s;
@property (readonly) const char *UTF8String;
@end
@interface NSNumber : NSObject
+ (instancetype)numberWithBool:(BOOL)v;
@end
@interface NSArray<__covariant ObjectType> : NSObject
@property (readonly) NSUInteger count;
- (ObjectType)objectAtIndexedSubscript:(NSUInteger)i;
- (NSUInteger)countByEnumeratingWithState:(void *)s objects:(id *)buf count:(NSUInteger)n;
+ (instancetype)arrayWithObjects:(const id *)objects count:(NSUInteger)count;
@end
@interface NSMutableArray<ObjectType> : NSArray<ObjectType>
@end
@interface NSDictionary<KeyType, ObjectType> : NSObject
+ (instancetype)dictionaryWithObjects:(const id *)objects forKeys:(const id *)keys count:(NSUInteger)count;
@end
@interface NSSet<ObjectType> : NSObject
@property (readonly) NSUInteger count;
- (NSUInteger)countByEnumeratingWithState:(void *)s objects:(id *)buf count:(NSUInteger)n;
@end
@interface NSIndexPath : NSObject
@property (readonly) NSInteger row;
@property (readonly) NSInteger section;
@end
@interface NSUserDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (void)registerDefaults:(NSDictionary *)d;
- (BOOL)boolForKey:(NSString *)k;
- (void)setBool:(BOOL)v forKey:(NSString *)k;
@end
@interface NSNotification : NSObject
@end
@interface NSNotificationCenter : NSObject
+ (instancetype)defaultCenter;
- (void)postNotificationName:(NSString *)n object:(id)o;
- (id)addObserverForName:(NSString *)n object:(id)o queue:(id)q usingBlock:(void (^)(NSNotification *))b;
@end
void NSLog(NSString *format, ...);
#ifndef nil
#define nil ((id)0)
#endif
#ifndef Nil
#define Nil ((Class)0)
#endif
typedef struct objc_class *Class;
typedef struct objc_selector *SEL;
SEL sel_registerName(const char *);
#endif
