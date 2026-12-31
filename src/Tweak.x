// HositKeep — tweak Instagram de Hosit.
//
// 1. Messages éphémères gardés sans disparaître pour lui
// 2. Photos et vidéos vue unique gardées
// 3. Sans alerte capture d'écran
// Réglages : appui long sur le bouton profil en bas à droite.
//
// IMPORTANT — aucun CydiaSubstrate / Logos :
// la version précédente était fabriquée comme un tweak Theos classique,
// donc la dylib dépendait de
// /Library/Frameworks/CydiaSubstrate.framework/CydiaSubstrate.
// Injectée dans une application sans jailbreak (GBox + RyukGram), ce
// fichier n'existe pas : dyld refuse de charger la dylib et Instagram
// se ferme tout de suite à l'ouverture. Ici, les hooks sont installés
// uniquement avec le runtime Objective-C d'Apple (échange
// d'implémentations), sans aucune dépendance externe.
//
// Hooks défensifs : chaque hook n'est installé que si la classe ET la
// méthode existent dans la version d'Instagram installée. Si Instagram
// renomme une classe ou une méthode, la fonction correspondante reste
// inactive au lieu de faire planter l'application. Rien de lourd au
// lancement : pas de lecture des réglages, pas de réseau, pas de timer.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "HKPreferences.h"
#import "HKSettingsViewController.h"

#pragma mark - Installation défensive des hooks (runtime ObjC, sans substrate)

// Remplace l'implémentation de `sel` sur `cls` par `replacement` et
// conserve l'implémentation d'origine dans `*original` pour pouvoir
// l'appeler. Ne fait rien (et retourne NO) si la classe ou la méthode
// n'existe pas. Idempotent : un second appel ne réinstalle rien.
static BOOL HKSwizzle(Class cls, SEL sel, IMP replacement, IMP *original,
                      BOOL classMethod) {
    if (!cls || !sel || !replacement || !original) return NO;
    if (*original) return YES; // déjà installé
    Method method = classMethod ? class_getClassMethod(cls, sel)
                                : class_getInstanceMethod(cls, sel);
    if (!method) return NO;
    IMP current = method_getImplementation(method);
    if (!current || current == replacement) return NO;
    Class target = classMethod ? object_getClass(cls) : cls;
    IMP previous = class_replaceMethod(target, sel, replacement,
                                       method_getTypeEncoding(method));
    *original = previous ?: current;
    return YES;
}

static Class HKClass(NSString *name) {
    return objc_getClass(name.UTF8String);
}

#pragma mark - 1. Messages éphémères / supprimés gardés

// Quand un message éphémère expire, ou quand l'autre le supprime,
// Instagram reçoit un "delta" de suppression et retire le message de
// l'écran. En annulant l'identifiant passé à ces deux fabriques, le
// delta ne correspond plus à aucun message : le message reste affiché
// pour Hosit. Classes relevées dans les sources publiques actuelles
// (SCInsta, testé Instagram 418.2.0).
static IMP hk_orig_removeItemWithMessageId = NULL;
static id hk_removeItemWithMessageId(id self, SEL _cmd, id messageId) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        messageId = nil;
    }
    if (!hk_orig_removeItemWithMessageId) return nil;
    return ((id (*)(id, SEL, id))hk_orig_removeItemWithMessageId)(self, _cmd, messageId);
}

static IMP hk_orig_removeMessageWithMessageId = NULL;
static id hk_removeMessageWithMessageId(id self, SEL _cmd, id messageId) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        messageId = nil;
    }
    if (!hk_orig_removeMessageWithMessageId) return nil;
    return ((id (*)(id, SEL, id))hk_orig_removeMessageWithMessageId)(self, _cmd, messageId);
}

#pragma mark - 2. Photos et vidéos vue unique gardées

// viewMode : 0 = vue unique, 1 = rejouable. Forcer 1 rend le média
// rejouable et empêche sa disparition après la première ouverture.
static IMP hk_orig_viewMode = NULL;
static NSInteger hk_viewMode(id self, SEL _cmd) {
    NSInteger mode = hk_orig_viewMode
        ? ((NSInteger (*)(id, SEL))hk_orig_viewMode)(self, _cmd) : 0;
    if (mode == 0 && [[HKPreferences sharedPreferences] keepViewOnceMedia]) {
        return 1;
    }
    return mode;
}

#pragma mark - 3. Sans alerte capture d'écran

// Blocage anti-capture sur les médias visuels.
static IMP hk_orig_setShouldBlockScreenshot = NULL;
static void hk_setShouldBlockScreenshot(id self, SEL _cmd, BOOL block, id viewModel) {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) {
        block = NO;
    }
    if (hk_orig_setShouldBlockScreenshot) {
        ((void (*)(id, SEL, BOOL, id))hk_orig_setShouldBlockScreenshot)(self, _cmd, block, viewModel);
    }
}

