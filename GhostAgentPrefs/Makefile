TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
export THEOS_PACKAGE_SCHEME

include $(THEOS)/makefiles/common.mk

BUNDLE_NAME := GhostAgentPrefs

GhostAgentPrefs_FILES := GhostAgentRootListController.m
GhostAgentPrefs_CFLAGS := -fobjc-arc -Wno-error=deprecated-declarations
GhostAgentPrefs_INSTALL_PATH := /Library/PreferenceBundles
GhostAgentPrefs_FRAMEWORKS := UIKit Foundation
GhostAgentPrefs_PRIVATE_FRAMEWORKS := Preferences

include $(THEOS_MAKE_PATH)/bundle.mk
