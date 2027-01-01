// HositKeep — tweak Instagram de Hosit.
//
// 1. Messages éphémères gardés sans disparaître pour lui, quel que
//    soit le minuteur : après lecture, 24 h, ou toute autre durée
//    programmée (réglages Instagram de Hosit)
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

// Principe transposé des tweaks WhatsApp publics (WAImmortal
// "Hook Status", Watusi mis à jour à chaque version WhatsApp) :
// savoir quels hooks sont installés et lesquels ont réellement été
// appelés, au lieu de deviner. Compteurs en mémoire seulement,
// aucune donnée de conversation, aucun écrit disque.
static long hk_activityApplicator = 0;
static long hk_activitySwallowed = 0;
static long hk_activityViewOnce = 0;
static long hk_activitySetter = 0;
static long hk_activityMDCore = 0;
#define HK_ACTIVITY_INC(counter) __sync_add_and_fetch(&(counter), 1)

NSString *HKHookActivitySummary(void) {
    NSArray<NSString *> *keyClasses = @[
        @"IGDirectCacheDisappearingMessagesExpirationScheduler",
        @"IGDirectRealtimeIrisDeltaApplicator",
        @"IGDirectQuickSyncDeltaApplicator",
        @"IGDirectVisualMessageViewerEventLogger",
        @"IGDirectVisualMessage",
        @"MDCoreDelta",
    ];
    NSMutableArray<NSString *> *present = [NSMutableArray array];
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSString *name in keyClasses) {
        [(HKClass(name) ? present : missing) addObject:name];
    }
    return [NSString stringWithFormat:
        @"État des hooks (depuis l'ouverture d'Instagram)\n"
        @"Classes clés présentes : %@\n"
        @"Classes clés absentes/pas encore chargées : %@\n"
        @"Applicators interceptés : %ld, suppressions/expirations avalées : %ld, "
        @"vue unique forcée rejouable : %ld, minuteurs refusés : %ld, "
        @"suppressions MDCore avalées : %ld",
        present.count ? [present componentsJoinedByString:@", "] : @"aucune",
        missing.count ? [missing componentsJoinedByString:@", "] : @"aucune",
        hk_activityApplicator, hk_activitySwallowed, hk_activityViewOnce,
        hk_activitySetter, hk_activityMDCore];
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
        HK_ACTIVITY_INC(hk_activityViewOnce);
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
        HK_ACTIVITY_INC(hk_activityViewOnce);
        return 1;
    }
    return mode;
}


