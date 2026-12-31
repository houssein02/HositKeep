#import "HKPreferences.h"

NSString *const HKPrefKeepEphemeralMessages   = @"hk.keepEphemeralMessages";
NSString *const HKPrefKeepViewOnceMedia       = @"hk.keepViewOnceMedia";
NSString *const HKPrefDisableScreenshotAlert  = @"hk.disableScreenshotAlert";
NSString *const HKPreferencesDidChangeNotification = @"HKPreferencesDidChangeNotification";

@interface HKPreferences ()
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, assign) BOOL cachedKeepEphemeral;
@property (nonatomic, assign) BOOL cachedKeepViewOnce;
@property (nonatomic, assign) BOOL cachedDisableScreenshot;
@end

@implementation HKPreferences

+ (instancetype)sharedPreferences {
    static HKPreferences *shared = nil;
    static dispatch_once_t onceToken;
    dispatch_once(&onceToken, ^{
        shared = [[HKPreferences alloc] init];
    });
    return shared;
}

- (void)load {
    if (self.loaded) return;
    self.loaded = YES;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults registerDefaults:@{
        HKPrefKeepEphemeralMessages: @YES,
        HKPrefKeepViewOnceMedia: @YES,
        HKPrefDisableScreenshotAlert: @YES,
    }];

    self.cachedKeepEphemeral     = [defaults boolForKey:HKPrefKeepEphemeralMessages];
    self.cachedKeepViewOnce      = [defaults boolForKey:HKPrefKeepViewOnceMedia];
    self.cachedDisableScreenshot = [defaults boolForKey:HKPrefDisableScreenshotAlert];
}

- (BOOL)keepEphemeralMessages {
    [self load];
    return self.cachedKeepEphemeral;
}

- (BOOL)keepViewOnceMedia {
    [self load];
    return self.cachedKeepViewOnce;
}

- (BOOL)disableScreenshotAlert {
    [self load];
    return self.cachedDisableScreenshot;
}

- (BOOL)boolForKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  return self.cachedKeepEphemeral;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      return self.cachedKeepViewOnce;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) return self.cachedDisableScreenshot;
    return [[NSUserDefaults standardUserDefaults] boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  self.cachedKeepEphemeral = value;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      self.cachedKeepViewOnce = value;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) self.cachedDisableScreenshot = value;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:value forKey:key];
    // No synchronize: iOS flushes defaults periodically, and the in-memory
    // cache above is authoritative for this process. Avoids disk writes
    // on every switch toggle.

    [[NSNotificationCenter defaultCenter]
        postNotificationName:HKPreferencesDidChangeNotification object:key];
}

@end
