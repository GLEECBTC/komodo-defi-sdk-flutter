#include "../../../../src/komodo_defi_framework.h"

// Dart looks up these functions at runtime. Reference them from a retained
// object so the release linker pulls them from libkdf.a and keeps them visible.
__attribute__((used)) static const struct {
    int8_t (*start)(const char *, LogCallback);
    int8_t (*status)(void);
    int8_t (*stop)(void);
    int32_t (*test)(int32_t, LogCallback);
} kdf_exports = {mm2_main, mm2_main_status, mm2_stop, mm2_test};
