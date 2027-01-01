#!/usr/bin/env python3
"""Vérifications HositKeep avant livraison.

1. Fichiers requis présents, Makefile/plist/control cohérents.
2. Compatibilité entre fichiers : clés de préférences, sélecteurs,
   classes hookées et réglages correspondent entre .h, .m et Tweak.x.
3. Équilibre accolades/parenthèses/crochets de chaque source.
4. Syntaxe Objective-C vérifiée par clang avec des en-têtes factices
   (tests/stubs) : Tweak.x est de l'Objective-C plain, sans Logos.
5. Scénarios : chaque fonction a son interrupteur, défaut activé,
   hooks défensifs (classe et méthode vérifiées, aucun substrate),
   aucune permission, aucun réseau, aucun timer.
"""
import pathlib
import plistlib
import re
import subprocess
import sys

ROOT = pathlib.Path(__file__).resolve().parent.parent
FAILURES = []


def check(label, condition):
    print(("OK   " if condition else "ÉCHEC") + " " + label)
    if not condition:
        FAILURES.append(label)


def read(rel):
    return (ROOT / rel).read_text(encoding="utf-8")


# 1. Fichiers requis
for rel in ["Makefile", "control", "HositKeep.plist", "build.sh", "README.md",
            "src/Tweak.x", "src/HKPreferences.h", "src/HKPreferences.m",
            "src/HKSettingsViewController.h", "src/HKSettingsViewController.m"]:
    check(f"fichier présent : {rel}", (ROOT / rel).is_file())

makefile = read("Makefile")
for src in ["src/Tweak.x", "src/HKPreferences.m", "src/HKSettingsViewController.m"]:
    check(f"Makefile compile {src}", src in makefile)
check("Makefile cible Instagram", "INSTALL_TARGET_PROCESSES = Instagram" in makefile)
# Cause du plantage au lancement : tweak.mk lie CydiaSubstrate, absent
# dans une application injectée sans jailbreak (GBox). La dylib doit
# être une bibliothèque autonome, hooks via le runtime ObjC.
check("Makefile bibliothèque autonome (library.mk)", "library.mk" in makefile)
check("Makefile sans tweak.mk / CydiaSubstrate", "include $(THEOS_MAKE_PATH)/tweak.mk" not in makefile)
workflow = read(".github/workflows/build.yml")
check("fabrication refuse une dylib liée à CydiaSubstrate",
      "otool -L" in workflow and "substrate" in workflow.lower())

with open(ROOT / "HositKeep.plist", "rb") as fh:
    plist = plistlib.load(fh)
check("plist filtre com.burbn.instagram",
      plist["Filter"]["Bundles"] == ["com.burbn.instagram"])

control = read("control")
check("control package", "Package: com.hosit.hositkeep" in control)

tweak = read("src/Tweak.x")
prefs_h = read("src/HKPreferences.h")
prefs_m = read("src/HKPreferences.m")
settings_m = read("src/HKSettingsViewController.m")

# 2. Compatibilité entre fichiers
keys = ["HKPrefKeepEphemeralMessages", "HKPrefKeepViewOnceMedia",
        "HKPrefDisableScreenshotAlert", "HKPrefSafeMode",
        "HKPrefBlockViewingReceipts", "HKPrefDisableViewOnceLimitations",
        "HKPrefAllowEphemeralScreenshots", "HKPrefShowMarkSeenButton"]
settings_keys = ["HKPrefKeepEphemeralMessages", "HKPrefSafeMode",
        "HKPrefBlockViewingReceipts", "HKPrefDisableViewOnceLimitations",
        "HKPrefAllowEphemeralScreenshots", "HKPrefShowMarkSeenButton"]
for key in keys:
    check(f"clé déclarée {key}", key in prefs_h)
    check(f"clé définie {key}", key in prefs_m)
    check(f"défaut activé {key}", f"{key}: @YES" in prefs_m)
for key in settings_keys:
    check(f"clé dans les réglages {key}", key in settings_m)

for getter in ["keepEphemeralMessages", "keepViewOnceMedia", "disableScreenshotAlert", "safeMode",
               "blockViewingReceipts", "disableViewOnceLimitations",
               "allowEphemeralScreenshots", "showMarkSeenButton"]:
    check(f"getter {getter} déclaré", getter in prefs_h)
    check(f"getter {getter} utilisé dans les hooks", getter in tweak)

