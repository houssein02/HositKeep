// HositKeep — tweak Instagram de Hosit.
//
// 1. Messages éphémères gardés sans disparaître pour lui, quel que
//    soit le minuteur : après lecture, 24 h, ou toute autre durée
//    programmée (réglages Instagram de Hosit)
// 2. Média éphémère : accusés de visionnage bloqués, limitations
//    vue unique désactivées (rejouable/boucle), captures et
//    enregistrement autorisés, bouton œil Seen (clic = disparaît,
//    sinon reste jouable)
// 3. Messages gardés localement seulement : l'état vu part au
//    serveur, donc chez l'autre ils disparaissent normalement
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
#import <pthread.h>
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

// Instagram 460 : classes Swift préfixées par leur module, ex.
// IGDirectVisualMessageViewerEventLogger.IGDirectVisualMessageViewerEventLogger
// (diagnostic Hosit : classe « absente » sous le nom court, donc
// accusés/Seen jamais hookés). Recherche par suffixe exact.
static BOOL HKClassNameHasSuffix(const char *name, const char *suffix) {
    if (!name || !suffix) return NO;
    size_t n = strlen(name), m = strlen(suffix);
    if (n == m) return strcmp(name, suffix) == 0;
    return n > m && name[n - m - 1] == '.' &&
           strcmp(name + n - m, suffix) == 0;
}
static Class HKClassBySuffix(NSString *suffix) {
    Class exact = HKClass(suffix);
    if (exact) return exact;
    unsigned int count = 0;
    Class *classes = objc_copyClassList(&count);
    Class found = Nil;
    for (unsigned int i = 0; classes && i < count; i++) {
        if (HKClassNameHasSuffix(class_getName(classes[i]),
                                 suffix.UTF8String)) {
            found = classes[i];
            break;
        }
    }
    if (classes) free(classes);
    return found;
}

// Principe transposé des tweaks WhatsApp publics (WAImmortal
// "Hook Status", Watusi mis à jour à chaque version WhatsApp) :
// savoir quels hooks sont installés et lesquels ont réellement été
// appelés, au lieu de deviner. Compteurs en mémoire seulement,
// aucune donnée de conversation, aucun écrit disque.
// État connexion : aucun hook Direct avant l'écran principal (barre
// d'onglets visible). À la connexion, Instagram synchronise cache,
// messages et session : avaler ou modifier ces appels ferme l'app.
static BOOL hk_mainUISeen = NO;
static BOOL hk_gateRetryRunning = NO;
static long hk_activityApplicator = 0;
static long hk_activitySwallowed = 0;
static long hk_activityViewOnce = 0;
static long hk_activitySetter = 0;
static long hk_activityMDCore = 0;
static long hk_activitySeenSent = 0;
static long hk_activitySaved = 0;
static long hk_activityArchived = 0;
#define HK_ACTIVITY_INC(counter) __sync_add_and_fetch(&(counter), 1)

NSString *HKHookActivitySummary(void) {
    NSArray<NSString *> *keyClasses = @[
        @"IGDirectCacheDisappearingMessagesExpirationScheduler",
        @"IGDirectRealtimeIrisDeltaApplicator",
        @"IGDirectQuickSyncDeltaApplicator",
        @"IGDirectVisualMessageViewerEventLogger",
        @"IGDirectVisualMessage",
        @"IGDirectCache",
        @"IGDirectAfterViewDisappearingMessageSeenTracker",
        @"IGDirectEphemeralMessageMetadata",
        @"MDCoreDelta",
    ];
    NSMutableArray<NSString *> *present = [NSMutableArray array];
    NSMutableArray<NSString *> *missing = [NSMutableArray array];
    for (NSString *name in keyClasses) {
        [(HKClassBySuffix(name) ? present : missing) addObject:name];
    }
    return [NSString stringWithFormat:
        @"État des hooks (depuis l'ouverture d'Instagram)\n"
        @"Classes clés présentes : %@\n"
        @"Classes clés absentes/pas encore chargées : %@\n"
        @"Applicators interceptés : %ld, suppressions/expirations avalées : %ld, "
        @"vue unique forcée rejouable : %ld, minuteurs refusés : %ld, "
        @"suppressions MDCore avalées : %ld, Seen envoyés : %ld, "
        @"médias enregistrés : %ld, archivés localement : %ld\n"
        @"Mode sûr : %@, écran principal vu (hooks après connexion) : %@",
        present.count ? [present componentsJoinedByString:@", "] : @"aucune",
        missing.count ? [missing componentsJoinedByString:@", "] : @"aucune",
        hk_activityApplicator, hk_activitySwallowed, hk_activityViewOnce,
        hk_activitySetter, hk_activityMDCore, hk_activitySeenSent,
        hk_activitySaved, hk_activityArchived,
        [[HKPreferences sharedPreferences] safeMode] ? @"oui" : @"non",
        hk_mainUISeen ? @"oui" : @"pas encore"];
}

static BOOL HKBlockViewingReceipts(void) {
    return [[HKPreferences sharedPreferences] blockViewingReceipts];
}
static BOOL HKDisableViewOnceLimitations(void) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    return [prefs disableViewOnceLimitations] || [prefs keepViewOnceMedia];
}
static BOOL HKAllowEphemeralScreenshots(void) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    return [prefs allowEphemeralScreenshots] || [prefs disableScreenshotAlert];
}

// Registre des implémentations d'origine des classes découvertes par
// balayage (voir HKScanDirectClasses) : une entrée par classe+sélecteur,
// jamais partagée entre classes.
// Cause probable de la fermeture à la connexion (Instagram déchiffré
// propre, sans tweak ça fonctionne ; RyukGram déjà connecté s'ouvrait) :
// ce dictionnaire était lu depuis les files de fond de synchro pendant
// que les réessais du fil principal y écrivaient. NSMutableDictionary
// n'est pas sûr entre threads : verrou autour de chaque accès.
static NSMutableDictionary *hk_scanOriginals = nil;
static pthread_mutex_t hk_scanLock = PTHREAD_MUTEX_INITIALIZER;


static NSString *HKScanKey(Class cls, SEL sel) {
    return [NSString stringWithFormat:@"%@|%@",
            NSStringFromClass(cls), NSStringFromSelector(sel)];
}

