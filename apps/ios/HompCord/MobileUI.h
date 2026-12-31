#pragma once
#include <stdint.h>
#include <stddef.h>
#include <stdbool.h>

typedef void (*HCUpload)(void *, uint32_t, uint32_t, uint32_t, uint32_t, bool, const uint8_t *);
typedef void (*HCDraw)(void *, uint32_t, const void *, size_t, const uint32_t *, size_t, float, float, float, float);
void *hc_ui_new(void);
void hc_ui_free(void *);
void hc_ui_input(void *, int32_t, float, float);
const char *hc_ui_render(void *, const char *, float, float, float, double, void *, HCUpload, HCDraw);
const char *hc_gradient_presets(void);
bool hc_within_message_group(uint64_t earlier, uint64_t current);
const char *hc_nitro_catalog(void);
