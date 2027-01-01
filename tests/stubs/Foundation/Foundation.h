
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
static inline double CGRectGetHeight(CGRect r){return r.size.height;}
static inline CGRect CGRectMake(double x,double y,double w,double h){CGRect r; r.origin.x=x; r.origin.y=y; r.size.width=w; r.size.height=h; return r;}
#define CGRectZero ((CGRect){{0,0},{0,0}})
typedef void (^dispatch_block_t)(void);
typedef long dispatch_once_t;
static inline void dispatch_once(dispatch_once_t *p, dispatch_block_t b){ if(!*p){*p=1;b();} }
typedef long long dispatch_time_t;
typedef struct dispatch_queue_s *dispatch_queue_t;
#define DISPATCH_TIME_NOW 0
#define NSEC_PER_SEC 1000000000LL
dispatch_time_t dispatch_time(dispatch_time_t when, long long delta);
dispatch_queue_t dispatch_get_main_queue(void);
void dispatch_after(dispatch_time_t when, dispatch_queue_t queue, dispatch_block_t block);
#define NS_ASSUME_NONNULL_BEGIN
#define NS_ASSUME_NONNULL_END
#define NS_ENUM(_t,_n) enum _n; typedef enum _n _n; enum _n
@class NSString, NSArray, NSDictionary, NSNumber, NSNotificationCenter, NSUserDefaults, NSIndexPath, NSError, NSData, NSFileManager, NSFileHandle;
@protocol NSObject
@end
@interface NSObject <NSObject>
+ (Class)class;
- (BOOL)isKindOfClass:(Class)c;
- (BOOL)respondsToSelector:(SEL)s;
- (id)valueForKey:(NSString *)k;
- (NSString *)description;
+ (instancetype)alloc;
- (instancetype)init;
+ (instancetype)new;
@end
@interface NSString : NSObject
+ (instancetype)stringWithUTF8String:(const char *)s;
+ (instancetype)stringWithFormat:(NSString *)format, ...;
- (BOOL)isEqualToString:(NSString *)s;
- (BOOL)containsString:(NSString *)s;
- (NSString *)lowercaseString;
@property (readonly) NSUInteger length;
- (unsigned short)characterAtIndex:(NSUInteger)i;
- (BOOL)hasPrefix:(NSString *)s;
- (NSString *)stringByAppendingPathComponent:(NSString *)s;
- (NSString *)substringToIndex:(NSUInteger)i;
- (NSData *)dataUsingEncoding:(NSUInteger)e;
- (BOOL)writeToFile:(NSString *)p atomically:(BOOL)a encoding:(NSUInteger)e error:(NSError **)err;
@property (readonly) NSUInteger hash;
- (NSInteger)compare:(NSString *)s;
@property (readonly) const char *UTF8String;
@end
@interface NSNumber : NSObject
+ (instancetype)numberWithBool:(BOOL)v;
+ (instancetype)numberWithInt:(int)v;
@property (readonly) double doubleValue;
@end
@interface NSValue : NSObject
+ (instancetype)valueWithPointer:(const void *)pointer;
@property (readonly) void *pointerValue;
@end
@interface NSArray<__covariant ObjectType> : NSObject
@property (readonly) NSUInteger count;
- (ObjectType)objectAtIndexedSubscript:(NSUInteger)i;
- (NSUInteger)countByEnumeratingWithState:(void *)s objects:(id *)buf count:(NSUInteger)n;
+ (instancetype)arrayWithObjects:(const id *)objects count:(NSUInteger)count;
+ (instancetype)arrayWithArray:(NSArray *)a;
- (NSString *)componentsJoinedByString:(NSString *)sep;
- (NSArray *)sortedArrayUsingSelector:(SEL)s;
@end
@interface NSMutableArray<ObjectType> : NSArray<ObjectType>
+ (instancetype)array;
@property (readonly) ObjectType lastObject;
- (void)removeLastObject;
- (void)addObject:(ObjectType)o;
- (void)removeObject:(ObjectType)o;
@end
@interface NSDictionary<KeyType, ObjectType> : NSObject
+ (instancetype)dictionaryWithObjects:(const id *)objects forKeys:(const id *)keys count:(NSUInteger)count;
- (ObjectType)objectForKeyedSubscript:(KeyType)key;
- (NSArray *)allValues;
- (NSArray *)allKeys;
@end
@interface NSMutableDictionary<KeyType, ObjectType> : NSDictionary<KeyType, ObjectType>
+ (instancetype)dictionary;
- (void)setObject:(ObjectType)object forKeyedSubscript:(KeyType)key;
- (void)removeObjectForKey:(KeyType)key;
@end
@interface NSSet<ObjectType> : NSObject
@property (readonly) NSUInteger count;
- (NSUInteger)countByEnumeratingWithState:(void *)s objects:(id *)buf count:(NSUInteger)n;
@end
@interface NSMutableSet<ObjectType> : NSSet<ObjectType>
+ (instancetype)set;
- (void)addObject:(ObjectType)o;
- (BOOL)containsObject:(ObjectType)o;
@end
@interface NSDate : NSObject
+ (instancetype)distantFuture;
+ (instancetype)date;
@property (readonly) NSTimeInterval timeIntervalSince1970;
@end
@interface NSData : NSObject
- (BOOL)writeToFile:(NSString *)p atomically:(BOOL)a;
@end
@interface NSFileManager : NSObject
+ (instancetype)defaultManager;
- (BOOL)createDirectoryAtPath:(NSString *)p withIntermediateDirectories:(BOOL)i attributes:(NSDictionary *)a error:(NSError **)e;
@end
@interface NSFileHandle : NSObject
+ (instancetype)fileHandleForWritingAtPath:(NSString *)p;
- (void)seekToEndOfFile;
- (void)writeData:(NSData *)d;
- (void)closeFile;
@end
typedef NSUInteger NSSearchPathDirectory;
typedef NSUInteger NSSearchPathDomainMask;
enum { NSDocumentDirectory = 9, NSUserDomainMask = 1, NSUTF8StringEncoding = 4 };
NSArray *NSSearchPathForDirectoriesInDomains(NSSearchPathDirectory d, NSSearchPathDomainMask m, BOOL e);
NSString *NSTemporaryDirectory(void);
@interface NSIndexPath : NSObject
@property (readonly) NSInteger row;
@property (readonly) NSInteger section;
@end
@interface NSUserDefaults : NSObject
+ (instancetype)standardUserDefaults;
- (void)registerDefaults:(NSDictionary *)d;
- (id)objectForKey:(NSString *)k;
- (BOOL)boolForKey:(NSString *)k;
- (void)setBool:(BOOL)v forKey:(NSString *)k;
@end
@interface NSException : NSObject
@end
@interface NSError : NSObject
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
NSString *NSStringFromClass(Class cls);
NSString *NSStringFromSelector(SEL sel);
SEL NSSelectorFromString(NSString *s);
#endif