// Chemins réels relevés dans Albrhi (public, testé Instagram 410/439/441,
// mentions 450.1/456) : la suppression arrive par les applicators Iris/cache
// ou par MDCoreDelta (MSYS), pas seulement par les fabriques SCInsta 418.
// Aucune source publique 460 fermée (RyukGram/Regram) ne donne ses classes.
// Désamorçage renforcé (Instagram 460, captures Hosit :
// IGDirectRealtimeIrisDeltaApplicator
// _applyThreadUpdates:appliedInMemoryBlock: présent, mais les messages
// disparaissaient encore : la structure des updates a changé, le seul
// ivar _removeMessages_messageKeys ne suffit plus). Parcours borné avec
// anti-cycle, seulement dans les objets Direct/Message/Thread/Delta/
// Update, vidage de tout champ remove/delete/disappearing, retrait des
// éléments Delete/Remove des tableaux modifiables.
static void HKDefuseRec(id updates, NSInteger depth, NSMutableSet *seen) {
    if (!updates || depth > 6) return;
    if ([updates isKindOfClass:[NSString class]] ||
        [updates isKindOfClass:[NSNumber class]] ||
        [updates isKindOfClass:[NSDate class]]) return;
    NSValue *identity = [NSValue valueWithPointer:(const void *)updates];
    if ([seen containsObject:identity]) return;
    [seen addObject:identity];
    if ([updates isKindOfClass:[NSMutableArray class]]) {
        for (id element in [NSArray arrayWithArray:(NSArray *)updates]) {
            const char *elementName = class_getName(object_getClass(element));
            NSString *lower = elementName
                ? [[NSString stringWithUTF8String:elementName] lowercaseString] : @"";
            if ([lower containsString:@"deletemessage"] ||
                [lower containsString:@"removemessage"] ||
                [lower containsString:@"messagedeletion"] ||
                [lower containsString:@"messageexpiration"] ||
                [lower containsString:@"disappearingmessageexpiration"] ||
                [lower containsString:@"ephemeralmessageexpiration"] ||
                [lower containsString:@"retentionexpiration"] ||
                [lower containsString:@"lifetimeexpiration"]) {
                [(NSMutableArray *)updates removeObject:element];
            } else {
                HKDefuseRec(element, depth + 1, seen);
            }
        }
        return;
    }
    if ([updates isKindOfClass:[NSArray class]] ||
        [updates isKindOfClass:[NSSet class]]) {
        for (id element in updates) HKDefuseRec(element, depth + 1, seen);
        return;
    }
    if ([updates isKindOfClass:[NSDictionary class]]) {
        // Minuteur quelconque (après lecture, 24 h, autre durée) :
        // les clés d'expiration/rétention d'un dictionnaire modifiable
        // sont retirées, pas seulement les champs d'objets.
        if ([updates isKindOfClass:[NSMutableDictionary class]]) {
            for (id key in [NSArray arrayWithArray:
                     [(NSDictionary *)updates allKeys]]) {
                if (![key isKindOfClass:[NSString class]]) continue;
                NSString *lower = [(NSString *)key lowercaseString];
                if ([lower containsString:@"removemessage"] ||
                    [lower containsString:@"deletemessage"] ||
                    [lower containsString:@"expir"] ||
                    [lower containsString:@"disappearing"] ||
                    [lower containsString:@"retention"] ||
                    [lower containsString:@"lifetime"] ||
                    [lower containsString:@"timetolive"])
                    [(NSMutableDictionary *)updates removeObjectForKey:key];
            }
        }
        for (id element in [(NSDictionary *)updates allValues])
            HKDefuseRec(element, depth + 1, seen);
        return;
    }
    const char *rawName = class_getName(object_getClass(updates));
    NSString *className = rawName ? [NSString stringWithUTF8String:rawName] : @"";
    if (![className containsString:@"Direct"] &&
        ![className containsString:@"MDCore"] &&
        ![className containsString:@"Message"] &&
        ![className containsString:@"Thread"] &&
        ![className containsString:@"Delta"] &&
        ![className containsString:@"Update"]) return;
    Class cls = object_getClass(updates);
    while (cls && cls != [NSObject class]) {
        unsigned int count = 0;
        Ivar *fields = class_copyIvarList(cls, &count);
        for (unsigned int i = 0; fields && i < count; i++) {
            const char *encoding = ivar_getTypeEncoding(fields[i]);
            if (!encoding) continue;
            const char *fieldRaw = ivar_getName(fields[i]);
            NSString *field = fieldRaw
                ? [[NSString stringWithUTF8String:fieldRaw] lowercaseString] : @"";
            // Tout minuteur : après lecture, 24 h (86400 s) ou autre
            // durée, le champ dit expiration/disparition/rétention.
            BOOL expiryField = [field containsString:@"removemessage"] ||
                [field containsString:@"deletemessage"] ||
                [field containsString:@"removeitem"] ||
                [field containsString:@"deleteitem"] ||
                [field containsString:@"disappearing"] ||
                [field containsString:@"expir"] ||
                [field containsString:@"retention"] ||
                [field containsString:@"lifetime"] ||
                [field containsString:@"timetolive"] ||
                (([field containsString:@"ephemeral"] ||
                  [field containsString:@"vanish"]) &&
                 ([field containsString:@"date"] ||
                  [field containsString:@"time"] ||
                  [field containsString:@"duration"] ||
                  [field containsString:@"timestamp"] ||
                  [field containsString:@"seconds"] ||
                  [field containsString:@"hours"]));
            if (encoding[0] != '@') {
                // Durée/date stockée en nombre (ex. 86400 pour 24 h) :
                // repoussée très loin, mode/type remis à 0 (désactivé),
                // booléen d'expiration remis à NO.
                if (!expiryField) continue;
                void *slot = (void *)((char *)(__bridge void *)updates +
                                       ivar_getOffset(fields[i]));
                BOOL modeField = [field containsString:@"mode"] ||
                    [field containsString:@"type"] ||
                    [field containsString:@"setting"];
                switch (encoding[0]) {
                    case 'd': *(double *)slot = modeField ? 0 : 4102444800.0; break;
                    case 'f': *(float *)slot = modeField ? 0 : 4102444800.0f; break;
                    case 'q': case 'l': *(long long *)slot = modeField ? 0 : 4102444800LL; break;
                    case 'Q': case 'L': *(unsigned long long *)slot = modeField ? 0 : 4102444800ULL; break;
                    case 'i': *(int *)slot = modeField ? 0 : 2147483647; break;
                    case 'I': *(unsigned int *)slot = modeField ? 0 : 4102444800U; break;
                    case 's': *(short *)slot = 0; break;
                    case 'S': *(unsigned short *)slot = 0; break;
                    case 'c': case 'B': *(char *)slot = 0; break;
                    default: break;
                }
                continue;
            }
            id value = object_getIvar(updates, fields[i]);
            if (!value) continue;
            if (expiryField) {
                object_setIvarWithStrongDefault(updates, fields[i],
                    [value isKindOfClass:[NSArray class]] ? @[] : nil);
                continue;
            }
            HKDefuseRec(value, depth + 1, seen);
        }
        if (fields) free(fields);
        cls = class_getSuperclass(cls);
    }
}

