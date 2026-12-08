TARGET := iphone:clang:latest:15.0
ARCHS  = arm64 arm64e

include $(THEOS)/makefiles/common.mk

TWEAK_NAME = ZakaMOV
ZakaMOV_FILES      = Tweak.xm src/ZakaCore.c
ZakaMOV_CFLAGS     = -fobjc-arc -Isrc
ZakaMOV_FRAMEWORKS = UIKit Foundation
ZakaMOV_LIBRARIES  = substrate

include $(THEOS_MAKE_PATH)/tweak.mk
