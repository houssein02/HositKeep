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
#import <stdlib.h>
#import <string.h>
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

// Registre des implémentations d'origine des classes découvertes par
// balayage (voir HKScanDirectClasses) : une entrée par classe+sélecteur,
// jamais partagée entre classes.
static NSMutableDictionary *hk_scanOriginals = nil;

static NSString *HKScanKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%@|%@",
            NSStringFromClass(cls), NSStringFromSelector(sel)];
}

static IMP HKScanOriginal(id self, SEL sel, BOOL classMethod) {
    Class cls = classMethod ? (Class)self : object_getClass(self);
    while (cls) {
        NSValue *value = hk_scanOriginals[HKScanKey(cls, sel)];
        if (value) return (IMP)[value pointerValue];
        cls = class_getSuperclass(cls);
    }
    return NULL;
}

// Hook une méthode seulement si elle est définie par la classe
// elle-même (pas héritée) : évite de hooker toutes les sous-classes.
static void HKSwizzleOwn(Class cls, SEL sel, IMP replacement, BOOL classMethod) {
    if (!cls || !sel || !replacement) return;
    if (!hk_scanOriginals) hk_scanOriginals = [NSMutableDictionary dictionary];
    NSString *key = HKScanKey(cls, sel);
    if (hk_scanOriginals[key]) return; // déjà installé, idempotent
    Class target = classMethod ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(target, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (sel_isEqual(method_getName(methods[i]), sel)) { found = methods[i]; break; }
    }
    if (!found) { free(methods); return; }
    IMP current = method_getImplementation(found);
    const char *types = method_getTypeEncoding(found);
    if (!current || current == replacement) { free(methods); return; }
    IMP previous = class_replaceMethod(target, sel, replacement, types);
    hk_scanOriginals[key] = [NSValue valueWithPointer:(void *)(previous ?: current)];
    free(methods);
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

// Versions "balayage" des trois hooks ci-dessus, pour les classes
// Direct chargées tardivement ou renommées : mêmes sélecteurs réels
// relevés dans SCInsta (removeItemWithMessageId:,
// removeMessageWithMessageId:, viewMode), implémentation d'origine
// retrouvée par classe dans le registre.
static id hk_scanRemove(id self, SEL _cmd, id messageId) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        messageId = nil;
    }
    IMP original = HKScanOriginal(self, _cmd, YES);
    if (!original) return nil;
    return ((id (*)(id, SEL, id))original)(self, _cmd, messageId);
}

static NSInteger hk_scanViewMode(id self, SEL _cmd) {
    IMP original = HKScanOriginal(self, _cmd, NO);
    NSInteger mode = original
        ? ((NSInteger (*)(id, SEL))original)(self, _cmd) : 0;
    if (mode == 0 && [[HKPreferences sharedPreferences] keepViewOnceMedia]) {
        return 1;
    }
    return mode;
}


// Chemins réels relevés dans Albrhi (public, testé Instagram 410/439/441,
// mentions 450.1/456) : la suppression arrive par les applicators Iris/cache
// ou par MDCoreDelta (MSYS), pas seulement par les fabriques SCInsta 418.
// Aucune source publique 460 fermée (RyukGram/Regram) ne donne ses classes.
static void HKDefuseThreadUpdates(id updates, NSInteger depth) {
    if (!updates || depth > 4) return;
    if ([updates isKindOfClass:[NSArray class]] ||
        [updates isKindOfClass:[NSSet class]]) {
        for (id element in updates) HKDefuseThreadUpdates(element, depth + 1);
        return;
    }
    if ([updates isKindOfClass:[NSDictionary class]]) {
        for (id element in [(NSDictionary *)updates allValues])
            HKDefuseThreadUpdates(element, depth + 1);
        return;
    }
    Class cls = object_getClass(updates);
    Ivar keysIvar = class_getInstanceVariable(cls, "_removeMessages_messageKeys");
    if (keysIvar) {
        id keys = object_getIvar(updates, keysIvar);
        if ([keys isKindOfClass:[NSArray class]] && [(NSArray *)keys count] > 0) {
            object_setIvarWithStrongDefault(updates, keysIvar, @[]);
        }
        return;
    }
    Ivar messageUpdate = class_getInstanceVariable(cls, "_messageUpdate");
    if (messageUpdate) {
        HKDefuseThreadUpdates(object_getIvar(updates, messageUpdate), depth + 1);
        return;
    }
    id nested = nil;
    @try { nested = [updates valueForKey:@"threadUpdates"]; } @catch (id e) {}
    if (nested && nested != updates) {
        HKDefuseThreadUpdates(nested, depth + 1);
        return;
    }
    BOOL followed = NO;
    unsigned int count = 0;
    Ivar *fields = class_copyIvarList(cls, &count);
    for (unsigned int i = 0; fields && i < count; i++) {
        const char *encoding = ivar_getTypeEncoding(fields[i]);
        if (!encoding || encoding[0] != '@') continue;
        if (!strstr(encoding, "MessageUpdate") && !strstr(encoding, "ThreadUpdate")) continue;
        followed = YES;
        HKDefuseThreadUpdates(object_getIvar(updates, fields[i]), depth + 1);
    }
    if (fields) free(fields);
    if (followed) return;
    unsigned int methodCount = 0;
    Method *methods = class_copyMethodList(cls, &methodCount);
    for (unsigned int i = 0; methods && i < methodCount; i++) {
        SEL selector = method_getName(methods[i]);
        NSString *name = NSStringFromSelector(selector);
        if ([name containsString:@":"]) continue;
        if (![name containsString:@"pdate"]) continue;
        char *returnType = method_copyReturnType(methods[i]);
        BOOL returnsObject = returnType && returnType[0] == '@';
        free(returnType);
        if (!returnsObject) continue;
        id value = nil;
        IMP imp = method_getImplementation(methods[i]);
        @try { value = ((id (*)(id, SEL))imp)(updates, selector); } @catch (id e) {}
        if (value && value != updates) HKDefuseThreadUpdates(value, depth + 1);
    }
    if (methods) free(methods);
}

