#import "HKPreferences.h"

NSString *const HKPrefKeepEphemeralMessages   = @"hk.keepEphemeralMessages";
NSString *const HKPrefKeepViewOnceMedia       = @"hk.keepViewOnceMedia";
NSString *const HKPrefDisableScreenshotAlert  = @"hk.disableScreenshotAlert";
NSString *const HKPrefSafeMode                = @"hk.safeMode";
NSString *const HKPreferencesDidChangeNotification = @"HKPreferencesDidChangeNotification";

@interface HKPreferences ()
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, assign) BOOL cachedKeepEphemeral;
@property (nonatomic, assign) BOOL cachedKeepViewOnce;
@property (nonatomic, assign) BOOL cachedDisableScreenshot;
@property (nonatomic, assign) BOOL cachedSafeMode;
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
    // Les hooks sont appelés depuis les files de fond d'Instagram
    // (synchro à la connexion) : chargement protégé, une seule fois.
    @synchronized (self) {
    if (self.loaded) return;
    self.loaded = YES;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults registerDefaults:@{
        HKPrefKeepEphemeralMessages: @YES,
        HKPrefKeepViewOnceMedia: @YES,
        HKPrefDisableScreenshotAlert: @YES,
        HKPrefSafeMode: @YES,
    }];

    self.cachedKeepEphemeral     = [defaults boolForKey:HKPrefKeepEphemeralMessages];
    self.cachedKeepViewOnce      = [defaults boolForKey:HKPrefKeepViewOnceMedia];
    self.cachedDisableScreenshot = [defaults boolForKey:HKPrefDisableScreenshotAlert];
    self.cachedSafeMode          = [defaults boolForKey:HKPrefSafeMode];
    }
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

- (BOOL)safeMode {
    [self load];
    return self.cachedSafeMode;
}

- (BOOL)boolForKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  return self.cachedKeepEphemeral;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      return self.cachedKeepViewOnce;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) return self.cachedDisableScreenshot;
    if ([key isEqualToString:HKPrefSafeMode])               return self.cachedSafeMode;
    return [[NSUserDefaults standardUserDefaults] boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  self.cachedKeepEphemeral = value;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      self.cachedKeepViewOnce = value;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) self.cachedDisableScreenshot = value;
    if ([key isEqualToString:HKPrefSafeMode])               self.cachedSafeMode = value;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:value forKey:key];
    // No synchronize: iOS flushes defaults periodically, and the in-memory
    // cache above is authoritative for this process. Avoids disk writes
    // on every switch toggle.

    [[NSNotificationCenter defaultCenter]
        postNotificationName:HKPreferencesDidChangeNotification object:key];
}

@end
