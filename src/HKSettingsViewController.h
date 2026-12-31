#import <UIKit/UIKit.h>

NS_ASSUME_NONNULL_BEGIN

/// Settings screen of the tweak, presented modally inside Instagram.
/// Opened by long-pressing the profile tab button (bottom right).
/// One switch per feature: on = feature active, off = stock Instagram.
@interface HKSettingsViewController : UITableViewController

/// Presents the settings from the top-most view controller of `window`.
/// No-op (with a log line) if no presenter can be found, so a long press
/// can never crash Instagram.
+ (void)presentFromWindow:(nullable UIWindow *)window;

@end

NS_ASSUME_NONNULL_END