# Classes Instagram hookées (relevées dans les sources publiques actuelles)
for cls in ["IGDirectRealtimeIrisThreadDelta", "IGDirectMessageUpdate",
            "IGDirectVisualMessage", "IGStoryViewerContainerView",
            "IGDirectVisualMessageViewerSession",
            "IGDirectVisualMessageReplayService",
            "IGDirectVisualMessageReportService",
            "IGDirectVisualMessageScreenshotSafetyLogger",
            "IGScreenshotObserver", "IGDirectMediaViewerViewController",
            "IGStoryViewerViewController",
            "IGDirectVisualMessageViewerController", "IGTabBarButton"]:
    check(f"hook {cls}", f'HKClass(@"{cls}")' in tweak)

# Hooks défensifs : runtime ObjC, classe ET méthode vérifiées, aucun
# Logos / substrate (cause du plantage au lancement via GBox)
check("aucun Logos %hook", "%hook" not in tweak)
check("aucun %ctor Logos", "%ctor" not in tweak)
check("échange d'implémentations runtime", "class_replaceMethod" in tweak)
check("méthode vérifiée avant hook", "class_getInstanceMethod" in tweak
      and "class_getClassMethod" in tweak)
check("constructeur dylib", "__attribute__((constructor))" in tweak)
check("réessai après lancement application",
      "UIApplicationDidFinishLaunchingNotification" in tweak)
# Cause probable échec chez Hosit : classes Direct chargées à la
# demande après le lancement, hooks posés trop tôt jamais installés.
check("balayage classes Direct chargées tard",
      "objc_copyClassList" in tweak and "HKScanDirectClasses" in tweak)
check("hook seulement méthode définie par la classe",
      "class_copyMethodList" in tweak and "HKSwizzleOwn" in tweak)
check("sélecteurs réels SCInsta balayés",
      "removeItemWithMessageId:" in tweak
      and "removeMessageWithMessageId:" in tweak
      and "@selector(viewMode)" in tweak)
check("réessai retour premier plan",
      "UIApplicationDidBecomeActiveNotification" in tweak)
check("réessais différés uniques", "dispatch_after" in tweak)
check("registre origine par classe", "hk_scanOriginals" in tweak)
# Chemins Albrhi public (410/439/441, mentions 450/456), pas de source 460
for cls in ["IGDirectRealtimeIrisDeltaApplicator", "IGDirectCacheUpdatesApplicator",
            "MDCoreDelta", "IGDirectPublishedMessageVisualMediaInfo"]:
    check(f"chemin suppression {cls}", cls in tweak)
for sel in ["_applyThreadUpdates:", "_applyThreadUpdates:appliedInMemoryBlock:",
            "_applyThreadUpdates:completion:",
            "_applyThreadUpdates:completion:userAccess:",
            "matchAddMessageDelta:deleteThreadDelta:createReactionDelta:deleteMessageDelta:deleteReactionDelta:",
            "_removeMessages_messageKeys"]:
    check(f"sélecteur suppression {sel}", sel in tweak)
check("diagnostic réglages classes Direct",
      "buildDiagnosticLines" in settings_m and "objc_copyClassList" in settings_m
      and "Diagnostic Instagram" in settings_m)
check("diagnostic sans réseau", "NSURLSession" not in settings_m)
# Classes réelles Instagram 460 (captures diagnostic Hosit)
for cls in ["IGDirectCacheDisappearingMessagesExpirationScheduler",
            "IGDirectVisualMessageViewerEventLogger",
            "IGDirectQuickSyncDeltaApplicator", "IGDirectCache"]:
    check(f"classe 460 {cls}", cls in tweak or cls in settings_m or cls in tweak)
check("scheduler expiration hooké générique",
      "IGDirectCacheDisappearingMessagesExpirationScheduler" in tweak
      and 'containsString:@"expir"' in tweak
      and "HKScanOwnMethods" in tweak)
check("event logger screenshot 460",
      'HKClassBySuffix(@"IGDirectVisualMessageViewerEventLogger")' in tweak
      and "didEndPlaybackForVisualMessage" in tweak
      and "HKClassNameHasSuffix" in tweak)
check("hooks génériques signature vérifiée",
      "method_copyReturnType" in tweak and "HKSelectorArity" in tweak
      and "hk_genericVoid3" in tweak and "hk_genericBool0" in tweak)
check("désamorçage anti-cycle champs remove",
      "HKDefuseRec" in tweak and "NSMutableSet" in tweak)
