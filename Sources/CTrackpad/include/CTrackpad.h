#ifndef CTRACKPAD_H
#define CTRACKPAD_H

#include <stdint.h>

#ifdef __clang__
#pragma clang assume_nonnull begin
#endif

/// One finger on the trackpad. x and y run from 0 to 1, with 0,0 at the bottom left.
typedef struct {
    int32_t identifier;
    float x;
    float y;
} HPTouch;

/// Called on a background thread for every trackpad frame. A count of 0 means every finger lifted.
typedef void (*HPFrameHandler)(int64_t device, const HPTouch *touches, int32_t count);

/// Starts listening to every connected trackpad and returns how many there are.
/// Returns -1 if macOS no longer offers the private framework.
/// Call it again after sleep or after connecting a trackpad.
int32_t HPTrackpadStart(HPFrameHandler handler);

/// Brightness from 0 to 1. Both return 0 on success.
int32_t HPGetBrightness(uint32_t display, float *value);
int32_t HPSetBrightness(uint32_t display, float value);

#ifdef __clang__
#pragma clang assume_nonnull end
#endif

#endif
