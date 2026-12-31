#!/usr/bin/env python3
"""Vérifications HositKeep avant livraison.

1. Fichiers requis présents, Makefile/plist/control cohérents.
2. Compatibilité entre fichiers : clés de préférences, sélecteurs,
   classes hookées et réglages correspondent entre .h, .m et Tweak.x.
3. Équilibre accolades/parenthèses/crochets de chaque source.
4. Syntaxe Objective-C vérifiée par clang avec des en-têtes factices
   (tests/stubs) : Tweak.x est d'abord traduit de Logos en ObjC plain.
5. Scénarios : chaque fonction a son interrupteur, défaut activé,
   hooks défensifs (groupes installés seulement si classe présente),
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
        "HKPrefDisableScreenshotAlert"]
for key in keys:
    check(f"clé déclarée {key}", key in prefs_h)
    check(f"clé définie {key}", key in prefs_m)
    check(f"clé dans les réglages {key}", key in settings_m)
    check(f"défaut activé {key}", f"{key}: @YES" in prefs_m)

for getter in ["keepEphemeralMessages", "keepViewOnceMedia", "disableScreenshotAlert"]:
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
    check(f"hook {cls}", f"%hook {cls}" in tweak)

# Hooks défensifs : groupes + installation conditionnelle
for group in ["HKKeepEphemeral", "HKKeepViewOnce", "HKNoScreenshotAlert",
              "HKSettingsEntry"]:
    check(f"groupe {group}", f"%group {group}" in tweak)
    check(f"init conditionnel {group}", f"%init({group})" in tweak)
check("vérification existence des classes", "HKClassExists" in tweak)

# Réglages : appui long profil, 3 interrupteurs
check("appui long 0,5 s", "minimumPressDuration = 0.5" in tweak)
check("bouton profil détecté", 'containsString:@"profile"' in tweak)
check("3 lignes de réglages", settings_m.count("[HKSettingRow rowWithTitle:") == 3)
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

# %hook / %group / %end équilibrés dans Tweak.x
check("Tweak.x %hook/%group/%end",
      tweak.count("%hook") + tweak.count("%group") <= tweak.count("%end"))

# 4. Syntaxe clang avec en-têtes factices
def logos_to_objc(text):
    text = re.sub(r"%group\s+\w+", "", text)
    text = re.sub(r"%end\s*//\s*HK\w+", "", text)
    text = re.sub(r"%hook\s+(\w+)",
                  lambda m: ("@interface IGTabBarButton : UIControl\n@end\n@implementation IGTabBarButton"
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
(tmp / "Tweak_syntax.m").write_text(logos_to_objc(tweak), encoding="utf-8")

clang = subprocess.run(["which", "clang"], capture_output=True, text=True)
if clang.returncode == 0:
    for rel in ["src/HKPreferences.m", "src/HKSettingsViewController.m",
                "tests/.tmp_syntax/Tweak_syntax.m"]:
        result = subprocess.run(
            ["clang", "-fsyntax-only", "-x", "objective-c",
             "-fobjc-arc", "-fobjc-runtime=gnustep-2.0", "-fblocks", "-Wno-objc-root-class", "-Wno-int-conversion", "-Wno-incompatible-pointer-types", "-Wno-objc-method-access",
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