static IMP HKScanOriginal(id self, SEL sel, BOOL classMethod) {
    Class cls = classMethod ? (Class)self : object_getClass(self);
    IMP found = NULL;
    pthread_mutex_lock(&hk_scanLock);
    while (cls && !found) {
        NSValue *value = hk_scanOriginals[HKScanKey(cls, sel)];
        if (value) found = (IMP)[value pointerValue];
        cls = class_getSuperclass(cls);
    }
    pthread_mutex_unlock(&hk_scanLock);
    return found;
}

// Hook une méthode seulement si elle est définie par la classe
// elle-même (pas héritée) : évite de hooker toutes les sous-classes.
static void HKSwizzleOwn(Class cls, SEL sel, IMP replacement, BOOL classMethod) {
    if (!cls || !sel || !replacement) return;
    pthread_mutex_lock(&hk_scanLock);
    if (!hk_scanOriginals) hk_scanOriginals = [NSMutableDictionary dictionary];
    NSString *key = HKScanKey(cls, sel);
    if (hk_scanOriginals[key]) { // déjà installé, idempotent
        pthread_mutex_unlock(&hk_scanLock);
        return;
    }
    Class target = classMethod ? object_getClass(cls) : cls;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(target, &count);
    Method found = NULL;
    for (unsigned int i = 0; i < count; i++) {
        if (sel_isEqual(method_getName(methods[i]), sel)) { found = methods[i]; break; }
    }
    if (!found) {
        free(methods);
        pthread_mutex_unlock(&hk_scanLock);
        return;
    }
    IMP current = method_getImplementation(found);
    const char *types = method_getTypeEncoding(found);
    if (!current || current == replacement) {
        free(methods);
        pthread_mutex_unlock(&hk_scanLock);
        return;
    }
    IMP previous = class_replaceMethod(target, sel, replacement, types);
    hk_scanOriginals[key] = [NSValue valueWithPointer:(void *)(previous ?: current)];
    free(methods);
    pthread_mutex_unlock(&hk_scanLock);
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
    if (mode == 0 && HKDisableViewOnceLimitations()) {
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
    if (mode == 0 && HKDisableViewOnceLimitations()) {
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
    if (!updates || depth > 4) return;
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
            // Seulement les suppressions : retirer les éléments
            // expiration/mode faisait répéter l'avis « messages
            // éphémères mis à jour » à chaque message.
            if ([lower containsString:@"deletemessage"] ||
                [lower containsString:@"removemessage"] ||
                [lower containsString:@"messagedeletion"]) {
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
        // Dictionnaires jamais modifiés : retirer des clés d'un
        // dictionnaire partagé/observé pendant la synchro peut fermer
        // l'app. Lecture seule, récursion dans les valeurs.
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
    // Objets Swift (Module.Classe ou _Tt…) jamais lus ni modifiés par
    // ivars : weak/unowned/optionnels Swift ne sont pas des ivars ObjC,
    // object_getIvar/object_setIvar dessus peut corrompre la mémoire.
    // Instagram 460 est largement Swift, surtout pendant la synchro
    // de connexion : c'est une cause probable de la fermeture.
    if ([className containsString:@"."] ||
        [className hasPrefix:@"_Tt"]) return;
    // Mutation seulement dans les classes ObjC IG*/MDCore* connues.
    BOOL mayMutate = [className hasPrefix:@"IG"] ||
                     [className hasPrefix:@"MDCore"];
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
            // Seulement les champs de suppression de message.
            // Avant, tout champ disappearing/expir/retention était
            // vidé dans les updates : Instagram croyait le mode
            // éphémère modifié et répétait l'avis à chaque message,
            // et l'état vu ne partait plus. Le garde local passe
            // par purge/metadata exactes, pas par le mode du fil.
            BOOL expiryField = [field containsString:@"removemessage"] ||
                [field containsString:@"deletemessage"] ||
                [field containsString:@"removeitem"] ||
                [field containsString:@"deleteitem"];
            if (encoding[0] != '@') {
                // Champs numériques (durée 86400 pour 24 h, mode, dates
                // en nombre) jamais écrits par offset mémoire : bitfields,
                // champs Swift et lectures seules rendent ça dangereux.
                // Les minuteurs sont bloqués par le scheduler et les
                // setters, pas en réécrivant la mémoire des objets.
                continue;
            }
            id value = object_getIvar(updates, fields[i]);
            if (!value) continue;
            if (expiryField && mayMutate) {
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
    // Le désamorçage ne doit jamais faire fermer Instagram : en cas
    // d'exception ObjC, on laisse l'update d'origine passer.
    @try {
        HKDefuseRec(updates, 0, [NSMutableSet set]);
    } @catch (NSException *exception) {
        (void)exception;
    }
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

static BOOL HKIsExactScheduler(id self) {
    const char *raw = class_getName(object_getClass(self));
    return raw && strcmp(raw,
        "IGDirectCacheDisappearingMessagesExpirationScheduler") == 0;
}
static BOOL HKIsEventLogger(id self) {
    return HKClassNameHasSuffix(class_getName(object_getClass(self)),
        "IGDirectVisualMessageViewerEventLogger");
}

static BOOL HKShouldSwallow(id self, SEL sel) {
    // L'état vu après lecture doit partir au serveur : c'est lui qui
    // fait disparaître les messages chez l'autre. Le garde est
    // local seulement (purge/metadata). L'avaler gardait les
    // messages des deux côtés et répétait l'avis éphémère.
    if ([NSStringFromSelector(sel) isEqualToString:
            @"sendDisappearingMessagesAfterViewSeenState"]) return NO;
    NSString *name = [NSStringFromSelector(sel) lowercaseString];
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    BOOL safe = [prefs safeMode];
    if ([name containsString:@"screenshot"] && HKAllowEphemeralScreenshots()) {
        // Mode sûr : seule la classe exacte relevée en 460 est avalée.
        if (safe && !HKIsEventLogger(self)) return NO;
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    if ([name containsString:@"didendplayback"] && HKBlockViewingReceipts()) {
        if (safe && !HKIsEventLogger(self)) return NO;
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    if (![prefs keepEphemeralMessages] && ![prefs keepViewOnceMedia])
        return NO;
    // Mode sûr : hors scheduler exact, aucun avalage générique. Avant,
    // tout nom contenant remove/delete/expire/start/begin/register
    // dans n'importe quelle classe Direct était avalé, y compris
    // pendant la synchro de connexion : fermeture probable.
    if (safe && !HKIsExactScheduler(self)) return NO;
    BOOL removalName = [name containsString:@"removemessage"] ||
        [name containsString:@"deletemessage"] ||
        [name containsString:@"removeitem"] ||
        [name containsString:@"deleteitem"] ||
        [name containsString:@"expire"] ||
        [name containsString:@"disappear"] ||
        [name containsString:@"vanish"];
    if (removalName) {
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    // Actions du scheduler exact seulement (schedule/start/begin/
    // register/seen…), jamais ces verbes génériques ailleurs.
    if (HKIsExactScheduler(self) &&
        ([name containsString:@"schedule"] ||
         [name containsString:@"register"] ||
         [name containsString:@"start"] ||
         [name containsString:@"begin"] ||
         [name containsString:@"timer"] ||
         HKNameSaysRetention(name) ||
         HKNameSaysAfterRead(name) ||
         [name containsString:@"seen"] ||
         [name containsString:@"viewed"])) {
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return YES;
    }
    return NO;
}
static void hk_genericVoid0(id self, SEL _cmd) {
    if (HKShouldSwallow(self, _cmd)) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL))original)(self, _cmd);
}
static void hk_genericVoid1(id self, SEL _cmd, id a) {
    if (HKShouldSwallow(self, _cmd)) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, id))original)(self, _cmd, a);
}
static void hk_genericVoid2(id self, SEL _cmd, id a, id b) {
    if (HKShouldSwallow(self, _cmd)) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    if (original) ((void (*)(id, SEL, id, id))original)(self, _cmd, a, b);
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
static id hk_genericId0(id self, SEL _cmd) {
    if (HKShouldSwallow(self, _cmd)) return nil;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((id (*)(id, SEL))original)(self, _cmd) : nil;
}
static id hk_genericId1(id self, SEL _cmd, id a) {
    if (HKShouldSwallow(self, _cmd)) return nil;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((id (*)(id, SEL, id))original)(self, _cmd, a) : nil;
}
static id hk_genericId2(id self, SEL _cmd, id a, id b) {
    if (HKShouldSwallow(self, _cmd)) return nil;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((id (*)(id, SEL, id, id))original)(self, _cmd, a, b) : nil;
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
static BOOL hk_genericBoolAction0(id self, SEL _cmd) {
    if (HKShouldSwallow(self, _cmd)) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL))original)(self, _cmd) : NO;
}
static BOOL hk_genericBoolAction1(id self, SEL _cmd, id a) {
    if (HKShouldSwallow(self, _cmd)) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL, id))original)(self, _cmd, a) : NO;
}
static BOOL hk_genericBoolAction2(id self, SEL _cmd, id a, id b) {
    if (HKShouldSwallow(self, _cmd)) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL, id, id))original)(self, _cmd, a, b) : NO;
}
static BOOL hk_genericBoolAction3(id self, SEL _cmd, id a, id b, id c) {
    if (HKShouldSwallow(self, _cmd)) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL, id, id, id))original)(self, _cmd, a, b, c) : NO;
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
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia])) return NO;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((BOOL (*)(id, SEL))original)(self, _cmd) : NO;
}
static id hk_genericDate0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]))
        return [NSDate distantFuture];
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((id (*)(id, SEL))original)(self, _cmd) : nil;
}
static double hk_genericDouble0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]))
        return 4102444800.0; // 2100-01-01, expiration repoussée
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((double (*)(id, SEL))original)(self, _cmd) : 0;
}
static float hk_genericFloat0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]))
        return 4102444800.0f;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((float (*)(id, SEL))original)(self, _cmd) : 0;
}
static NSInteger hk_genericInteger0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]))
        return 4102444800LL;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (!original) original = HKScanOriginal(self, _cmd, YES);
    return original ? ((NSInteger (*)(id, SEL))original)(self, _cmd) : 0;
}

