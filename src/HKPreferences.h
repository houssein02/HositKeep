#import <Foundation/Foundation.h>

NS_ASSUME_NONNULL_BEGIN

/// Preference keys (stored in Instagram's own NSUserDefaults).
extern NSString *const HKPrefKeepEphemeralMessages;
extern NSString *const HKPrefKeepViewOnceMedia;
extern NSString *const HKPrefDisableScreenshotAlert;
extern NSString *const HKPrefSafeMode;
extern NSString *const HKPrefBlockViewingReceipts;
extern NSString *const HKPrefDisableViewOnceLimitations;
extern NSString *const HKPrefAllowEphemeralScreenshots;
extern NSString *const HKPrefShowMarkSeenButton;

/// Posted (object = key) whenever a switch changes, so hooks update instantly.
extern NSString *const HKPreferencesDidChangeNotification;

/// Central, cached access to the three feature switches.
/// Values are cached in memory: hooks never touch NSUserDefaults on the
/// hot path, which keeps scrolling / message rendering free of disk I/O
/// and avoids any battery cost when Instagram is idle.
@interface HKPreferences : NSObject

+ (instancetype)sharedPreferences;

/// Registers default values (all features ON) and loads the cache.
/// Safe to call several times; only the first call does work.
- (void)load;

- (BOOL)keepEphemeralMessages;
- (BOOL)keepViewOnceMedia;
- (BOOL)disableScreenshotAlert;
/// Mode sûr (défaut activé) : hooks seulement après connexion
/// (écran principal visible), classes exactes connues seulement,
/// pas de balayage générique large des classes Direct.
- (BOOL)safeMode;
/// Média éphémère (mêmes réglages que la photo RyukGram de Hosit).
- (BOOL)blockViewingReceipts;
- (BOOL)disableViewOnceLimitations;
- (BOOL)allowEphemeralScreenshots;
- (BOOL)showMarkSeenButton;

- (BOOL)boolForKey:(NSString *)key;
- (void)setBool:(BOOL)value forKey:(NSString *)key;

@end

NS_ASSUME_NONNULL_END