check("diagnostic ciblé mots-clés",
      "viewonce" in settings_m and "screenshot" in settings_m
      and "aucun sélecteur connu" not in settings_m)
check("diagnostic bouton copier",
      "copyDiagnostic" in settings_m and "UIPasteboard" in settings_m
      and "Copier" in settings_m)
# Disparition après lecture (réglage Instagram de Hosit) : le minuteur
# part d'un événement seen/read, pas seulement d'une suppression.
check("après lu : déclencheur seen/read classes expiration",
      "HKNameSaysAfterRead" in tweak and "afterseen" in tweak
      and "afterread" in tweak and "HKShouldSwallow(self, _cmd)" in tweak)
check("après lu : scheduler avale seen/viewed",
      'containsString:@"seen"' in tweak
      and 'containsString:@"viewed"' in tweak)
check("après lu : date/durée disparition repoussée",
      "expiryValue" in tweak and "timetolive" in tweak)
check("après lu : actions 4 arguments / retour BOOL",
      "hk_genericId4" in tweak and "hk_genericBool4" in tweak
      and "arity <= 4" in tweak)
# Theos/clang refuse un ternaire entre fonctions d'arités différentes
# casté seulement de l'extérieur : chaque branche doit être (IMP).
check("trampolines arité exacte, aucun argument lu en trop",
      "hk_genericVoid0" in tweak and "hk_genericVoid1" in tweak
      and "hk_genericId0" in tweak and "hk_genericBoolAction0" in tweak
      and "(IMP)(arity == 4 ?" not in tweak)
check("après lu : diagnostic seen et réglage libellé",
      "afterseen" in settings_m
      and "après lecture" in settings_m)
# Tous minuteurs de disparition, pas seulement après lecture ni 24 h :
# durée programmée quelconque, rétention/durée de vie, setters, champs
# numériques (86400 s pour 24 h) et clés de dictionnaire.
check("tous minuteurs : rétention/durée de vie/compte à rebours",
      "HKNameSaysRetention" in tweak and "retention" in tweak
      and "lifetime" in tweak and "countdown" in tweak)
check("tous minuteurs : setters date/durée avalés, désactivation passe",
      "hk_setterId1" in tweak and "hk_setterDouble1" in tweak
      and "hk_setterInteger1" in tweak and "hk_setterBool1" in tweak
      and "method_copyArgumentType" in tweak)
check("tous minuteurs : mode énumération forcé désactivé",
      "hk_genericZeroInteger0" in tweak)
check("désamorçage sans écriture mémoire ni clés dictionnaire",
      "ivar_getOffset" not in tweak and "removeObjectForKey" not in tweak
      and "86400" in tweak)
check("tous minuteurs : programmation hors scheduler",
      "scheduledRemoval" in tweak)
check("tous minuteurs : diagnostic et libellé",
      "retention" in settings_m and "lifetime" in settings_m
      and "tous minuteurs de disparition" in settings_m
      and "24 h et autres durées" in settings_m)

# Principe Watusi/WAImmortal transposé : état des hooks réellement
# appelés dans le diagnostic, sans donnée de conversation.
check("état des hooks dans le diagnostic",
      "HKHookActivitySummary" in tweak
      and "HKHookActivitySummary" in settings_m
      and "hk_activityApplicator" in tweak
      and "hk_activitySwallowed" in tweak
      and "Classes clés présentes" in tweak)

# Fermeture à la connexion (Instagram déchiffré propre, sans tweak OK,
# RyukGram déjà connecté OK) : rien avant l'écran principal, mode sûr
# par défaut, signatures strictes, registre protégé entre threads.
ctor = tweak[tweak.index("__attribute__((constructor))"):]
check("constructeur observateurs seulement, aucun hook",
      "HKInstallHooks();" not in ctor and "HKStartGateRetry" in ctor)
check("hooks seulement après connexion (barre d'onglets visible)",
      "HKMainUIReady" in tweak and "hk_mainUISeen" in tweak
      and "if (!HKMainUIReady()) return NO" in tweak
      and "HKRetryUntilMainUI" in tweak)
check("mode sûr par défaut, classes exactes seulement",
      "HKPrefSafeMode: @YES" in prefs_m and "exactGeneric" in tweak
      and "HKIsExactScheduler" in tweak and "Mode sûr" in settings_m)
check("registre origine protégé entre threads",
      "pthread_mutex_lock(&hk_scanLock)" in tweak)