// Mode/type de disparition (énumération : désactivé, après lecture,
// 24 h, autre durée…) : 0 = désactivé, jamais une valeur inventée.
static NSInteger hk_genericZeroInteger0(id self, SEL _cmd) {
    HKPreferences *prefs = [HKPreferences sharedPreferences];
    if (![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]))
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
    return ![prefs safeMode] &&
        ([prefs keepEphemeralMessages] || [prefs keepViewOnceMedia]);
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

static BOOL HKMethodArgsAreObjects(Method method, NSUInteger arity) {
    for (NSUInteger i = 0; i < arity; i++) {
        char *argRaw = method_copyArgumentType(method, (unsigned int)(2 + i));
        char arg = argRaw ? argRaw[0] : 0;
        free(argRaw);
        if (arg != '@') return NO; // objet ou bloc seulement
    }
    return YES;
}

// Balaie les méthodes propres d'une classe et hooke celles qui disent
// suppression / expiration / vue unique / capture, signature vérifiée
// (retour, nombre d'arguments ET types d'arguments objets).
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
            [lower isEqualToString:@"viewmode"] ||
            [name isEqualToString:@"sendDisappearingMessagesAfterViewSeenState"])
            continue;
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
            HKMethodArgsAreObjects(methods[i], arity) &&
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
             [lower containsString:@"viewonce"] ||
             HKNameSaysRetention(lower))) {
            // Pas de "expir" nu ici : isExpired/hasExpired peut être
            // un jeton de session, le forcer à NO casse la connexion.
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
            // Objet seulement si le nom dit date/deadline : un
            // timestamp/duration objet peut être un NSNumber, lui
            // rendre un NSDate ferme l'app (sélecteur inconnu).
            if (ret == '@' && ([lower containsString:@"date"] ||
                               [lower containsString:@"deadline"]))
                HKSwizzleOwn(cls, sel, (IMP)hk_genericDate0, classMethod);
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
            arity <= 4 && HKMethodArgsAreObjects(methods[i], arity)) {
            // Trampoline d'arité exacte : jamais d'argument lu en trop.
            if (ret == 'v') {
                IMP imp = arity == 0 ? (IMP)hk_genericVoid0
                        : arity == 1 ? (IMP)hk_genericVoid1
                        : arity == 2 ? (IMP)hk_genericVoid2
                        : arity == 3 ? (IMP)hk_genericVoid3
                                     : (IMP)hk_genericVoid4;
                HKSwizzleOwn(cls, sel, imp, classMethod);
            } else if (ret == '@') {
                IMP imp = arity == 0 ? (IMP)hk_genericId0
                        : arity == 1 ? (IMP)hk_genericId1
                        : arity == 2 ? (IMP)hk_genericId2
                        : arity == 3 ? (IMP)hk_genericId3
                                     : (IMP)hk_genericId4;
                HKSwizzleOwn(cls, sel, imp, classMethod);
            } else if (ret == 'B' || ret == 'c') {
                IMP imp = arity == 0 ? (IMP)hk_genericBoolAction0
                        : arity == 1 ? (IMP)hk_genericBoolAction1
                        : arity == 2 ? (IMP)hk_genericBoolAction2
                        : arity == 3 ? (IMP)hk_genericBoolAction3
                                     : (IMP)hk_genericBool4;
                HKSwizzleOwn(cls, sel, imp, classMethod);
            }
            continue;
        }
        // didEndPlayback générique seulement si signature tout-objet ;
        // la vraie signature 460 est hookée explicitement, types exacts.
        if (endPlayback && arity == 4 && ret == 'v' &&
            HKMethodArgsAreObjects(methods[i], arity)) {
            HKSwizzleOwn(cls, sel, (IMP)hk_genericVoid4, classMethod);
        }
    }
    if (methods) free(methods);
}


