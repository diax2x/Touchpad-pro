#include <stdbool.h>
#include <stdint.h>
typedef void (*Sample)(int count, int identifier, double x, double y, uint64_t pad, double size);
uint64_t padID(int index);
bool padsChanged(void);
void armPointer(int key);
int activationFlags(void);
bool connectPad(Sample callback);
void disconnectPad(void);
bool connectTap(void);
void disconnectTap(void);
void releasePointer(void);
bool interrupted(void);
uint64_t escapeSerial(void);
typedef void (*ModifierListener)(int flags);
void onModifiers(ModifierListener listener);
uint64_t processEnergy(void);