// Journalisation / détection de capture sur les messages visuels.
// Une implémentation d'origine par classe : jamais partagée.
#define HK_SCREENSHOT_DETECT_HOOK(NAME)                                     \
    static IMP hk_orig_##NAME = NULL;                                       \
    static id hk_##NAME(id self, SEL _cmd, id controller, id message,       \
                        NSInteger index) {                                  \
        if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) {   \
            return nil;                                                     \
        }                                                                   \
        if (!hk_orig_##NAME) return nil;                                    \
        return ((id (*)(id, SEL, id, id, NSInteger))hk_orig_##NAME)(        \
            self, _cmd, controller, message, index);                        \
    }

HK_SCREENSHOT_DETECT_HOOK(detectScreenshotSession)
HK_SCREENSHOT_DETECT_HOOK(detectScreenshotReplay)
HK_SCREENSHOT_DETECT_HOOK(detectScreenshotReport)

static IMP hk_orig_screenshotLoggerInit = NULL;
__attribute__((ns_returns_retained))
static id hk_screenshotLoggerInit(id self, SEL _cmd, id session, NSInteger entryPoint) {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    if (!hk_orig_screenshotLoggerInit) return nil;
    return ((id (*)(id, SEL, id, NSInteger))hk_orig_screenshotLoggerInit)(self, _cmd, session, entryPoint);
}

// Observateur générique de captures.
static IMP hk_orig_screenshotObserverInit = NULL;
__attribute__((ns_returns_retained))
static id hk_screenshotObserverInit(id self, SEL _cmd, id controller) {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    if (!hk_orig_screenshotObserverInit) return nil;
    return ((id (*)(id, SEL, id))hk_orig_screenshotObserverInit)(self, _cmd, controller);
}

#define HK_SCREENSHOT_SEEN_HOOKS(NAME)                                      \
    static IMP hk_orig_##NAME##Taken = NULL;                                \
    static void hk_##NAME##Taken(id self, SEL _cmd, id observer) {          \
        if (![[HKPreferences sharedPreferences] disableScreenshotAlert] &&   \
            hk_orig_##NAME##Taken) {                                        \
            ((void (*)(id, SEL, id))hk_orig_##NAME##Taken)(self, _cmd, observer); \
        }                                                                   \
    }                                                                       \
    static IMP hk_orig_##NAME##Active = NULL;                               \
    static void hk_##NAME##Active(id self, SEL _cmd, id observer,           \
                                  NSInteger event) {                        \
        if (![[HKPreferences sharedPreferences] disableScreenshotAlert] &&   \
            hk_orig_##NAME##Active) {                                       \
            ((void (*)(id, SEL, id, NSInteger))hk_orig_##NAME##Active)(     \
                self, _cmd, observer, event);                               \
        }                                                                   \
    }

HK_SCREENSHOT_SEEN_HOOKS(mediaViewer)
HK_SCREENSHOT_SEEN_HOOKS(storyViewer)
HK_SCREENSHOT_SEEN_HOOKS(visualMessageViewer)

#pragma mark - Réglages : appui long bouton profil (bas à droite)

static const void *kHKLongPressInstalledKey = &kHKLongPressInstalledKey;
static IMP hk_orig_tabBarDidMoveToWindow = NULL;
static BOOL hk_settingsEntryInstalled = NO;

static void hk_handleLongPress(UIView *self, SEL _cmd,
                               UILongPressGestureRecognizer *sender) {
    if (sender.state != UIGestureRecognizerStateBegan) return;
    [HKSettingsViewController presentFromWindow:self.window];
}

static void hk_tabBarDidMoveToWindow(UIView *self, SEL _cmd) {
    if (hk_orig_tabBarDidMoveToWindow) {
        ((void (*)(id, SEL))hk_orig_tabBarDidMoveToWindow)(self, _cmd);
    }
    if (!self.window) return;
    if (objc_getAssociatedObject(self, kHKLongPressInstalledKey)) return;

    // Bouton profil : identifiant d'accessibilité quand il existe,
    // sinon bouton le plus à droite de la barre d'onglets.
    NSString *identifier = self.accessibilityIdentifier ?: @"";
    BOOL isProfile = [identifier containsString:@"profile"];
    if (!isProfile && self.superview) {
        CGFloat width = CGRectGetWidth(self.superview.bounds);
        CGFloat centerX = CGRectGetMidX(self.frame);
        isProfile = (width > 0 && centerX > width * 0.8);
    }
    if (!isProfile) return;

    UILongPressGestureRecognizer *longPress =
        [[UILongPressGestureRecognizer alloc] initWithTarget:self
                                                      action:@selector(hk_handleLongPress:)];
    longPress.minimumPressDuration = 0.5;
    // L'appui court normal (ouvrir le profil) reste inchangé :
    // le geste long ne se déclenche qu'après 0,5 s maintenue.
    [self addGestureRecognizer:longPress];
    objc_setAssociatedObject(self, kHKLongPressInstalledKey, @YES,
                             OBJC_ASSOCIATION_RETAIN_NONATOMIC);
}

