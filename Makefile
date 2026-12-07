TARGET := iphone:clang:latest:15.0
ARCHS  = arm64

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZakaMOV
ZakaMOV_FILES      = Tweak.xm
ZakaMOV_CFLAGS     = -fobjc-arc
ZakaMOV_FRAMEWORKS = Foundation

include $(THEOS_MAKE_PATH)/tweak.mk
