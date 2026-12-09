# SPDX-License-Identifier: Apache-2.0
# Always publish realistic codec performance hints so YouTube/ExoPlayer avoids
# high-res software AV1/VP9 on 4x Cortex-A7 and selects smooth 720p H.264/VP8.
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/codec2/media_codecs_performance.xml:$(TARGET_COPY_OUT_VENDOR)/etc/media_codecs_performance.xml

# Auto-enable the SC7730 VSP hardware Codec2 service when the three stock VSP
# libraries are present in proprietary/vsp/ (override with TARGET_GTELWIFI_VSP=false).
GTELWIFI_VSP_BLOBS := \
    $(DEVICE_PATH)/proprietary/vsp/libomx_avcdec_hw_sprd.so \
    $(DEVICE_PATH)/proprietary/vsp/libomx_vpxdec_hw_sprd.so \
    $(DEVICE_PATH)/proprietary/vsp/libomx_m4vh263dec_hw_sprd.so

ifeq ($(TARGET_GTELWIFI_VSP),)
ifeq ($(words $(wildcard $(GTELWIFI_VSP_BLOBS))),3)
TARGET_GTELWIFI_VSP := true
else
TARGET_GTELWIFI_VSP := false
endif
endif

ifeq ($(TARGET_GTELWIFI_VSP),true)
PRODUCT_VENDOR_PROPERTIES += media.c2.hal.selection=aidl
PRODUCT_PACKAGES += android.hardware.media.c2-sprd-service media_codecs_sprd.xml
PRODUCT_COPY_FILES += \
    $(DEVICE_PATH)/proprietary/vsp/libomx_avcdec_hw_sprd.so:$(TARGET_COPY_OUT_VENDOR)/lib/libomx_avcdec_hw_sprd.so \
    $(DEVICE_PATH)/proprietary/vsp/libomx_vpxdec_hw_sprd.so:$(TARGET_COPY_OUT_VENDOR)/lib/libomx_vpxdec_hw_sprd.so \
    $(DEVICE_PATH)/proprietary/vsp/libomx_m4vh263dec_hw_sprd.so:$(TARGET_COPY_OUT_VENDOR)/lib/libomx_m4vh263dec_hw_sprd.so
endif