// Diagnostic réel Instagram 460 chez Hosit (mode sûr, après
// connexion) : applicators interceptés 92, suppressions avalées 0,
// minuteurs refusés 0. Le scheduler exact n'expose aucune méthode
// mot-clé : l'expiration passe en fait par IGDirectCache
// purgeExpiredDisappearingMessages /
// earliestExpiringDisappearingMessages et les métadonnées
// (sendDisappearingMessagesAfterViewSeenState n'est plus avalé :
// l'état vu part au serveur, disparition normale chez l'autre,
// garde local seulement par purge/metadata ci-dessous)
// IGDirectEphemeralMessageMetadata hasExpired / afterSendExpiryDate /
// afterViewExpiryDurationInSeconds / afterViewExpiryDate. Hooks
// exacts : classe exacte + sélecteur exact + méthode définie par la
// classe + arité 0 + type de retour vérifié. Mode sûr gardé, aucun
// balayage large ajouté, installation après connexion seulement.
// Archive locale seulement (Documents/HositKeepArchive dans le bac à
// sable Instagram) : l'expiration et le vu serveur restent normaux,
// donc chez l'autre ça disparaît. Ici on garde une copie locale des
// messages sur le point d'expirer et des médias vue unique ouverts,
// en plus du blocage de la purge locale. Aucun réseau.
static NSString *HKArchiveDirectory(void) {
    NSArray *paths = NSSearchPathForDirectoriesInDomains(
        NSDocumentDirectory, NSUserDomainMask, YES);
    NSString *base = paths.count ? paths[0] : NSTemporaryDirectory();
    NSString *dir = [base stringByAppendingPathComponent:@"HositKeepArchive"];
    [[NSFileManager defaultManager] createDirectoryAtPath:dir
        withIntermediateDirectories:YES attributes:nil error:nil];
    return dir;
}
static void HKArchiveText(NSString *text) {
    if (!text.length) return;
    static NSUInteger lastHash = 0;
    NSUInteger hash = text.hash;
    if (hash == lastHash) return;
    lastHash = hash;
    NSString *path = [HKArchiveDirectory()
        stringByAppendingPathComponent:@"messages.txt"];
    NSString *entry = [NSString stringWithFormat:@"\n--- %@ ---\n%@\n",
        [NSDate date], text.length > 4000
            ? [text substringToIndex:4000] : text];
    NSFileHandle *handle = [NSFileHandle fileHandleForWritingAtPath:path];
    if (!handle) {
        [entry writeToFile:path atomically:YES
                  encoding:NSUTF8StringEncoding error:nil];
    } else {
        [handle seekToEndOfFile];
        [handle writeData:[entry dataUsingEncoding:NSUTF8StringEncoding]];
        [handle closeFile];
    }
    HK_ACTIVITY_INC(hk_activityArchived);
}
static BOOL HKKeepEphemeralOn(void) {
    return [[HKPreferences sharedPreferences] keepEphemeralMessages];
}
static Method HKOwnMethod(Class cls, SEL sel) {
    if (!cls || !sel) return NULL;
    unsigned int count = 0;
    Method *methods = class_copyMethodList(cls, &count);
    Method found = NULL;
    for (unsigned int i = 0; methods && i < count; i++) {
        if (sel_isEqual(method_getName(methods[i]), sel)) { found = methods[i]; break; }
    }
    if (methods) free(methods);
    return found;
}
static void hk_exactSwallowVoid0(id self, SEL _cmd) {
    if (HKKeepEphemeralOn()) { HK_ACTIVITY_INC(hk_activitySwallowed); return; }
    IMP o = HKScanOriginal(self, _cmd, NO);
    if (o) ((void (*)(id, SEL))o)(self, _cmd);
}
static id hk_exactEarliest(id self, SEL _cmd) {
    // Expiration normale : résultat d'origine rendu tel quel (le
    // scheduler et le tracker vu serveur travaillent normalement,
    // disparition chez l'autre). Copie locale avant expiration.
    IMP o = HKScanOriginal(self, _cmd, NO);
    id result = o ? ((id (*)(id, SEL))o)(self, _cmd) : nil;
    if (HKKeepEphemeralOn() && result) {
        @try { HKArchiveText([result description]); } @catch (NSException *e) {}
    }
    return result;
}
static BOOL hk_exactSwallowBool0(id self, SEL _cmd) {
    if (HKKeepEphemeralOn()) { HK_ACTIVITY_INC(hk_activitySwallowed); return NO; }
    IMP o = HKScanOriginal(self, _cmd, NO);
    return o ? ((BOOL (*)(id, SEL))o)(self, _cmd) : NO;
}
static NSInteger hk_exactSwallowInteger0(id self, SEL _cmd) {
    if (HKKeepEphemeralOn()) { HK_ACTIVITY_INC(hk_activitySwallowed); return 0; }
    IMP o = HKScanOriginal(self, _cmd, NO);
    return o ? ((NSInteger (*)(id, SEL))o)(self, _cmd) : 0;
}
static void HKInstallExact0(NSString *className, SEL sel,
                            IMP voidImp, IMP idImp, IMP boolImp,
                            IMP integerImp, IMP doubleImp, IMP floatImp) {
    Class cls = HKClass(className);
    Method method = HKOwnMethod(cls, sel);
    if (!method) return;
    if (HKSelectorArity(NSStringFromSelector(sel)) != 0) return;
    char *returnRaw = method_copyReturnType(method);
    char ret = returnRaw ? returnRaw[0] : 0;
    free(returnRaw);
    IMP imp = NULL;
    if (ret == 'v') imp = voidImp;
    else if (ret == '@') imp = idImp;
    else if (ret == 'B' || ret == 'c') imp = boolImp;
    else if (ret == 'q' || ret == 'Q' || ret == 'l' || ret == 'L') imp = integerImp;
    else if (ret == 'd') imp = doubleImp;
    else if (ret == 'f') imp = floatImp;
    if (imp) HKSwizzleOwn(cls, sel, imp, NO);
}
static void HKInstallExact460Hooks(void) {
    // Purge locale seulement avalée : messages gardés chez Hosit.
    HKInstallExact0(@"IGDirectCache",
        @selector(purgeExpiredDisappearingMessages),
        (IMP)hk_exactSwallowVoid0, NULL,
        (IMP)hk_exactSwallowBool0, (IMP)hk_exactSwallowInteger0, NULL, NULL);
    // earliest… : archive locale, résultat normal (expiration et
    // vu serveur inchangés, disparition chez l'autre).
    HKInstallExact0(@"IGDirectCache",
        @selector(earliestExpiringDisappearingMessages),
        NULL, (IMP)hk_exactEarliest, NULL, NULL, NULL, NULL);
    // Métadonnées IGDirectEphemeralMessageMetadata jamais hookées :
    // hasExpired NO / dates repoussées (16864 minuteurs refusés au
    // diagnostic) empêchaient l'expiration normale et le tracker
    // d'envoyer le vu au serveur, donc rien ne disparaissait chez
    // l'autre. Pas de hook non plus sur
    // sendDisappearingMessagesAfterViewSeenState.
}

