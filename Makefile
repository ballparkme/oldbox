TARGET := iphone:clang:10.3:10.0
ARCHS = arm64

include $(THEOS)/makefiles/common.mk

APPLICATION_NAME = MiniBox
MiniBox_FILES = main.m
MiniBox_FRAMEWORKS = UIKit Foundation AVFoundation AVKit
MiniBox_CFLAGS = -fobjc-arc -Wno-deprecated-declarations

include $(THEOS_MAKE_PATH)/application.mk