static void hk_apply1(id self, SEL _cmd, id updates) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages])
        HKDefuseThreadUpdates(updates, 0);
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id))original)(self, _cmd, updates);
}
static void hk_apply2(id self, SEL _cmd, id updates, id second) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages])
        HKDefuseThreadUpdates(updates, 0);
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id, id))original)(self, _cmd, updates, second);
}
static void hk_apply3(id self, SEL _cmd, id updates, id second, id third) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages])
        HKDefuseThreadUpdates(updates, 0);
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id, id, id))original)(self, _cmd, updates, second, third);
}
static void hk_mdCoreMatch(id self, SEL _cmd, id addMessage, id deleteThread,
                           id createReaction, id deleteMessage, id deleteReaction) {
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) return;
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages] && deleteMessage) {
        void (^swallow)(id) = ^(id delta) { (void)delta; };
        ((void (*)(id, SEL, id, id, id, id, id))original)(
            self, _cmd, addMessage, deleteThread, createReaction, swallow, deleteReaction);
        return;
    }
    ((void (*)(id, SEL, id, id, id, id, id))original)(
        self, _cmd, addMessage, deleteThread, createReaction, deleteMessage, deleteReaction);
}

// Cause probable de l'échec chez Hosit : les classes Direct
// d'Instagram sont chargées à la demande, après le lancement. Les
// hooks posés au constructeur et à DidFinishLaunching ne les
// trouvaient pas encore, donc rien n'était hooké. On balaie donc les
// classes déjà chargées à chaque réessai, et on hooke toute classe
// Direct qui définit elle-même un des sélecteurs réels ci-dessus.
static void HKScanDirectClasses(void) {
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    if (!classes) return;
    SEL removeItem = @selector(removeItemWithMessageId:);
    SEL removeMessage = @selector(removeMessageWithMessageId:);
    SEL viewMode = @selector(viewMode);
    for (unsigned int i = 0; i < count; i++) {
        const char *name = class_getName(classes[i]);
        if (!name) continue;
        if (strcmp(name, "MDCoreDelta") == 0) {
            HKSwizzleOwn(classes[i],
                @selector(matchAddMessageDelta:deleteThreadDelta:createReactionDelta:deleteMessageDelta:deleteReactionDelta:),
                (IMP)hk_mdCoreMatch, NO);
            continue;
        }
        if (!strstr(name, "Direct")) continue;
        HKSwizzleOwn(classes[i], removeItem, (IMP)hk_scanRemove, YES);
        HKSwizzleOwn(classes[i], removeMessage, (IMP)hk_scanRemove, YES);
        if (strstr(name, "VisualMessage") ||
            strstr(name, "PublishedMessageVisualMediaInfo")) {
            HKSwizzleOwn(classes[i], viewMode, (IMP)hk_scanViewMode, NO);
        }
        if (strstr(name, "DirectRealtimeIrisDeltaApplicator") ||
            strstr(name, "DirectCacheUpdatesApplicator")) {
            HKSwizzleOwn(classes[i], @selector(_applyThreadUpdates:),
                         (IMP)hk_apply1, NO);
            HKSwizzleOwn(classes[i], @selector(_applyThreadUpdates:appliedInMemoryBlock:),
                         (IMP)hk_apply2, NO);
            HKSwizzleOwn(classes[i], @selector(_applyThreadUpdates:completion:),
                         (IMP)hk_apply2, NO);
            HKSwizzleOwn(classes[i], @selector(_applyThreadUpdates:completion:userAccess:),
                         (IMP)hk_apply3, NO);
        }
    }
    free(classes);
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
    HKScanDirectClasses();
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
    HKSwizzleOwn(HKClass(@"IGDirectPublishedMessageVisualMediaInfo"),
                 @selector(viewMode), (IMP)hk_scanViewMode, NO);
    HKSwizzleOwn(HKClass(@"MDCoreDelta"),
        @selector(matchAddMessageDelta:deleteThreadDelta:createReactionDelta:deleteMessageDelta:deleteReactionDelta:),
        (IMP)hk_mdCoreMatch, NO);
    for (NSString *applicator in @[@"IGDirectRealtimeIrisDeltaApplicator",
                                   @"IGDirectCacheUpdatesApplicator"]) {
        Class cls = HKClass(applicator);
        HKSwizzleOwn(cls, @selector(_applyThreadUpdates:), (IMP)hk_apply1, NO);
        HKSwizzleOwn(cls, @selector(_applyThreadUpdates:appliedInMemoryBlock:), (IMP)hk_apply2, NO);
        HKSwizzleOwn(cls, @selector(_applyThreadUpdates:completion:), (IMP)hk_apply2, NO);
        HKSwizzleOwn(cls, @selector(_applyThreadUpdates:completion:userAccess:), (IMP)hk_apply3, NO);
    }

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
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            HKInstallHooks();
                        }];
        // Réessais : les classes Direct se chargent à la demande,
        // souvent quand Hosit ouvre ses messages, bien après le
        // lancement. Chaque retour au premier plan et quelques
        // réessais uniques différés re-balaient les classes.
        // Idempotent : rien n'est réinstallé deux fois.
        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            HKInstallHooks();
                        }];
        for (NSNumber *delay in @[@2, @5, @15, @45]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                               HKInstallHooks();
                           });
        }
    }
}
