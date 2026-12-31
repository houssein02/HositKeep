// HositKeep — tweak Instagram de Hosit.
//
// 1. Messages éphémères gardés sans disparaître pour lui
// 2. Photos et vidéos vue unique gardées
// 3. Sans alerte capture d'écran
// Réglages : appui long sur le bouton profil en bas à droite.
//
// Hooks défensifs : chaque groupe n'est installé que si la classe visée
// existe dans la version d'Instagram installée. Si Instagram renomme une
// classe, la fonction correspondante s'arrête proprement au lieu de
// faire planter l'application. Aucun timer, aucun réseau, aucune
// permission demandée : coût batterie nul au repos.

#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import "HKPreferences.h"
#import "HKSettingsViewController.h"

@interface IGTabBarButton : UIControl
@end

static BOOL HKClassExists(NSString *name) {
    return objc_getClass(name.UTF8String) != Nil;
}

#pragma mark - 1. Messages éphémères / supprimés gardés

// Quand un message éphémère expire, ou quand l'autre le supprime,
// Instagram reçoit un "delta" de suppression et retire le message de
// l'écran. En annulant l'identifiant passé à ces deux fabriques, le
// delta ne correspond plus à aucun message : le message reste affiché
// pour Hosit. Classes relevées dans les sources publiques actuelles
// (SCInsta, testé Instagram 418.2.0).
%group HKKeepEphemeral

%hook IGDirectRealtimeIrisThreadDelta
+ (id)removeItemWithMessageId:(id)messageId {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        return %orig(nil);
    }
    return %orig(messageId);
}
%end

%hook IGDirectMessageUpdate
+ (id)removeMessageWithMessageId:(id)messageId {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        return %orig(nil);
    }
    return %orig(messageId);
}
%end

%end // HKKeepEphemeral

#pragma mark - 2. Photos et vidéos vue unique gardées

// viewMode : 0 = vue unique, 1 = rejouable. Forcer 1 rend le média
// rejouable et empêche sa disparition après la première ouverture.
%group HKKeepViewOnce

%hook IGDirectVisualMessage
- (NSInteger)viewMode {
    NSInteger mode = %orig;
    if (mode == 0 && [[HKPreferences sharedPreferences] keepViewOnceMedia]) {
        return 1;
    }
    return mode;
}
%end

%end // HKKeepViewOnce

#pragma mark - 3. Sans alerte capture d'écran

%group HKNoScreenshotAlert

// Blocage anti-capture sur les médias visuels.
%hook IGStoryViewerContainerView
- (void)setShouldBlockScreenshot:(BOOL)block viewModel:(id)viewModel {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) {
        %orig(NO, viewModel);
    } else {
        %orig(block, viewModel);
    }
}
%end

// Journalisation / détection de capture sur les messages visuels.
%hook IGDirectVisualMessageViewerSession
- (id)visualMessageViewerController:(id)controller
    didDetectScreenshotForVisualMessage:(id)message
                                atIndex:(NSInteger)index {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    return %orig(controller, message, index);
}
%end

%hook IGDirectVisualMessageReplayService
- (id)visualMessageViewerController:(id)controller
    didDetectScreenshotForVisualMessage:(id)message
                                atIndex:(NSInteger)index {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    return %orig(controller, message, index);
}
%end

%hook IGDirectVisualMessageReportService
- (id)visualMessageViewerController:(id)controller
    didDetectScreenshotForVisualMessage:(id)message
                                atIndex:(NSInteger)index {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    return %orig(controller, message, index);
}
%end

%hook IGDirectVisualMessageScreenshotSafetyLogger
- (id)initWithUserSession:(id)session entryPoint:(NSInteger)entryPoint {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    return %orig(session, entryPoint);
}
%end

// Observateur générique de captures.
%hook IGScreenshotObserver
- (id)initForController:(id)controller {
    if ([[HKPreferences sharedPreferences] disableScreenshotAlert]) return nil;
    return %orig(controller);
}
%end

%hook IGDirectMediaViewerViewController
- (void)screenshotObserverDidSeeScreenshotTaken:(id)observer {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer);
}
- (void)screenshotObserverDidSeeActiveScreenCapture:(id)observer event:(NSInteger)event {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer, event);
}
%end

%hook IGStoryViewerViewController
- (void)screenshotObserverDidSeeScreenshotTaken:(id)observer {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer);
}
- (void)screenshotObserverDidSeeActiveScreenCapture:(id)observer event:(NSInteger)event {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer, event);
}
%end

%hook IGDirectVisualMessageViewerController
- (void)screenshotObserverDidSeeScreenshotTaken:(id)observer {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer);
}
- (void)screenshotObserverDidSeeActiveScreenCapture:(id)observer event:(NSInteger)event {
    if (![[HKPreferences sharedPreferences] disableScreenshotAlert]) %orig(observer, event);
}
%end

%end // HKNoScreenshotAlert

#pragma mark - Réglages : appui long bouton profil (bas à droite)

static const void *kHKLongPressInstalledKey = &kHKLongPressInstalledKey;

%group HKSettingsEntry

%hook IGTabBarButton

- (void)didMoveToWindow {
    %orig;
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
    NSLog(@"[HositKeep] Appui long réglages installé sur le bouton profil");
}

%new
- (void)hk_handleLongPress:(UILongPressGestureRecognizer *)sender {
    if (sender.state != UIGestureRecognizerStateBegan) return;
    [HKSettingsViewController presentFromWindow:self.window];
}

%end

%end // HKSettingsEntry

#pragma mark - Démarrage

%ctor {
    @autoreleasepool {
        [[HKPreferences sharedPreferences] load];

        // N'installer chaque groupe que si ses classes existent dans
        // cette version d'Instagram : jamais de crash si renommage.
        if (HKClassExists(@"IGDirectRealtimeIrisThreadDelta") ||
            HKClassExists(@"IGDirectMessageUpdate")) {
            %init(HKKeepEphemeral);
            NSLog(@"[HositKeep] Messages éphémères : hooks installés");
        } else {
            NSLog(@"[HositKeep] Messages éphémères : classes absentes, fonction inactive");
        }

        if (HKClassExists(@"IGDirectVisualMessage")) {
            %init(HKKeepViewOnce);
            NSLog(@"[HositKeep] Vue unique : hook installé");
        } else {
            NSLog(@"[HositKeep] Vue unique : classe absente, fonction inactive");
        }

        if (HKClassExists(@"IGScreenshotObserver") ||
            HKClassExists(@"IGDirectVisualMessageScreenshotSafetyLogger") ||
            HKClassExists(@"IGStoryViewerContainerView")) {
            %init(HKNoScreenshotAlert);
            NSLog(@"[HositKeep] Capture d'écran : hooks installés");
        } else {
            NSLog(@"[HositKeep] Capture d'écran : classes absentes, fonction inactive");
        }

        if (HKClassExists(@"IGTabBarButton")) {
            %init(HKSettingsEntry);
            NSLog(@"[HositKeep] Réglages appui long profil : installé");
        } else {
            NSLog(@"[HositKeep] IGTabBarButton absent : réglages inaccessibles");
        }
    }
}