check("signature générique stricte arguments objets",
      "HKMethodArgsAreObjects" in tweak
      and "method_copyArgumentType" in tweak)
check("désamorçage objets Swift jamais touchés, exception contenue",
      'hasPrefix:@"_Tt"' in tweak and "@try" in tweak
      and "mayMutate" in tweak)
check("init capture ne retourne jamais nil",
      "disableScreenshotAlert]) return nil" not in tweak
      and "hk_eventLoggerEndPlayback" in tweak)
check("getter date seulement date/deadline, bool sans expir nu",
      'containsString:@"deadline"' in tweak)

# Vraies méthodes Instagram 460 du diagnostic de Hosit : applicators
# 92, suppressions/minuteurs avalés 0, scheduler sans méthode mot-clé.
for cls in ["IGDirectAfterViewDisappearingMessageSeenTracker",
            "IGDirectEphemeralMessageMetadata", "IGDirectCache"]:
    check(f"classe exacte 460 {cls}", cls in tweak)
for sel in ["purgeExpiredDisappearingMessages",
            "earliestExpiringDisappearingMessages",
            "hasExpired", "afterSendExpiryDate", "afterViewExpiryDate",
            "afterViewExpiryDurationInSeconds"]:
    check(f"sélecteur exact 460 {sel}", sel in tweak)
check("hooks exacts 460 installés après connexion",
      tweak.count("HKInstallExact460Hooks();") == 1
      and tweak.index("if (!HKMainUIReady()) return NO")
          < tweak.index("HKInstallExact460Hooks();"))
check("hooks exacts 460 signature stricte méthode propre",
      "HKOwnMethod" in tweak and "HKInstallExact0" in tweak
      and "method_copyReturnType" in tweak)
check("métadonnées 460 jamais hookées expiration normale",
      '@selector(hasExpired)' not in tweak
      and '@selector(afterSendExpiryDate)' not in tweak
      and '@selector(afterViewExpiryDate)' not in tweak
      and "jamais hookées" in tweak)
check("archive locale messages et médias, vu serveur normal",
      "HositKeepArchive" in tweak and "HKArchiveText" in tweak
      and "hk_exactEarliest" in tweak and "HKArchiveViewerMedia" in tweak
      and "UIImageJPEGRepresentation" in tweak
      and "hk_activityArchived" in tweak)
check("lecteurs réels boutons Seen Enregistrer",
      "IGDirectAggregatedMediaViewerViewController" in tweak
      and 'HKClassBySuffix(name)' in tweak)
check("état vu serveur jamais avalé (disparaît chez l'autre)",
      '@selector(sendDisappearingMessagesAfterViewSeenState)' not in tweak
      and 'HKInstallExact0(@"IGDirectAfterViewDisappearingMessageSeenTracker"' not in tweak
      and "sendDisappearingMessagesAfterViewSeenState" in tweak
      and "jamais hooké" in tweak)
check("avis éphémère répété : désamorçage suppressions seulement",
      "avis « messages" in tweak
      and 'containsString:@"disappearing"] ||' not in tweak.split("BOOL expiryField")[1].split(";")[0])
check("média éphémère réglages photo RyukGram",
      "Média éphémère" in settings_m
      and "Bloquer les accusés de visionnage" in settings_m
      and "Désactiver les limitations de vue unique" in settings_m
      and "Autoriser les captures d'écran" in settings_m
      and "Afficher le bouton marquer comme vu" in settings_m)
check("bouton œil Seen clic disparaît sinon jouable",
      "hk_markSeenTapped" in tweak and "hk_hasPendingSeen" in tweak
      and "hk_allowSeenOnce" in tweak and "👁 Seen" in tweak
      and "hk_eventLoggerBeginPlayback" in tweak)
check("enregistrer média éphémère sur iPhone",
      "UIImageWriteToSavedPhotosAlbum" in tweak
      and "HKFindLargestImageView" in tweak
      and "⬇ Enregistrer" in tweak)
check("lecteur vue unique overlay signature stricte",
      "HKInstallViewerHooks" in tweak and "hk_viewerDidAppear" in tweak
      and "IGDirectVisualMessageViewerController" in tweak)
check("compteurs diagnostic avalages et minuteurs exacts",
      "hk_exactSwallowVoid0" in tweak
      and tweak.count("HK_ACTIVITY_INC(hk_activitySwallowed)") >= 3
      and tweak.count("HK_ACTIVITY_INC(hk_activitySetter)") >= 3)

