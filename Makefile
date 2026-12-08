TARGET := iphone:clang:latest:15.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = CFLBypass
CFLBypass_FILES = Tweak.xm
CFLBypass_CFLAGS = -fobjc-arc
CFLBypass_FRAMEWORKS = UIKit Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