static void HKDefuseThreadUpdates(id updates, NSInteger depth) {
    (void)depth;
    HKDefuseRec(updates, 0, [NSMutableSet set]);
}

static void hk_apply1(id self, SEL _cmd, id updates) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        HK_ACTIVITY_INC(hk_activityApplicator);
        HKDefuseThreadUpdates(updates, 0);
    }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id))original)(self, _cmd, updates);
}
static void hk_apply2(id self, SEL _cmd, id updates, id second) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        HK_ACTIVITY_INC(hk_activityApplicator);
        HKDefuseThreadUpdates(updates, 0);
    }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id, id))original)(self, _cmd, updates, second);
}
static void hk_apply3(id self, SEL _cmd, id updates, id second, id third) {
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages]) {
        HK_ACTIVITY_INC(hk_activityApplicator);
        HKDefuseThreadUpdates(updates, 0);
    }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) ((void (*)(id, SEL, id, id, id))original)(self, _cmd, updates, second, third);
}
static void hk_mdCoreMatch(id self, SEL _cmd, id addMessage, id deleteThread,
                           id createReaction, id deleteMessage, id deleteReaction) {
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) return;
    if ([[HKPreferences sharedPreferences] keepEphemeralMessages] && deleteMessage) {
        HK_ACTIVITY_INC(hk_activityMDCore);
        void (^swallow)(id) = ^(id delta) { (void)delta; };
        ((void (*)(id, SEL, id, id, id, id, id))original)(
            self, _cmd, addMessage, deleteThread, createReaction, swallow, deleteReaction);
        return;
    }
    ((void (*)(id, SEL, id, id, id, id, id))original)(
        self, _cmd, addMessage, deleteThread, createReaction, deleteMessage, deleteReaction);
}


// Hooks génériques Instagram 460, à partir des classes réelles des
// captures de Hosit : IGDirectCacheDisappearingMessagesExpirationScheduler
// (expiration locale des éphémères), IGDirectCache,
// IGDirectQuickSyncDeltaApplicator, IGDirectMDCoreDeltaOrchestratorProvider,
// IGDirectVisualMessageViewerEventLogger (screenshot / fin de lecture).
// Aucun sélecteur 460 public : on hooke donc, de façon défensive et
// seulement si la méthode est définie par la classe, toute méthode dont
// le nom dit remove/delete/expire/disappear/vanish/screenshot, avec
// signature simple vérifiée (retour et nombre d'arguments).
// Déclencheur "après lu" : Hosit a réglé la disparition des messages
// après lecture. Le minuteur part donc d'un événement seen/read, pas
// seulement d'une suppression par l'autre. On ne bloque cet événement
// que dans les classes disappearing/ephemeral/vanish/expiration (pas
// les accusés de lecture généraux, pour ne pas casser l'état "lu"),
// ou quand le nom de la méthode dit à la fois lu et disparition.
// Jetons read précis : "read" seul matcherait "thread".
static BOOL HKNameSaysAfterRead(NSString *name) {
    return [name containsString:@"afterseen"] ||
           [name containsString:@"afterread"] ||
           [name containsString:@"messageseen"] ||
           [name containsString:@"seenmessage"] ||
           [name containsString:@"messageviewed"] ||
           [name containsString:@"viewedmessage"] ||
           [name containsString:@"markasseen"] ||
           [name containsString:@"markasread"] ||
           [name containsString:@"didsee"] ||
           [name containsString:@"didread"] ||
           [name containsString:@"wasread"] ||
           [name containsString:@"onseen"] ||
           [name containsString:@"onread"];
}

