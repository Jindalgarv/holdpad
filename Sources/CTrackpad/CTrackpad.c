#include "CTrackpad.h"

#include <CoreFoundation/CoreFoundation.h>
#include <dlfcn.h>
#include <stdbool.h>
#include <stddef.h>

// MultitouchSupport has no public header. This layout is the one that open-source
// projects have relied on for years.
typedef struct { float x, y; } MTPoint;
typedef struct { MTPoint position, velocity; } MTVector;
typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    MTVector normalized;
    float total;
    int32_t unknown1;
    float angle;
    float majorAxis;
    float minorAxis;
    MTVector absolute;
    int32_t unknown2;
    int32_t unknown3;
    float density;
} MTTouch;

_Static_assert(sizeof(MTTouch) == 96, "MTTouch must match the private framework's layout");

enum { kStateMakeTouch = 3, kStateTouching = 4 };
enum { kMaxTouches = 16, kMaxDevices = 8 };

typedef void *MTDeviceRef;
typedef int (*MTContactCallback)(MTDeviceRef, const MTTouch *, int, double, int);

static CFArrayRef (*createList)(void);
static void (*registerCallback)(MTDeviceRef, MTContactCallback);
static void (*unregisterCallback)(MTDeviceRef, MTContactCallback);
static int32_t (*startDevice)(MTDeviceRef, int32_t);
static int32_t (*stopDevice)(MTDeviceRef);

static HPFrameHandler _Nullable frameHandler;
static MTDeviceRef runningDevices[kMaxDevices];
static int32_t runningCount;

static bool loadMultitouch(void) {
    static bool tried, loaded;
    if (tried) return loaded;
    tried = true;

    void *library = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport", RTLD_NOW);
    if (!library) return false;

    createList = (CFArrayRef (*)(void))dlsym(library, "MTDeviceCreateList");
    registerCallback = (void (*)(MTDeviceRef, MTContactCallback))dlsym(library, "MTRegisterContactFrameCallback");
    unregisterCallback = (void (*)(MTDeviceRef, MTContactCallback))dlsym(library, "MTUnregisterContactFrameCallback");
    startDevice = (int32_t (*)(MTDeviceRef, int32_t))dlsym(library, "MTDeviceStart");
    stopDevice = (int32_t (*)(MTDeviceRef))dlsym(library, "MTDeviceStop");

    loaded = createList && registerCallback && unregisterCallback && startDevice && stopDevice;
    return loaded;
}

static int contactFrame(MTDeviceRef device, const MTTouch *touches, int count, double timestamp, int frame) {
    (void)timestamp;
    (void)frame;
    HPFrameHandler handler = frameHandler;
    if (!handler) return 0;

    HPTouch down[kMaxTouches] = {0};
    int32_t downCount = 0;
    for (int i = 0; i < count && downCount < kMaxTouches; i++) {
        // Skip fingers that only hover, or that have just lifted.
        if (touches[i].state != kStateMakeTouch && touches[i].state != kStateTouching) continue;
        down[downCount++] = (HPTouch){
            .identifier = touches[i].identifier,
            .x = touches[i].normalized.position.x,
            .y = touches[i].normalized.position.y,
        };
    }
    handler((int64_t)(intptr_t)device, down, downCount);
    return 0;
}

int32_t HPTrackpadStart(HPFrameHandler handler) {
    if (!loadMultitouch()) return -1;

    for (int32_t i = 0; i < runningCount; i++) {
        unregisterCallback(runningDevices[i], contactFrame);
        stopDevice(runningDevices[i]);
    }
    runningCount = 0;
    frameHandler = handler;

    // The list owns the devices. It is kept on purpose: freeing a device that has only
    // just stopped can crash inside the framework, and restarts are rare.
    CFArrayRef list = createList();
    if (!list) return 0;

    CFIndex total = CFArrayGetCount(list);
    for (CFIndex i = 0; i < total && runningCount < kMaxDevices; i++) {
        MTDeviceRef device = (MTDeviceRef)CFArrayGetValueAtIndex(list, i);
        registerCallback(device, contactFrame);
        startDevice(device, 0);
        runningDevices[runningCount++] = device;
    }
    return runningCount;
}

static void *displaySymbol(const char *name) {
    static void *library;
    if (!library) {
        library = dlopen("/System/Library/PrivateFrameworks/DisplayServices.framework/DisplayServices", RTLD_NOW);
    }
    return library ? dlsym(library, name) : NULL;
}

int32_t HPGetBrightness(uint32_t display, float *value) {
    int32_t (*get)(uint32_t, float *) = (int32_t (*)(uint32_t, float *))displaySymbol("DisplayServicesGetBrightness");
    return get ? get(display, value) : -1;
}

int32_t HPSetBrightness(uint32_t display, float value) {
    int32_t (*set)(uint32_t, float) = (int32_t (*)(uint32_t, float))displaySymbol("DisplayServicesSetBrightness");
    return set ? set(display, value) : -1;
}
