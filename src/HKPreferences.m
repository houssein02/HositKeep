#import "HKPreferences.h"

NSString *const HKPrefKeepEphemeralMessages   = @"hk.keepEphemeralMessages";
NSString *const HKPrefKeepViewOnceMedia       = @"hk.keepViewOnceMedia";
NSString *const HKPrefDisableScreenshotAlert  = @"hk.disableScreenshotAlert";
NSString *const HKPrefSafeMode                = @"hk.safeMode";
NSString *const HKPrefBlockViewingReceipts       = @"hk.blockViewingReceipts";
NSString *const HKPrefDisableViewOnceLimitations = @"hk.disableViewOnceLimitations";
NSString *const HKPrefAllowEphemeralScreenshots  = @"hk.allowEphemeralScreenshots";
NSString *const HKPrefShowMarkSeenButton         = @"hk.showMarkSeenButton";
NSString *const HKPreferencesDidChangeNotification = @"HKPreferencesDidChangeNotification";

@interface HKPreferences ()
@property (nonatomic, assign) BOOL loaded;
@property (nonatomic, assign) BOOL cachedKeepEphemeral;
@property (nonatomic, assign) BOOL cachedKeepViewOnce;
@property (nonatomic, assign) BOOL cachedDisableScreenshot;
@property (nonatomic, assign) BOOL cachedSafeMode;
@property (nonatomic, assign) BOOL cachedBlockViewingReceipts;
@property (nonatomic, assign) BOOL cachedDisableViewOnceLimitations;
@property (nonatomic, assign) BOOL cachedAllowEphemeralScreenshots;
@property (nonatomic, assign) BOOL cachedShowMarkSeenButton;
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
    // Migration des anciens interrupteurs vers les réglages Média
    // éphémère, seulement si le nouveau réglage n'a jamais été touché.
    if (![defaults objectForKey:HKPrefDisableViewOnceLimitations] &&
        [defaults objectForKey:HKPrefKeepViewOnceMedia]) {
        [defaults setBool:[defaults boolForKey:HKPrefKeepViewOnceMedia]
                   forKey:HKPrefDisableViewOnceLimitations];
    }
    if (![defaults objectForKey:HKPrefAllowEphemeralScreenshots] &&
        [defaults objectForKey:HKPrefDisableScreenshotAlert]) {
        [defaults setBool:[defaults boolForKey:HKPrefDisableScreenshotAlert]
                   forKey:HKPrefAllowEphemeralScreenshots];
    }
    [defaults registerDefaults:@{
        HKPrefKeepEphemeralMessages: @YES,
        HKPrefKeepViewOnceMedia: @YES,
        HKPrefDisableScreenshotAlert: @YES,
        HKPrefSafeMode: @YES,
        HKPrefBlockViewingReceipts: @YES,
        HKPrefDisableViewOnceLimitations: @YES,
        HKPrefAllowEphemeralScreenshots: @YES,
        HKPrefShowMarkSeenButton: @YES,
    }];

    self.cachedKeepEphemeral     = [defaults boolForKey:HKPrefKeepEphemeralMessages];
    self.cachedKeepViewOnce      = [defaults boolForKey:HKPrefKeepViewOnceMedia];
    self.cachedDisableScreenshot = [defaults boolForKey:HKPrefDisableScreenshotAlert];
    self.cachedSafeMode          = [defaults boolForKey:HKPrefSafeMode];
    self.cachedBlockViewingReceipts = [defaults boolForKey:HKPrefBlockViewingReceipts];
    self.cachedDisableViewOnceLimitations = [defaults boolForKey:HKPrefDisableViewOnceLimitations];
    self.cachedAllowEphemeralScreenshots = [defaults boolForKey:HKPrefAllowEphemeralScreenshots];
    self.cachedShowMarkSeenButton = [defaults boolForKey:HKPrefShowMarkSeenButton];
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

- (BOOL)blockViewingReceipts {
    [self load];
    return self.cachedBlockViewingReceipts;
}

- (BOOL)disableViewOnceLimitations {
    [self load];
    return self.cachedDisableViewOnceLimitations;
}

- (BOOL)allowEphemeralScreenshots {
    [self load];
    return self.cachedAllowEphemeralScreenshots;
}

- (BOOL)showMarkSeenButton {
    [self load];
    return self.cachedShowMarkSeenButton;
}

- (BOOL)boolForKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  return self.cachedKeepEphemeral;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      return self.cachedKeepViewOnce;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) return self.cachedDisableScreenshot;
    if ([key isEqualToString:HKPrefSafeMode])               return self.cachedSafeMode;
    if ([key isEqualToString:HKPrefBlockViewingReceipts])  return self.cachedBlockViewingReceipts;
    if ([key isEqualToString:HKPrefDisableViewOnceLimitations]) return self.cachedDisableViewOnceLimitations;
    if ([key isEqualToString:HKPrefAllowEphemeralScreenshots]) return self.cachedAllowEphemeralScreenshots;
    if ([key isEqualToString:HKPrefShowMarkSeenButton])     return self.cachedShowMarkSeenButton;
    return [[NSUserDefaults standardUserDefaults] boolForKey:key];
}

- (void)setBool:(BOOL)value forKey:(NSString *)key {
    [self load];
    if ([key isEqualToString:HKPrefKeepEphemeralMessages])  self.cachedKeepEphemeral = value;
    if ([key isEqualToString:HKPrefKeepViewOnceMedia])      self.cachedKeepViewOnce = value;
    if ([key isEqualToString:HKPrefDisableScreenshotAlert]) self.cachedDisableScreenshot = value;
    if ([key isEqualToString:HKPrefSafeMode])               self.cachedSafeMode = value;
    if ([key isEqualToString:HKPrefBlockViewingReceipts])  self.cachedBlockViewingReceipts = value;
    if ([key isEqualToString:HKPrefDisableViewOnceLimitations]) self.cachedDisableViewOnceLimitations = value;
    if ([key isEqualToString:HKPrefAllowEphemeralScreenshots]) self.cachedAllowEphemeralScreenshots = value;
    if ([key isEqualToString:HKPrefShowMarkSeenButton])     self.cachedShowMarkSeenButton = value;
    // Anciens interrupteurs gardés synchronisés pour les hooks existants.
    if ([key isEqualToString:HKPrefDisableViewOnceLimitations]) self.cachedKeepViewOnce = value;
    if ([key isEqualToString:HKPrefAllowEphemeralScreenshots]) self.cachedDisableScreenshot = value;

    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:value forKey:key];
    // No synchronize: iOS flushes defaults periodically, and the in-memory
    // cache above is authoritative for this process. Avoids disk writes
    // on every switch toggle.

    [[NSNotificationCenter defaultCenter]
        postNotificationName:HKPreferencesDidChangeNotification object:key];
}

@end