// Minuteur programmé, quelle que soit la durée (24 h ou autre) :
// Instagram peut nommer ça rétention, durée de vie, compte à rebours
// ou minuteur de message, pas seulement expiration/disparition.
static BOOL HKNameSaysRetention(NSString *name) {
    return [name containsString:@"retention"] ||
           [name containsString:@"lifetime"] ||
           [name containsString:@"timetolive"] ||
           [name containsString:@"countdown"] ||
           [name containsString:@"timedmessage"] ||
           [name containsString:@"messagetimer"];
}

static BOOL HKShouldSwallow(id self, SEL sel) {
    NSString *name = [NSStringFromSelector(sel) lowercaseString];
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([name containsString:@"screenshot"] && [prefs disableScreenshotAlert]) {
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    if ([name containsString:@"didendplayback"] && [prefs keepViewOnceMedia]) {
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    if (![prefs keepEphemeralMessages] && ![prefs keepViewOnceMedia])
        return NO;
    if ([name containsString:@"remove"] || [name containsString:@"delete"] ||
        [name containsString:@"expire"] || [name containsString:@"expir"] ||
        [name containsString:@"disappear"] || [name containsString:@"vanish"] ||
        [name containsString:@"ephemeral"] || [name containsString:@"viewonce"] ||
        HKNameSaysRetention(name) ||
        [name containsString:@"schedule"] || [name containsString:@"register"] ||
        [name containsString:@"start"] || [name containsString:@"begin"]) {
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    // Après lu : événement seen/read dans une classe d'expiration.
    if (HKNameSaysAfterRead(name) || [name containsString:@"seen"] ||
        [name containsString:@"viewed"]) {
        const char *raw = class_getName(object_getClass(self));
        NSString *classLower = raw
            ? [[NSString stringWithUTF8String:raw] lowercaseString] : @"";
        return [classLower containsString:@"disappearing"] ||
               [classLower containsString:@"ephemeral"] ||
               [classLower containsString:@"vanish"] ||
               [classLower containsString:@"expir"] ||
               HKNameSaysRetention(classLower);
    }
    return NO;
}
static void hk_genericVoid3(id self, SEL _cmd, id a, id b, id c) {
    if (HKShouldSwallow(self, _cmd)) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, id, id, id))original)(self, _cmd, a, b, c);
}
static void hk_genericVoid4(id self, SEL _cmd, id a, id b, id c, id d) {
    if (HKShouldSwallow(self, _cmd)) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, id, id, id, id))original)(self, _cmd, a, b, c, d);
}
static id hk_genericId3(id self, SEL _cmd, id a, id b, id c) {
    if (HKShouldSwallow(self, _cmd)) return nil;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (!original) return nil;
    return ((id (*)(id, SEL, id, id, id))original)(self, _cmd, a, b, c);
}
static id hk_genericId4(id self, SEL _cmd, id a, id b, id c, id d) {
    if (HKShouldSwallow(self, _cmd)) return nil;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (!original) return nil;
    return ((id (*)(id, SEL, id, id, id, id))original)(self, _cmd, a, b, c, d);
}
static BOOL hk_genericBool4(id self, SEL _cmd, id a, id b, id c, id d) {
    if (HKShouldSwallow(self, _cmd)) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (!original) return NO;
    return ((BOOL (*)(id, SEL, id, id, id, id))original)(self, _cmd, a, b, c, d);
}
static BOOL hk_genericBool0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL))original)(self, _cmd) : NO;
}
static id hk_genericDate0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])
        return [NSDate distantFuture];
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((id (*)(id, SEL))original)(self, _cmd) : nil;
}
static double hk_genericDouble0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])
        return 4102444800.0; // 2100-01-01, expiration repoussée
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((double (*)(id, SEL))original)(self, _cmd) : 0;
}
static float hk_genericFloat0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])
        return 4102444800.0f;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((float (*)(id, SEL))original)(self, _cmd) : 0;
}
static NSInteger hk_genericInteger0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])
        return 4102444800LL;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((NSInteger (*)(id, SEL))original)(self, _cmd) : 0;
}

