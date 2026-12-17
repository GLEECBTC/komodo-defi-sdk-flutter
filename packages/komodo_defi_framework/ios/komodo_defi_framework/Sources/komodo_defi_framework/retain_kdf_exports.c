#include "../../../../src/komodo_defi_framework.h"

// Dart looks up these functions by name at run time. Reference them from a
// retained object so the linker pulls them from libkdf.a into this package's
// dynamic framework, which exports them (see Package.swift).
__attribute__((used)) static const struct {
    int8_t (*start)(const char *, LogCallback);
    int8_t (*status)(void);
    int8_t (*stop)(void);
    int32_t (*test)(int32_t, LogCallback);
} kdf_exports = {mm2_main, mm2_main_status, mm2_stop, mm2_test};
