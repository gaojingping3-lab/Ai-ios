TARGET := iphone:clang:16.5:15.0
ARCHS := arm64 arm64e
THEOS_PACKAGE_SCHEME ?= rootless
export THEOS_PACKAGE_SCHEME

INSTALL_TARGET_PROCESSES := SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME := GhostAgent

GhostAgent_FILES := Tweak.m \
	GhostAgentConfig.m \
	GhostAgentTouch.m \
	GhostAgentClient.m \
	GhostAgentHUD.m
GhostAgent_CFLAGS := -fobjc-arc -Wno-error=deprecated-declarations
GhostAgent_FRAMEWORKS := UIKit Foundation CoreGraphics QuartzCore

include $(THEOS_MAKE_PATH)/tweak.mk

SUBPROJECTS += GhostAgentPrefs
include $(THEOS_MAKE_PATH)/aggregate.mk