// Mode/type de disparition (énumération : désactivé, après lecture,
// 24 h, autre durée…) : 0 = désactivé, jamais une valeur inventée.
static NSInteger hk_genericZeroInteger0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])
        return 0;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((NSInteger (*)(id, SEL))original)(self, _cmd) : 0;
}

// Setters de minuteur : setExpirationDate:, setDisappearingDuration:
// (86400 pour 24 h, ou toute autre durée), setMessageLifetime:…
// Une valeur qui active/programme est avalée ; une valeur qui
// désactive (nil, 0, NO) passe, pour ne pas casser l'arrêt du minuteur.
static BOOL HKKeepTimerOff(void) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    return [prefs keepEphemeralMessages] || [prefs keepViewOnceMedia];
}
static void hk_setterId1(id self, SEL _cmd, id value) {
    if (HKKeepTimerOff() && value) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, id))original)(self, _cmd, value);
}
static void hk_setterDouble1(id self, SEL _cmd, double value) {
    if (HKKeepTimerOff() && value > 0) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, double))original)(self, _cmd, value);
}
static void hk_setterFloat1(id self, SEL _cmd, float value) {
    if (HKKeepTimerOff() && value > 0) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, float))original)(self, _cmd, value);
}
static void hk_setterInt1(id self, SEL _cmd, int value) {
    if (HKKeepTimerOff() && value > 0) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, int))original)(self, _cmd, value);
}
static void hk_setterInteger1(id self, SEL _cmd, NSInteger value) {
    if (HKKeepTimerOff() && value > 0) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, NSInteger))original)(self, _cmd, value);
}
static void hk_setterBool1(id self, SEL _cmd, BOOL value) {
    if (HKKeepTimerOff() && value) { HK_ACTIVITY_INC(hk_activitySetter); return; }
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, BOOL))original)(self, _cmd, value);
}

static NSUInteger HKSelectorArity(NSString *name) {
    NSUInteger arity = 0;
    for (NSUInteger i = 0; i < name.length; i++)
        if ([name characterAtIndex:i] == ':') arity++;
    return arity;
}

