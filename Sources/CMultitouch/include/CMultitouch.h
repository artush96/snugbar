#ifndef CMULTITOUCH_H
#define CMULTITOUCH_H

#include <CoreFoundation/CoreFoundation.h>
#include <IOKit/IOKitLib.h>
#include <stdint.h>

// Layout reverse engineered by the community and checked on macOS 27.2.1 (arm64).
typedef struct {
    float x, y;
} ZPPoint;

typedef struct {
    ZPPoint position, velocity;
} ZPVector;

typedef struct {
    int32_t frame;
    double timestamp;
    int32_t identifier;
    int32_t state;
    int32_t fingerID;
    int32_t handID;
    ZPVector normalized;  // 0...1, origin at the bottom left
    float size;
    int32_t pressure;
    float angle, majorAxis, minorAxis;
    ZPVector absolute;
    int32_t unknown1, unknown2;
    float density;
} ZPContact;

_Static_assert(sizeof(ZPContact) == 96, "MultitouchSupport contact layout changed");

typedef void *ZPDevice;
typedef int (*ZPContactCallback)(ZPDevice device, const ZPContact *contacts, int count, double timestamp, int frame);

typedef CFArrayRef (*ZPCreateList)(void);
typedef io_service_t (*ZPGetService)(ZPDevice device);
// Hundredths of a millimetre.
typedef int (*ZPGetSize)(ZPDevice device, int *width, int *height);
typedef void (*ZPRegisterCallback)(ZPDevice device, ZPContactCallback callback);
typedef int (*ZPStart)(ZPDevice device, int mode);
typedef int (*ZPStop)(ZPDevice device);

#endif
