#include "lowlevel.h"
#include <IOKit/pwr_mgt/IOPMLib.h>
#include <IOKit/IOKitLib.h>

// Wake-assertion lifecycle: wakeDisplay is called once per BLE presence wake
// and retried every second by a timer until the display actually wakes, so at
// most one user-activity assertion is held at a time. Each new declaration
// releases the previously held assertion first, and sleepDisplay releases the
// retained assertion when the display is put back to sleep. Without this,
// every retry would leak a persistent kIOPMUserActiveLocal assertion that
// keeps the system awake forever.
static IOPMAssertionID wakeAssertionID = 0;

void wakeDisplay(void)
{
    if (wakeAssertionID != 0) {
        IOPMAssertionRelease(wakeAssertionID);
        wakeAssertionID = 0;
    }
    IOPMAssertionID newAssertionID = 0;
    if (IOPMAssertionDeclareUserActivity(CFSTR("BLEUnlock"), kIOPMUserActiveLocal,
                                         &newAssertionID) == kIOReturnSuccess) {
        wakeAssertionID = newAssertionID;
    }
}

void sleepDisplay(void)
{
    if (wakeAssertionID != 0) {
        IOPMAssertionRelease(wakeAssertionID);
        wakeAssertionID = 0;
    }
    io_registry_entry_t reg = IORegistryEntryFromPath(kIOMasterPortDefault, "IOService:/IOResources/IODisplayWrangler");
    if (reg) {
        IORegistryEntrySetCFProperty(reg, CFSTR("IORequestIdle"), kCFBooleanTrue);
        IOObjectRelease(reg);
    }
}