# Réglages : appui long profil, interrupteurs
check("appui long 0,5 s", "minimumPressDuration = 0.5" in tweak)
check("bouton profil détecté", 'containsString:@"profile"' in tweak)
check("6 lignes de réglages", settings_m.count("[HKSettingRow rowWithTitle:") == 6)
check("interrupteurs UISwitch", "UISwitch" in settings_m)
check("présentation réglages", "presentFromWindow" in settings_m)

# 5. Permissions / réseau / batterie
all_src = tweak + prefs_m + settings_m
for forbidden in ["NSURLSession", "NSURLConnection", "NSTimer",
                  "requestAuthorization", "CLLocationManager",
                  "AVCaptureDevice", "PHPhotoLibrary"]:
    check(f"aucun {forbidden}", forbidden not in all_src)

# 3. Équilibre des délimiteurs (hors chaînes et commentaires simples)
def strip_strings_and_comments(text):
    text = re.sub(r"//[^\n]*", "", text)
    text = re.sub(r"/\*.*?\*/", "", text, flags=re.S)
    text = re.sub(r'@"(?:\\.|[^"\\])*"', '@""', text)
    text = re.sub(r'"(?:\\.|[^"\\])*"', '""', text)
    text = re.sub(r"'(?:\\.|[^'\\])'", "''", text)
    return text

for rel in ["src/Tweak.x", "src/HKPreferences.h", "src/HKPreferences.m",
            "src/HKSettingsViewController.h", "src/HKSettingsViewController.m"]:
    text = strip_strings_and_comments(read(rel))
    for open_c, close_c in [("{", "}"), ("(", ")"), ("[", "]")]:
        check(f"{rel} équilibre {open_c}{close_c}",
              text.count(open_c) == text.count(close_c))

check("aucun %end Logos", "%end" not in tweak)

# 4. Syntaxe clang avec en-têtes factices
def logos_to_objc(text):
    text = re.sub(r"%group\s+\w+", "", text)
    text = re.sub(r"%end\s*//\s*HK\w+", "", text)
    text = re.sub(r"%hook\s+(\w+)",
                  lambda m: ("@implementation IGTabBarButton"
               if m.group(1) == "IGTabBarButton" else
               f"@interface {m.group(1)} : NSObject\n@end\n@implementation {m.group(1)}"), text)
    text = text.replace("%new", "")
    text = re.sub(r"%orig\(([^)]*)\)", r"hk_orig(0, \1)", text)
    text = text.replace("%orig", "hk_orig(0)")
    text = re.sub(r"%init\(\w+\)", "", text)
    text = text.replace("%ctor", "static void hk_ctor(void)")
    text = text.replace("%end", "@end")
    # hk_orig factice, typé id pour accepter tous les retours
    lines = text.splitlines(True)
    idx = max(i for i, l in enumerate(lines) if l.startswith("#import")) + 1
    lines.insert(idx, "static id hk_orig(int dummy, ...) { return nil; }\n")
    return "".join(lines)

tmp = ROOT / "tests" / ".tmp_syntax"
tmp.mkdir(exist_ok=True)
(tmp / "Tweak_syntax.m").write_text(tweak, encoding="utf-8")

clang = subprocess.run(["which", "clang"], capture_output=True, text=True)
if clang.returncode == 0:
    for rel in ["src/HKPreferences.m", "src/HKSettingsViewController.m",
                "tests/.tmp_syntax/Tweak_syntax.m"]:
        result = subprocess.run(
            ["clang", "-fsyntax-only", "-x", "objective-c",
             "-fobjc-arc", "-fobjc-runtime=macosx-10.15", "-fblocks", "-Wno-objc-root-class", "-Wno-int-conversion", "-Wno-incompatible-pointer-types", "-Wno-objc-method-access",
             "-I", str(ROOT / "tests" / "stubs"),
             "-I", str(ROOT / "src"),
             str(ROOT / rel)],
            capture_output=True, text=True)
        ok = result.returncode == 0
        check(f"syntaxe clang {rel}", ok)
        if not ok:
            print(result.stderr[:3000])
else:
    print("clang absent : syntaxe non vérifiée ici")

print()
if FAILURES:
    print(f"{len(FAILURES)} échec(s) :")
    for failure in FAILURES:
        print(" -", failure)
    sys.exit(1)
print("Toutes les vérifications passent.")