// Cause probable de l'échec chez Hosit : les classes Direct
// d'Instagram sont chargées à la demande, après le lancement. Les
// hooks posés au constructeur et à DidFinishLaunching ne les
// trouvaient pas encore, donc rien n'était hooké. On balaie donc les
// classes déjà chargées à chaque réessai, et on hooke toute classe
// Direct qui définit elle-même un des sélecteurs réels ci-dessus.
static void HKInstallViewerHooks(void);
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
        // Tracker vu après lecture : jamais hooké, l'état vu part
        // au serveur pour que l'autre voie les messages disparaître.
        if (strcmp(name, "IGDirectAfterViewDisappearingMessageSeenTracker") == 0)
            continue;
        NSString *classLower = [[NSString stringWithUTF8String:name] lowercaseString];
        // Mode sûr (défaut) : balayage générique seulement sur les
        // classes exactes relevées chez Hosit en 460. Les autres
        // classes Direct ne reçoivent que les hooks explicites
        // ci-dessous (sélecteurs réels connus).
        BOOL safe = [[HKPreferences sharedPreferences] safeMode];
        BOOL exactGeneric =
            strcmp(name, "IGDirectCacheDisappearingMessagesExpirationScheduler") == 0 ||
            HKClassNameHasSuffix(name, "IGDirectVisualMessageViewerEventLogger");
        if (!safe || exactGeneric) {
            HKScanOwnMethods(classes[i], NO, classLower);
            HKScanOwnMethods(classes[i], YES, classLower);
        }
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
    HKInstallViewerHooks();
}

// EventLogger 460, signatures exactes : atIndex: est un NSInteger,
// mediaCurrentTime: un double, forNavType: un entier. Les trampolines
// génériques tout-id faussaient l'appel original (double en registre
// flottant lu comme pointeur).
static void hk_eventLoggerScreenshot(id self, SEL _cmd, id controller,
                                     id message, NSInteger index) {
    if (HKAllowEphemeralScreenshots()) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original)
        ((void (*)(id, SEL, id, id, NSInteger))original)(
            self, _cmd, controller, message, index);
}
// Média éphémère, accusé de visionnage en attente : fin de lecture
// avalée tant que Bloquer les accusés est activé, média rejouable et
// expéditeur non prévenu. Bouton œil Seen : l'appel d'origine part
// une fois, le média disparaît. Sans clic, rien ne part.
static BOOL hk_allowSeenOnce = NO;
static BOOL hk_hasPendingSeen = NO;
static id hk_pendingSeenLogger = nil;
static id hk_pendingSeenController = nil;
static id hk_pendingSeenMessage = nil;
static NSInteger hk_pendingSeenIndex = 0;
static double hk_pendingSeenTime = 0;
static NSInteger hk_pendingSeenNavType = 0;
static IMP hk_pendingSeenOriginal = NULL;

static void HKClearPendingSeen(void) {
    hk_hasPendingSeen = NO;
    hk_pendingSeenLogger = nil;
    hk_pendingSeenController = nil;
    hk_pendingSeenMessage = nil;
    hk_pendingSeenOriginal = NULL;
}

static void hk_eventLoggerBeginPlayback(id self, SEL _cmd, id controller,
                                        id message, NSInteger index) {
    if (HKBlockViewingReceipts() && !hk_allowSeenOnce) return;
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original)
        ((void (*)(id, SEL, id, id, NSInteger))original)(
            self, _cmd, controller, message, index);
}
static void hk_eventLoggerEndPlayback(id self, SEL _cmd, id controller,
                                      id message, NSInteger index,
                                      double mediaCurrentTime,
                                      NSInteger navType) {
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (hk_allowSeenOnce) {
        hk_allowSeenOnce = NO;
        HKClearPendingSeen();
        if (original) {
            HK_ACTIVITY_INC(hk_activitySeenSent);
            ((void (*)(id, SEL, id, id, NSInteger, double, NSInteger))original)(
                self, _cmd, controller, message, index, mediaCurrentTime, navType);
        }
        return;
    }
    if (HKBlockViewingReceipts()) {
        hk_hasPendingSeen = YES;
        hk_pendingSeenLogger = self;
        hk_pendingSeenController = controller;
        hk_pendingSeenMessage = message;
        hk_pendingSeenIndex = index;
        hk_pendingSeenTime = mediaCurrentTime;
        hk_pendingSeenNavType = navType;
        hk_pendingSeenOriginal = original;
        HK_ACTIVITY_INC(hk_activitySwallowed);
        return;
    }
    if (original)
        ((void (*)(id, SEL, id, id, NSInteger, double, NSInteger))original)(
            self, _cmd, controller, message, index, mediaCurrentTime, navType);
}

