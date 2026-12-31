TARGET := iphone:clang:16.5:15.0
INSTALL_TARGET_PROCESSES = Instagram
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = HositKeep

HositKeep_FILES = src/Tweak.x src/HKPreferences.m src/HKSettingsViewController.m
HositKeep_FRAMEWORKS = UIKit Foundation
HositKeep_CFLAGS = -fobjc-arc -Wall -Wextra -Wno-unused-parameter
HositKeep_LOGOSFLAGS = --c warnings=none

include $(THEOS_MAKE_PATH)/tweak.mk
