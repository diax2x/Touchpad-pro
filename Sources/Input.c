#include "Input.h"
#include <ApplicationServices/ApplicationServices.h>
#include <IOKit/hidsystem/IOLLEvent.h>
#include <dlfcn.h>
#include <math.h>
#include <stdatomic.h>
#include <stddef.h>

// Only read the first contact's prefix. Never index a private array by assumed stride.
typedef struct {
    int frame;
    double timestamp;
    int id, state, finger, hand;
    float x, y, vx, vy, size;
} Prefix;
_Static_assert(offsetof(Prefix, x) == 32, "Unexpected contact layout");
typedef int (*Frame)(void *, Prefix *, int, double, int);
#define LIMIT 8
static void *lib;
static CFArrayRef devices;
static _Atomic(void *) pads[LIMIT];
static _Atomic(uint64_t) ids[LIMIT];
static CFArrayRef (*list)(void);
static int (*identify)(const void *, uint64_t *);
static void (*stop)(void *), (*unreg)(void *, Frame);
static _Atomic(Sample) listener;
uint64_t padID(int i) { return i >= 0 && i < LIMIT ? ids[i] : 0; }

static int receive(int index, Prefix *p, int n) {
    Sample cb = atomic_load(&listener);
    if (!cb)
        return 0;
    uint64_t id = ids[index];
    if (!id)
        return 0;
    if ((n == 1 || n == 2) && p && p->state >= 3 && p->state <= 5 && isfinite(p->x) && isfinite(p->y) &&
        p->x >= 0 && p->x <= 1 && p->y >= 0 && p->y <= 1)
        cb(n, p->id, p->x, p->y, id, p->size);
    else
        cb(n > 1 ? 3 : 0, 0, 0, 0, id, 0);
    return 0;
}
// Do not rely on the undocumented first callback argument being a device pointer.
#define FRAME_CALLBACK(i)                                                                                    \
    static int frame##i(void *sender, Prefix *p, int n, double t, int f) { return receive(i, p, n); }
FRAME_CALLBACK(0)
FRAME_CALLBACK(1)
FRAME_CALLBACK(2)
FRAME_CALLBACK(3)
FRAME_CALLBACK(4)
FRAME_CALLBACK(5)
FRAME_CALLBACK(6)
FRAME_CALLBACK(7)
static const Frame callbacks[LIMIT] = {frame0, frame1, frame2, frame3, frame4, frame5, frame6, frame7};
void disconnectPad(void) {
    atomic_store(&listener, NULL);
    for (int i = 0; i < LIMIT; i++) {
        void *pad = atomic_exchange(&pads[i], NULL);
        if (pad) {
            unreg(pad, callbacks[i]);
            stop(pad);
        }
        ids[i] = 0;
    }
    if (devices) {
        CFRelease(devices);
        devices = NULL;
    }
}
static uint64_t identity(CFArrayRef a, int i) {
    uint64_t id = 0;
    if (identify)
        identify(CFArrayGetValueAtIndex(a, i), &id);
    return id ? id : i + 1;
}
bool padsChanged(void) {
    if (!list || !devices)
        return true;
    CFArrayRef a = list();
    if (!a)
        return true;
    bool changed = CFArrayGetCount(a) != CFArrayGetCount(devices);
    for (int i = 0; !changed && i < LIMIT && i < CFArrayGetCount(a); i++)
        changed = identity(a, i) != ids[i];
    CFRelease(a);
    return changed;
}
bool connectPad(Sample cb) {
    disconnectPad();
    if (!lib)
        lib = dlopen("/System/Library/PrivateFrameworks/MultitouchSupport.framework/MultitouchSupport",
                     RTLD_LAZY);
    if (!lib)
        return false;
    list = dlsym(lib, "MTDeviceCreateList");
    identify = dlsym(lib, "MTDeviceGetDeviceID");
    void (*reg)(void *, Frame) = dlsym(lib, "MTRegisterContactFrameCallback");
    void (*start)(void *, int) = dlsym(lib, "MTDeviceStart");
    unreg = dlsym(lib, "MTUnregisterContactFrameCallback");
    stop = dlsym(lib, "MTDeviceStop");
    if (!list || !reg || !start || !stop || !unreg || !(devices = list()))
        return false;
    atomic_store(&listener, cb);
    for (int i = 0; i < LIMIT && i < CFArrayGetCount(devices); i++) {
        void *pad = (void *)CFArrayGetValueAtIndex(devices, i);
        ids[i] = identity(devices, i);
        pads[i] = pad;
        reg(pad, callbacks[i]);
        start(pad, 0);
    }
    return pads[0] != NULL;
}