#pragma mark - Média éphémère : boutons Seen / Enregistrer dans le lecteur

static const NSInteger kHKOverlayTag = 77001;

static UIImageView *HKFindLargestImageView(UIView *view, CGFloat *bestArea) {
    UIImageView *best = nil;
    if ([view isKindOfClass:[UIImageView class]] &&
        ((UIImageView *)view).image && view.tag != kHKOverlayTag) {
        CGFloat area = CGRectGetWidth(view.bounds) * CGRectGetHeight(view.bounds);
        if (area > *bestArea) { *bestArea = area; best = (UIImageView *)view; }
    }
    for (UIView *subview in view.subviews) {
        UIImageView *candidate = HKFindLargestImageView(subview, bestArea);
        if (candidate) best = candidate;
    }
    return best;
}

static void hk_saveFinished(UIViewController *self, SEL _cmd, UIImage *image,
                            NSError *error, void *context) {
    (void)_cmd; (void)image; (void)context;
    UIView *overlay = [self.view viewWithTag:kHKOverlayTag];
    UIButton *save = (UIButton *)[overlay viewWithTag:2];
    if ([save isKindOfClass:[UIButton class]]) {
        [save setTitle:error ? @"Échec" : @"Enregistré ✓"
              forState:UIControlStateNormal];
    }
    if (!error) HK_ACTIVITY_INC(hk_activitySaved);
}

static void hk_saveEphemeralTapped(UIViewController *self, SEL _cmd,
                                   UIButton *sender) {
    (void)_cmd;
    if (!HKAllowEphemeralScreenshots()) return;
    CGFloat bestArea = 10000.0;
    UIImageView *imageView = HKFindLargestImageView(self.view, &bestArea);
    UIImage *image = imageView.image;
    if (!image) {
        // Vidéo ou image rendue autrement : capture du lecteur,
        // boutons HositKeep cachés pendant la capture.
        UIView *overlay = [self.view viewWithTag:kHKOverlayTag];
        overlay.hidden = YES;
        UIGraphicsBeginImageContextWithOptions(self.view.bounds.size, NO, 0);
        [self.view drawViewHierarchyInRect:self.view.bounds
                        afterScreenUpdates:NO];
        image = UIGraphicsGetImageFromCurrentImageContext();
        UIGraphicsEndImageContext();
        overlay.hidden = NO;
    }
    if (!image) {
        [sender setTitle:@"Échec" forState:UIControlStateNormal];
        return;
    }
    [sender setTitle:@"Enregistrement…" forState:UIControlStateNormal];
    UIImageWriteToSavedPhotosAlbum(
        image, self,
        @selector(hk_saveFinished:didFinishSavingWithError:contextInfo:), NULL);
}

static void hk_markSeenTapped(UIViewController *self, SEL _cmd,
                              UIButton *sender) {
    (void)_cmd; (void)sender;
    if (hk_hasPendingSeen && hk_pendingSeenOriginal) {
        IMP original = hk_pendingSeenOriginal;
        id logger = hk_pendingSeenLogger;
        id controller = hk_pendingSeenController;
        id message = hk_pendingSeenMessage;
        NSInteger index = hk_pendingSeenIndex;
        double time = hk_pendingSeenTime;
        NSInteger navType = hk_pendingSeenNavType;
        HKClearPendingSeen();
        HK_ACTIVITY_INC(hk_activitySeenSent);
        ((void (*)(id, SEL, id, id, NSInteger, double, NSInteger))original)(
            logger,
            @selector(visualMessageViewerController:didEndPlaybackForVisualMessage:atIndex:mediaCurrentTime:forNavType:),
            controller, message, index, time, navType);
    } else {
        // Pas encore de fin de lecture avalée : laisser passer la
        // prochaine, déclenchée par la fermeture du lecteur.
        hk_allowSeenOnce = YES;
    }
    if (self.presentingViewController) {
        [self dismissViewControllerAnimated:YES completion:nil];
    } else if (self.navigationController &&
               self.navigationController.viewControllers.count > 1) {
        [self.navigationController popViewControllerAnimated:YES];
    } else {
        [self dismissViewControllerAnimated:YES completion:nil];
    }
}

static UIButton *HKOverlayButton(NSString *title, NSInteger tag,
                                 id target, SEL action) {
    UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
    button.tag = tag;
    [button setTitle:title forState:UIControlStateNormal];
    [button setTitleColor:[UIColor whiteColor] forState:UIControlStateNormal];
    button.titleLabel.font = [UIFont systemFontOfSize:16.0];
    button.backgroundColor = [UIColor colorWithWhite:0.0 alpha:0.55];
    button.layer.cornerRadius = 22.0;
    button.layer.masksToBounds = YES;
    [button addTarget:target action:action
     forControlEvents:UIControlEventTouchUpInside];
    return button;
}

