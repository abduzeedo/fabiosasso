LOCAL_PATH := $(call my-dir)
include $(CLEAR_VARS)
LOCAL_MODULE := dropcase
LOCAL_SRC_FILES := Renderer.cpp
LOCAL_CPPFLAGS := -std=c++17 -Wall -Wextra -Wno-missing-field-initializers
LOCAL_CPP_FEATURES := exceptions
LOCAL_LDLIBS := -lvulkan -landroid -ljnigraphics -llog
LOCAL_LDFLAGS := -Wl,-z,max-page-size=16384
include $(BUILD_SHARED_LIBRARY)