// Balaie les méthodes propres d'une classe et hooke celles qui disent
// suppression / expiration / vue unique / capture, signature vérifiée.
static void HKScanOwnMethods(Class cls, BOOL classMethod, NSString *classLower) {
    Class target = classMethod ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(target, &count);
    BOOL schedulerClass = [classLower containsString:@"disappearing"] ||
        [classLower containsString:@"ephemeral"] ||
        [classLower containsString:@"vanish"] ||
        [classLower containsString:@"expir"] ||
        HKNameSaysRetention(classLower);
    BOOL applicatorClass = [classLower containsString:@"deltaapplicator"] ||
        [classLower containsString:@"cacheupdatesapplicator"] ||
        [classLower containsString:@"quicksync"];
    for (unsigned int i = 0; methods && i < count; i++) {
        SEL sel = method_getName(methods[i]);
        NSString *name = NSStringFromSelector(sel);
        NSString *lower = [name lowercaseString];
        if ([lower hasPrefix:@"init"] || [lower isEqualToString:@"dealloc"] ||
            [lower isEqualToString:@"viewmode"]) continue;
        NSUInteger arity = HKSelectorArity(name);
        char *returnRaw = method_copyReturnType(methods[i]);
        char ret = returnRaw ? returnRaw[0] : 'v';
        free(returnRaw);
        BOOL removal = [lower containsString:@"removemessage"] ||
            [lower containsString:@"deletemessage"] ||
            [lower containsString:@"removeitem"] ||
            [lower containsString:@"deleteitem"] ||
            [lower containsString:@"expire"] ||
            [lower containsString:@"disappear"] ||
            [lower containsString:@"vanish"];
        BOOL screenshot = [lower containsString:@"screenshot"];
        BOOL endPlayback = [lower containsString:@"didendplayback"];
        if (applicatorClass && arity >= 1 && arity <= 3 && ret == 'v' &&
            [lower containsString:@"apply"] &&
            ([lower containsString:@"thread"] || [lower containsString:@"delta"] ||
             [lower containsString:@"update"])) {
            IMP imp = arity == 1 ? (IMP)hk_apply1
                    : arity == 2 ? (IMP)hk_apply2 : (IMP)hk_apply3;
            HKSwizzleOwn(cls, sel, imp, classMethod);
            continue;
        }
        if (arity == 0 && (ret == 'B' || ret == 'c') &&
            ([lower containsString:@"ephemeral"] ||
             [lower containsString:@"disappear"] ||
             [lower containsString:@"vanish"] ||
             [lower containsString:@"expir"] ||
             [lower containsString:@"viewonce"] ||
             HKNameSaysRetention(lower))) {
            HKSwizzleOwn(cls, sel, (IMP)hk_genericBool0, classMethod);
            continue;
        }
        // Mode/type de minuteur en énumération (désactivé, après
        // lecture, 24 h, autre durée) : forcé à 0 = désactivé.
        if (arity == 0 &&
            (ret == 'q' || ret == 'Q' || ret == 'l' || ret == 'L' ||
             ret == 'i' || ret == 'I') &&
            ([lower containsString:@"disappear"] ||
             [lower containsString:@"ephemeral"] ||
             [lower containsString:@"vanish"] ||
             HKNameSaysRetention(lower)) &&
            ([lower containsString:@"mode"] ||
             [lower containsString:@"type"] ||
             [lower containsString:@"setting"] ||
             [lower containsString:@"option"])) {
            HKSwizzleOwn(cls, sel, (IMP)hk_genericZeroInteger0, classMethod);
            continue;
        }
        // Date / durée d'expiration, y compris nommée disparition
        // après lecture (disappearAfterReadDuration, vanishDate…)
        // ou durée de vie dans une classe d'expiration.
        BOOL expiryValue = [lower containsString:@"expir"] ||
            (([lower containsString:@"disappear"] ||
              [lower containsString:@"vanish"] ||
              [lower containsString:@"ephemeral"] ||
              HKNameSaysRetention(lower)) &&
             ([lower containsString:@"date"] ||
              [lower containsString:@"time"] ||
              [lower containsString:@"timestamp"] ||
              [lower containsString:@"duration"] ||
              [lower containsString:@"deadline"] ||
              [lower containsString:@"seconds"] ||
              [lower containsString:@"hours"] ||
              [lower containsString:@"interval"] ||
              [lower containsString:@"ttl"] ||
              HKNameSaysAfterRead(lower))) ||
            [lower containsString:@"timetolive"] ||
            (schedulerClass && [lower isEqualToString:@"ttl"]);
        if (arity == 0 && expiryValue) {
            if (ret == '@') HKSwizzleOwn(cls, sel, (IMP)hk_genericDate0, classMethod);
            else if (ret == 'd')
                HKSwizzleOwn(cls, sel, (IMP)hk_genericDouble0, classMethod);
            else if (ret == 'f')
                HKSwizzleOwn(cls, sel, (IMP)hk_genericFloat0, classMethod);
            else if (ret == 'q' || ret == 'Q' || ret == 'l' || ret == 'L' ||
                     ret == 'i' || ret == 'I')
                HKSwizzleOwn(cls, sel, (IMP)hk_genericInteger0, classMethod);
            continue;
        }
        // Setter de minuteur, toute durée : setExpirationDate:,
        // setDisappearingDuration: (86400 = 24 h), setMessageLifetime:…
        if (arity == 1 && ret == 'v' && [lower hasPrefix:@"set"] &&
            ([lower containsString:@"expir"] ||
             [lower containsString:@"disappear"] ||
             [lower containsString:@"vanish"] ||
             [lower containsString:@"ephemeral"] ||
             [lower containsString:@"viewonce"] ||
             HKNameSaysRetention(lower))) {
            char *argRaw = method_copyArgumentType(methods[i], 2);
            char arg = argRaw ? argRaw[0] : '@';
            free(argRaw);
            if (arg == '@')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterId1, classMethod);
            else if (arg == 'd')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterDouble1, classMethod);
            else if (arg == 'f')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterFloat1, classMethod);
            else if (arg == 'B' || arg == 'c')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterBool1, classMethod);
            else if (arg == 'i' || arg == 'I' || arg == 's' || arg == 'S')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterInt1, classMethod);
            else if (arg == 'q' || arg == 'Q' || arg == 'l' || arg == 'L')
                HKSwizzleOwn(cls, sel, (IMP)hk_setterInteger1, classMethod);
            continue;
        }
        // Programmation d'une suppression/expiration hors classe
        // scheduler : schedule…/timer… + mot de disparition.
        BOOL scheduledRemoval = arity <= 4 &&
            ([lower containsString:@"schedule"] ||
             [lower containsString:@"timer"]) &&
            ([lower containsString:@"expir"] ||
             [lower containsString:@"disappear"] ||
             [lower containsString:@"vanish"] ||
             [lower containsString:@"delete"] ||
             [lower containsString:@"remove"] ||
             [lower containsString:@"ephemeral"] ||
             HKNameSaysRetention(lower));
        // Après lu : dans une classe d'expiration, l'événement
        // seen/read qui démarre le minuteur est aussi avalé.
        BOOL schedulerAction = schedulerClass && arity <= 4 &&
            ([lower containsString:@"schedule"] ||
             [lower containsString:@"expire"] ||
             [lower containsString:@"disappear"] ||
             [lower containsString:@"remove"] ||
             [lower containsString:@"delete"] ||
             [lower containsString:@"register"] ||
             [lower containsString:@"start"] ||
             [lower containsString:@"begin"] ||
             [lower containsString:@"seen"] ||
             [lower containsString:@"viewed"] ||
             [lower containsString:@"timer"] ||
             HKNameSaysRetention(lower) ||
             HKNameSaysAfterRead(lower));
        if ((removal || screenshot || schedulerAction || scheduledRemoval) &&
            arity <= 4) {
            if (ret == 'v')
                HKSwizzleOwn(cls, sel,
                    (arity == 4 ? (IMP)hk_genericVoid4 : (IMP)hk_genericVoid3),
                    classMethod);
            else if (ret == '@')
                HKSwizzleOwn(cls, sel,
                    (arity == 4 ? (IMP)hk_genericId4 : (IMP)hk_genericId3),
                    classMethod);
            else if (ret == 'B' || ret == 'c')
                HKSwizzleOwn(cls, sel, (IMP)hk_genericBool4, classMethod);
            continue;
        }
        if (endPlayback && arity == 4 && ret == 'v') {
            HKSwizzleOwn(cls, sel, (IMP)hk_genericVoid4, classMethod);
        }
    }
    if (methods) free(methods);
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
        if (!strstr(name, "Direct") && !strstr(name, "MDCore")) continue;
        NSString *classLower = [[NSString stringWithUTF8String:name] lowercaseString];
        HKScanOwnMethods(classes[i], NO, classLower);
        HKScanOwnMethods(classes[i], YES, classLower);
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
    // Classe réelle Instagram 460 (capture Hosit) : journal capture et
    // fin de lecture vue unique.
    HKSwizzleOwn(HKClass(@"IGDirectVisualMessageViewerEventLogger"),
        @selector(visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:),
        (IMP)hk_genericVoid3, NO);
    HKSwizzleOwn(HKClass(@"IGDirectVisualMessageViewerEventLogger"),
        @selector(visualMessageViewerController:didEndPlaybackForVisualMessage:atIndex:mediaCurrentTime:forNavType:),
        (IMP)hk_genericVoid4, NO);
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