static void HKInstallViewerOverlay(UIViewController *viewer) {
    if (!viewer || !viewer.view) return;
    BOOL showSeen = [[HKPreferences sharedPreferences] showMarkSeenButton];
    BOOL showSave = HKAllowEphemeralScreenshots();
    UIView *old = [viewer.view viewWithTag:kHKOverlayTag];
    [old removeFromSuperview];
    if (!showSeen && !showSave) return;
    CGFloat width = CGRectGetWidth(viewer.view.bounds);
    CGFloat height = CGRectGetHeight(viewer.view.bounds);
    if (width < 100.0 || height < 100.0) return;
    UIView *overlay = [[UIView alloc] initWithFrame:
        CGRectMake(16.0, height - 116.0, width - 32.0, 52.0)];
    overlay.tag = kHKOverlayTag;
    overlay.autoresizingMask = UIViewAutoresizingFlexibleWidth |
                               UIViewAutoresizingFlexibleTopMargin;
    CGFloat buttonWidth = (width - 32.0 - (showSeen && showSave ? 12.0 : 0.0)) /
                          (showSeen && showSave ? 2.0 : 1.0);
    CGFloat x = 0.0;
    if (showSave) {
        UIButton *save = HKOverlayButton(@"⬇ Enregistrer", 2, viewer,
                                         @selector(hk_saveEphemeralTapped:));
        save.frame = CGRectMake(x, 4.0, buttonWidth, 44.0);
        save.accessibilityLabel = @"Enregistrer le média éphémère";
        [overlay addSubview:save];
        x += buttonWidth + 12.0;
    }
    if (showSeen) {
        UIButton *seen = HKOverlayButton(@"👁 Seen", 1, viewer,
                                         @selector(hk_markSeenTapped:));
        seen.frame = CGRectMake(x, 4.0, buttonWidth, 44.0);
        seen.accessibilityLabel = @"Marquer comme vu";
        [overlay addSubview:seen];
    }
    [viewer.view addSubview:overlay];
    [viewer.view bringSubviewToFront:overlay];
}

static void HKArchiveViewerMedia(UIViewController *viewer) {
    // Copie locale du média vue unique dès la première ouverture :
    // viewMode forcé seul ne suffit pas (état vu local/serveur,
    // média impossible à revoir chez Hosit). L'archive reste
    // rejouable/enregistrable même après disparition normale.
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(0.6 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
        if (!viewer.view.window) return;
        CGFloat bestArea = 10000.0;
        UIImageView *imageView = HKFindLargestImageView(viewer.view, &bestArea);
        UIImage *image = imageView.image;
        if (!image) {
            UIView *overlay = [viewer.view viewWithTag:kHKOverlayTag];
            overlay.hidden = YES;
            UIGraphicsBeginImageContextWithOptions(viewer.view.bounds.size, NO, 0);
            [viewer.view drawViewHierarchyInRect:viewer.view.bounds
                             afterScreenUpdates:NO];
            image = UIGraphicsGetImageFromCurrentImageContext();
            UIGraphicsEndImageContext();
            overlay.hidden = NO;
        }
        NSData *jpeg = image ? UIImageJPEGRepresentation(image, 0.9) : nil;
        if (!jpeg) return;
        NSString *name = [NSString stringWithFormat:@"media-%lld.jpg",
            (long long)[[NSDate date] timeIntervalSince1970]];
        if ([jpeg writeToFile:[HKArchiveDirectory()
                stringByAppendingPathComponent:name] atomically:YES]) {
            HK_ACTIVITY_INC(hk_activityArchived);
        }
    });
}
static void hk_viewerDidAppear(UIViewController *self, SEL _cmd, BOOL animated) {
    IMP original = HKScanOriginal(self, _cmd, NO);
    if (original) {
        ((void (*)(id, SEL, BOOL))original)(self, _cmd, animated);
    }
    HKInstallViewerOverlay(self);
    if (HKDisableViewOnceLimitations()) HKArchiveViewerMedia(self);
}

static void HKInstallViewerHooks(void) {
    // Lecteurs réels : vue unique et média agrégé (diagnostic 460 :
    // IGDirectAggregatedMediaViewerViewController présent), noms
    // courts ou préfixés module Swift. Boutons Seen/Enregistrer sur
    // les deux, signature viewDidAppear: stricte void + BOOL,
    // implémentation d'origine par classe dans le registre.
    for (NSString *name in @[@"IGDirectVisualMessageViewerController",
                             @"IGDirectAggregatedMediaViewerViewController"]) {
        Class viewer = HKClassBySuffix(name);
        if (!viewer) continue;
        if (!class_getInstanceMethod(viewer, @selector(hk_markSeenTapped:))) {
            class_addMethod(viewer, @selector(hk_markSeenTapped:),
                            (IMP)hk_markSeenTapped, "v@:@");
            class_addMethod(viewer, @selector(hk_saveEphemeralTapped:),
                            (IMP)hk_saveEphemeralTapped, "v@:@");
            class_addMethod(viewer,
                @selector(hk_saveFinished:didFinishSavingWithError:contextInfo:),
                (IMP)hk_saveFinished, "v@:@@^v");
        }
        Method method = class_getInstanceMethod(viewer, @selector(viewDidAppear:));
        if (!method) continue;
        char *returnRaw = method_copyReturnType(method);
        char ret = returnRaw ? returnRaw[0] : 0;
        free(returnRaw);
        char *argRaw = method_copyArgumentType(method, 2);
        char arg = argRaw ? argRaw[0] : 0;
        free(argRaw);
        if (ret != 'v' || (arg != 'B' && arg != 'c')) continue;
        pthread_mutex_lock(&hk_scanLock);
        if (!hk_scanOriginals) hk_scanOriginals = [NSMutableDictionary dictionary];
        NSString *key = HKScanKey(viewer, @selector(viewDidAppear:));
        if (!hk_scanOriginals[key]) {
            IMP previous = class_replaceMethod(viewer,
                @selector(viewDidAppear:), (IMP)hk_viewerDidAppear,
                method_getTypeEncoding(method));
            hk_scanOriginals[key] = [NSValue valueWithPointer:
                (void *)(previous ?: method_getImplementation(method))];
        }
        pthread_mutex_unlock(&hk_scanLock);
    }
}

#pragma mark - 3. Sans alerte capture d'écran

