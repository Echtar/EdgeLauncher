# EdgeLauncher - original edge-swipe app launcher.
# For jinsb, this Makefile is only read for the ARC flag: tools/add_tweak.sh compiles Tweak.x
# itself (arm64e, RLTweak.h force-included). The rest is for a standalone Theos build.
TARGET := iphone:clang:latest:15.0
ARCHS = arm64 arm64e
INSTALL_TARGET_PROCESSES = SpringBoard

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = EdgeLauncher
EdgeLauncher_FILES = Tweak.x
EdgeLauncher_CFLAGS = -fobjc-arc
EdgeLauncher_FRAMEWORKS = UIKit

include $(THEOS_MAKE_PATH)/tweak.mk