static CFMachPortRef tap;
static CFRunLoopSourceRef source;
// Engine and the tap run on the main run loop.
static bool blocked, cancel;
// Main run loop only. A brief press may end before Swift next polls the key state.
static uint64_t escapes;
uint64_t escapeSerial(void) { return escapes; }
static bool rightCommand(CGEventFlags flags) {
    if (!(flags & kCGEventFlagMaskCommand))
        return false;
    if (flags & (NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK))
        return (flags & NX_DEVICERCMDKEYMASK) != 0;
    return CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, 54);
}
static ModifierListener changed;
void onModifiers(ModifierListener listener) { changed = listener; }
static int armed;
void armPointer(int key) {
    armed = key;
    blocked = false;
}
static int keys(CGEventFlags flags) {
    int bits = rightCommand(flags) ? 1 : 0;
    if ((flags & kCGEventFlagMaskCommand) &&
        ((flags & NX_DEVICELCMDKEYMASK) ||
         (!(flags & NX_DEVICERCMDKEYMASK) &&
          CGEventSourceKeyState(kCGEventSourceStateCombinedSessionState, 55))))
        bits |= 2;
    if (flags & kCGEventFlagMaskAlternate)
        bits |= 4;
    if (flags & kCGEventFlagMaskControl)
        bits |= 8;
    if (flags & kCGEventFlagMaskShift)
        bits |= 16;
    if (flags & kCGEventFlagMaskSecondaryFn)
        bits |= 32;
    return bits;
}
int activationFlags(void) { return keys(CGEventSourceFlagsState(kCGEventSourceStateCombinedSessionState)); }
void releasePointer(void) { blocked = true; }
bool interrupted(void) {
    bool pending = cancel;
    cancel = false;
    return pending;
}
static CGEventRef filter(CGEventTapProxy proxy, CGEventType type, CGEventRef event, void *ctx) {
    if (type == kCGEventTapDisabledByTimeout || type == kCGEventTapDisabledByUserInput) {
        blocked = cancel = true;
        if (tap)
            CGEventTapEnable(tap, true);
        return event;
    }
    if (CGEventGetIntegerValueField(event, kCGEventSourceUserData) == 0x54505052)
        return event;
    if (type == kCGEventKeyDown && CGEventGetIntegerValueField(event, kCGKeyboardEventKeycode) == 53)
        ++escapes;
    if (type == kCGEventFlagsChanged && changed)
        changed(keys(CGEventGetFlags(event)));
    if (!armed || !(keys(CGEventGetFlags(event)) & armed))
        blocked = false;
    else if (type == kCGEventMouseMoved) {
        if (!blocked)
            return NULL;
    } else if (type != kCGEventFlagsChanged) {
        blocked = cancel = true;
    }
    return event;
}
bool connectTap(void) {
    if (tap && CFMachPortIsValid(tap)) {
        if (!CGEventTapIsEnabled(tap))
            CGEventTapEnable(tap, true);
        return CGEventTapIsEnabled(tap);
    }
    if (tap)
        disconnectTap();
    CGEventMask mask = CGEventMaskBit(kCGEventFlagsChanged) | CGEventMaskBit(kCGEventMouseMoved) |
                       CGEventMaskBit(kCGEventKeyDown) | CGEventMaskBit(kCGEventLeftMouseDown) |
                       CGEventMaskBit(kCGEventRightMouseDown);
    tap = CGEventTapCreate(kCGSessionEventTap, kCGHeadInsertEventTap, kCGEventTapOptionDefault, mask, filter,
                           NULL);
    if (!tap)
        return false;
    source = CFMachPortCreateRunLoopSource(NULL, tap, 0);
    if (!source) {
        CFMachPortInvalidate(tap);
        CFRelease(tap);
        tap = NULL;
        return false;
    }
    CFRunLoopAddSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
    CGEventTapEnable(tap, true);
    return CGEventTapIsEnabled(tap);
}
void disconnectTap(void) {
    armed = 0;
    blocked = cancel = false;
    if (tap) {
        CFRunLoopRemoveSource(CFRunLoopGetMain(), source, kCFRunLoopCommonModes);
        CFMachPortInvalidate(tap);
        CFRelease(source);
        CFRelease(tap);
        source = NULL;
        tap = NULL;
    }
}

#include <libproc.h>
#include <unistd.h>
uint64_t processEnergy(void) {
    struct rusage_info_v6 info = {0};
    if (proc_pid_rusage(getpid(), RUSAGE_INFO_V6, (rusage_info_t *)&info) != 0)
        return 0;
    return info.ri_energy_nj;
}