#pragma mark - Démarrage

static void HKInstallHooks(void) {
    HKSwizzle(HKClass(@"IGDirectRealtimeIrisThreadDelta"),
              @selector(removeItemWithMessageId:),
              (IMP)hk_removeItemWithMessageId,
              &hk_orig_removeItemWithMessageId, YES);
    HKSwizzle(HKClass(@"IGDirectMessageUpdate"),
              @selector(removeMessageWithMessageId:),
              (IMP)hk_removeMessageWithMessageId,
              &hk_orig_removeMessageWithMessageId, YES);

    HKSwizzle(HKClass(@"IGDirectVisualMessage"),
              @selector(viewMode),
              (IMP)hk_viewMode, &hk_orig_viewMode, NO);

    HKSwizzle(HKClass(@"IGStoryViewerContainerView"),
              @selector(setShouldBlockScreenshot:viewModel:),
              (IMP)hk_setShouldBlockScreenshot,
              &hk_orig_setShouldBlockScreenshot, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageViewerSession"),
              @selector(visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:),
              (IMP)hk_detectScreenshotSession, &hk_orig_detectScreenshotSession, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageReplayService"),
              @selector(visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:),
              (IMP)hk_detectScreenshotReplay, &hk_orig_detectScreenshotReplay, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageReportService"),
              @selector(visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:),
              (IMP)hk_detectScreenshotReport, &hk_orig_detectScreenshotReport, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageScreenshotSafetyLogger"),
              @selector(initWithUserSession:entryPoint:),
              (IMP)hk_screenshotLoggerInit, &hk_orig_screenshotLoggerInit, NO);
    HKSwizzle(HKClass(@"IGScreenshotObserver"),
              @selector(initForController:),
              (IMP)hk_screenshotObserverInit, &hk_orig_screenshotObserverInit, NO);

    SEL takenSel = @selector(screenshotObserverDidSeeScreenshotTaken:);
    SEL activeSel = @selector(screenshotObserverDidSeeActiveScreenCapture:event:);
    HKSwizzle(HKClass(@"IGDirectMediaViewerViewController"), takenSel,
              (IMP)hk_mediaViewerTaken, &hk_orig_mediaViewerTaken, NO);
    HKSwizzle(HKClass(@"IGDirectMediaViewerViewController"), activeSel,
              (IMP)hk_mediaViewerActive, &hk_orig_mediaViewerActive, NO);
    HKSwizzle(HKClass(@"IGStoryViewerViewController"), takenSel,
              (IMP)hk_storyViewerTaken, &hk_orig_storyViewerTaken, NO);
    HKSwizzle(HKClass(@"IGStoryViewerViewController"), activeSel,
              (IMP)hk_storyViewerActive, &hk_orig_storyViewerActive, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageViewerController"), takenSel,
              (IMP)hk_visualMessageViewerTaken, &hk_orig_visualMessageViewerTaken, NO);
    HKSwizzle(HKClass(@"IGDirectVisualMessageViewerController"), activeSel,
              (IMP)hk_visualMessageViewerActive, &hk_orig_visualMessageViewerActive, NO);

    if (!hk_settingsEntryInstalled) {
        Class tabBarButton = HKClass(@"IGTabBarButton");
        if (tabBarButton) {
            // Méthode d'appui long ajoutée à la classe, puis hook
            // didMoveToWindow pour l'installer sur le bouton profil.
            if (!class_getInstanceMethod(tabBarButton, @selector(hk_handleLongPress:))) {
                class_addMethod(tabBarButton, @selector(hk_handleLongPress:),
                                (IMP)hk_handleLongPress, "v@:@");
            }
            hk_settingsEntryInstalled =
                HKSwizzle(tabBarButton, @selector(didMoveToWindow),
                          (IMP)hk_tabBarDidMoveToWindow,
                          &hk_orig_tabBarDidMoveToWindow, NO);
        }
    }
}

// Constructeur de la dylib : le minimum vital. On installe les hooks
// dont les classes sont déjà chargées, puis on réessaie une fois
// l'application lancée pour les classes chargées plus tard. Aucune
// lecture de réglages ni d'interface ici : rien qui puisse planter
// le démarrage.
__attribute__((constructor))
static void HKConstructor(void) {
    @autoreleasepool {
        HKInstallHooks();
        [[NSNotificationCenter defaultCenter]
            addObserverForName:UIApplicationDidFinishLaunchingNotification
                        object:nil
                         queue:nil
                    usingBlock:^(NSNotification *note) {
                        HKInstallHooks();
                    }];
    }
}