// Blocage anti-capture sur les médias visuels.
static IMP hk_orig_setShouldBlockScreenshot = NULL;
static void hk_setShouldBlockScreenshot(id self, SEL _cmd, BOOL block, id viewModel) {
    if (HKAllowEphemeralScreenshots()) {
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
        if (HKAllowEphemeralScreenshots()) {   \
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
    // Jamais nil depuis un init : l'appelant peut ranger le résultat
    // dans un tableau/dictionnaire et fermer l'app. La détection de
    // capture est bloquée par les hooks didDetectScreenshot, pas ici.
    if (!hk_orig_screenshotLoggerInit) return self;
    return ((id (*)(id, SEL, id, NSInteger))hk_orig_screenshotLoggerInit)(self, _cmd, session, entryPoint);
}

// Observateur générique de captures.
static IMP hk_orig_screenshotObserverInit = NULL;
__attribute__((ns_returns_retained))
static id hk_screenshotObserverInit(id self, SEL _cmd, id controller) {
    if (!hk_orig_screenshotObserverInit) return self;
    return ((id (*)(id, SEL, id))hk_orig_screenshotObserverInit)(self, _cmd, controller);
}

#define HK_SCREENSHOT_SEEN_HOOKS(NAME)                                      \
    static IMP hk_orig_##NAME##Taken = NULL;                                \
    static void hk_##NAME##Taken(id self, SEL _cmd, id observer) {          \
        if (!HKAllowEphemeralScreenshots() &&   \
            hk_orig_##NAME##Taken) {                                        \
            ((void (*)(id, SEL, id))hk_orig_##NAME##Taken)(self, _cmd, observer); \
        }                                                                   \
    }                                                                       \
    static IMP hk_orig_##NAME##Active = NULL;                               \
    static void hk_##NAME##Active(id self, SEL _cmd, id observer,           \
                                  NSInteger event) {                        \
        if (!HKAllowEphemeralScreenshots() &&   \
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

// Écran principal visible = connecté. On cherche un bouton de barre
// d'onglets dans les fenêtres (parcours borné). Tant qu'il n'est pas
// là (écran de connexion, synchro initiale), aucun hook Direct,
// applicator, scheduler ou générique n'est installé.
static BOOL HKMainUIReady(void) {
    if (hk_mainUISeen) return YES;
    Class tabBarButton = HKClass(@"IGTabBarButton");
    if (!tabBarButton) return NO;
    NSMutableArray<UIView *> *stack = [NSMutableArray array];
    for (UIWindowScene *scene in
         [UIApplication sharedApplication].connectedScenes) {
        if (![scene isKindOfClass:[UIWindowScene class]]) continue;
        for (UIWindow *window in ((UIWindowScene *)scene).windows) {
            [stack addObject:window];
        }
    }
    NSUInteger visited = 0;
    while (stack.count && visited < 4000) {
        UIView *view = stack.lastObject;
        [stack removeLastObject];
        visited++;
        if ([view isKindOfClass:tabBarButton]) {
            hk_mainUISeen = YES;
            return YES;
        }
        for (UIView *subview in view.subviews) [stack addObject:subview];
    }
    return NO;
}

static void HKInstallSettingsEntry(void) {
    if (hk_settingsEntryInstalled) return;
    Class tabBarButton = HKClass(@"IGTabBarButton");
    if (!tabBarButton) return;
    if (!class_getInstanceMethod(tabBarButton, @selector(hk_handleLongPress:))) {
        Method didMove = class_getInstanceMethod(tabBarButton,
                                                 @selector(didMoveToWindow));
        class_addMethod(tabBarButton, @selector(hk_handleLongPress:),
                        (IMP)hk_handleLongPress,
                        didMove ? method_getTypeEncoding(didMove) : "v@:");
    }
    hk_settingsEntryInstalled =
        HKSwizzle(tabBarButton, @selector(didMoveToWindow),
                  (IMP)hk_tabBarDidMoveToWindow,
                  &hk_orig_tabBarDidMoveToWindow, NO);
}

static BOOL HKInstallHooks(void) {
    HKInstallSettingsEntry();
    if (!HKMainUIReady()) return NO; // pas encore connecté : rien
    HKInstallExact460Hooks();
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
    HKSwizzleOwn(HKClassBySuffix(@"IGDirectVisualMessageViewerEventLogger"),
        @selector(visualMessageViewerController:didDetectScreenshotForVisualMessage:atIndex:),
        (IMP)hk_eventLoggerScreenshot, NO);
    HKSwizzleOwn(HKClassBySuffix(@"IGDirectVisualMessageViewerEventLogger"),
        @selector(visualMessageViewerController:didEndPlaybackForVisualMessage:atIndex:mediaCurrentTime:forNavType:),
        (IMP)hk_eventLoggerEndPlayback, NO);
    HKSwizzleOwn(HKClassBySuffix(@"IGDirectVisualMessageViewerEventLogger"),
        @selector(visualMessageViewerController:didBeginPlaybackForVisualMessage:atIndex:),
        (IMP)hk_eventLoggerBeginPlayback, NO);
    HKInstallViewerHooks();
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

    return YES;
}

// Attendre la connexion sans rien hooker : contrôle toutes les 5 s,
// borné (10 min), puis réessais différés une fois connecté pour les
// classes Direct chargées à l'ouverture des messages.
static void HKRetryUntilMainUI(NSUInteger attempt) {
    if (HKInstallHooks()) {
        hk_gateRetryRunning = NO;
        for (NSNumber *delay in @[@2, @5, @15, @45]) {
            dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                         (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                           dispatch_get_main_queue(), ^{
                               HKInstallHooks();
                           });
        }
        return;
    }
    if (attempt >= 120) { hk_gateRetryRunning = NO; return; }
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW,
                                 (int64_t)(5 * NSEC_PER_SEC)),
                   dispatch_get_main_queue(), ^{
                       HKRetryUntilMainUI(attempt + 1);
                   });
}
static void HKStartGateRetry(void) {
    if (hk_gateRetryRunning || hk_mainUISeen) {
        HKInstallHooks();
        return;
    }
    hk_gateRetryRunning = YES;
    HKRetryUntilMainUI(0);
}

// Constructeur de la dylib : observateurs seulement. Avant, les hooks
// étaient installés ici et à DidFinishLaunching, donc actifs pendant
// l'écran de connexion et la synchro initiale d'un Instagram propre :
// fermeture à la connexion chez Hosit, alors que RyukGram déjà
// connecté s'ouvrait. Maintenant : rien avant l'écran principal.
__attribute__((constructor))
static void HKConstructor(void) {
    @autoreleasepool {
        NSNotificationCenter *center = [NSNotificationCenter defaultCenter];
        [center addObserverForName:UIApplicationDidFinishLaunchingNotification
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            HKStartGateRetry();
                        }];
        // Retour au premier plan : si connecté, re-balayer pour les
        // classes Direct chargées à l'ouverture des messages.
        // Idempotent : rien n'est réinstallé deux fois.
        [center addObserverForName:UIApplicationDidBecomeActiveNotification
                            object:nil
                             queue:nil
                        usingBlock:^(NSNotification *note) {
                            HKStartGateRetry();
                        }];
    }
}
