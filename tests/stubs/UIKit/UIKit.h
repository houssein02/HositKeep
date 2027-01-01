
#ifndef HK_STUB_UIKIT
#define HK_STUB_UIKIT
#import <Foundation/Foundation.h>
@class UIView, UIViewController, UINavigationItem, UIWindow, UIWindowScene, UINavigationController, UITableView, UITableViewCell, UISwitch, UIBarButtonItem, UIColor, UIGestureRecognizer, UILongPressGestureRecognizer, UIApplication;
typedef NSInteger UITableViewStyle;
enum { UITableViewStyleInsetGrouped = 3 };
typedef NSInteger UITableViewCellStyle;
enum { UITableViewCellStyleSubtitle = 1 };
typedef NSInteger UITableViewCellSelectionStyle;
enum { UITableViewCellSelectionStyleNone = 0 };
typedef NSInteger UIBarButtonSystemItem;
typedef NSInteger UIBarButtonItemStyle;
enum { UIBarButtonItemStylePlain = 0 };
enum { UIBarButtonSystemItemDone = 0 };
typedef NSInteger UIModalPresentationStyle;
enum { UIModalPresentationPageSheet = 1 };
typedef NSInteger UIControlEvents;
enum { UIControlEventValueChanged = 1 << 12 };
typedef NSInteger UIGestureRecognizerState;
enum { UIGestureRecognizerStateBegan = 1 };
#define UITableViewAutomaticDimension (-1.0)
@interface UIResponder : NSObject
@end
@interface UIView : UIResponder
@property (nonatomic) CGRect frame;
@property (nonatomic, readonly) CGRect bounds;
@property (nonatomic, readonly) UIView *superview;
@property (nonatomic, readonly) NSArray<UIView *> *subviews;
@property (nonatomic, readonly) UIWindow *window;
@property (nonatomic, copy) NSString *accessibilityIdentifier;
- (instancetype)initWithFrame:(CGRect)frame;
- (void)addGestureRecognizer:(UIGestureRecognizer *)g;
- (void)didMoveToWindow;
@end
@interface UIWindow : UIView
@property (nonatomic, readonly) UIViewController *rootViewController;
@property (nonatomic, readonly) BOOL isKeyWindow;
@end
@interface UIScene : NSObject
@end
@interface UIWindowScene : UIScene
@property (nonatomic, readonly) NSArray<UIWindow *> *windows;
@end
extern NSString *const UIApplicationDidFinishLaunchingNotification;
extern NSString *const UIApplicationDidBecomeActiveNotification;
@interface UIApplication : UIResponder
+ (instancetype)sharedApplication;
@property (nonatomic, readonly) NSSet<UIScene *> *connectedScenes;
@end
@interface UIViewController : UIResponder
@property (nonatomic, copy) NSString *title;
@property (nonatomic, readonly) UIViewController *presentedViewController;
@property (nonatomic, readonly) UINavigationItem *navigationItem;
@property (nonatomic) UIModalPresentationStyle modalPresentationStyle;
- (void)viewDidLoad;
- (void)presentViewController:(UIViewController *)vc animated:(BOOL)a completion:(void (^)(void))c;
- (void)dismissViewControllerAnimated:(BOOL)a completion:(void (^)(void))c;
@end
@interface UINavigationController : UIViewController
@property (nonatomic, readonly) UIViewController *topViewController;
- (instancetype)initWithRootViewController:(UIViewController *)vc;
@end
@interface UINavigationItem : NSObject
@property (nonatomic, strong) UIBarButtonItem *rightBarButtonItem;
@property (nonatomic, strong) UIBarButtonItem *leftBarButtonItem;
@end
@interface UIBarButtonItem : NSObject
- (instancetype)initWithBarButtonSystemItem:(UIBarButtonSystemItem)item target:(id)t action:(SEL)a;
- (instancetype)initWithTitle:(NSString *)title style:(UIBarButtonItemStyle)style target:(id)t action:(SEL)a;
@property (nonatomic, copy) NSString *title;
@end
@interface UIPasteboard : NSObject
+ (instancetype)generalPasteboard;
@property (nonatomic, copy) NSString *string;
@end
@interface UIColor : NSObject
+ (instancetype)secondaryLabelColor;
@end
@interface UILabel : UIView
@property (nonatomic, copy) NSString *text;
@property (nonatomic) NSInteger numberOfLines;
@property (nonatomic, strong) UIColor *textColor;
@end
@interface UIControl : UIView
@property (nonatomic) NSInteger tag;
@property (nonatomic, copy) NSString *accessibilityLabel;
- (void)addTarget:(id)t action:(SEL)a forControlEvents:(UIControlEvents)e;
@end
@interface UISwitch : UIControl
@property (nonatomic, readonly, getter=isOn) BOOL on;
- (void)setOn:(BOOL)on animated:(BOOL)a;
@end
@interface UITableViewCell : UIView
@property (nonatomic, readonly) UILabel *textLabel;
@property (nonatomic, readonly) UILabel *detailTextLabel;
@property (nonatomic) UITableViewCellSelectionStyle selectionStyle;
@property (nonatomic, strong) UIView *accessoryView;
- (instancetype)initWithStyle:(UITableViewCellStyle)s reuseIdentifier:(NSString *)r;
@end
@interface UITableView : UIView
@property (nonatomic) double rowHeight;
@property (nonatomic) double estimatedRowHeight;
- (UITableViewCell *)dequeueReusableCellWithIdentifier:(NSString *)r;
@end
@protocol UITableViewDataSource <NSObject>
@end
@interface UITableViewController : UIViewController
@property (nonatomic, readonly) UITableView *tableView;
- (instancetype)initWithStyle:(UITableViewStyle)s;
- (NSInteger)numberOfSectionsInTableView:(UITableView *)t;
- (NSInteger)tableView:(UITableView *)t numberOfRowsInSection:(NSInteger)s;
- (NSString *)tableView:(UITableView *)t titleForHeaderInSection:(NSInteger)s;
- (NSString *)tableView:(UITableView *)t titleForFooterInSection:(NSInteger)s;
- (UITableViewCell *)tableView:(UITableView *)t cellForRowAtIndexPath:(NSIndexPath *)i;
@end
@interface UIGestureRecognizer : NSObject
@property (nonatomic, readonly) UIGestureRecognizerState state;
- (instancetype)initWithTarget:(id)t action:(SEL)a;
@end
@interface UILongPressGestureRecognizer : UIGestureRecognizer
@property (nonatomic) NSTimeInterval minimumPressDuration;
@end
#endif
