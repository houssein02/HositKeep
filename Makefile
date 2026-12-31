TARGET := iphone:clang:16.5:15.0
INSTALL_TARGET_PROCESSES = Instagram
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

# Bibliothèque simple, PAS un tweak Theos classique : tweak.mk lie
# CydiaSubstrate, absent dans une application injectée sans jailbreak
# (GBox), ce qui faisait fermer Instagram tout de suite à l'ouverture.
# library.mk produit une dylib autonome, hooks via le runtime ObjC.
LIBRARY_NAME = HositKeep

HositKeep_FILES = src/Tweak.x src/HKPreferences.m src/HKSettingsViewController.m
HositKeep_FRAMEWORKS = UIKit Foundation
HositKeep_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
HositKeep_INSTALL_PATH = /Library/MobileSubstrate/DynamicLibraries

include $(THEOS_MAKE_PATH)/library.mk
