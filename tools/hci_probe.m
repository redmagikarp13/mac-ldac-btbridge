// SPDX-License-Identifier: GPL-3.0-only
//
// Spec 009, task T0 (gate F0), stage 1: is the HCI user client reachable at all?
//
// This tool only enumerates the IOKit registry and calls IOServiceOpen(). It deliberately does
// NOT call external methods: the method index that carries an HCI request is private to
// IOBluetooth.framework, and blind IOConnectCallMethod() against a system driver is not
// something to guess at. Getting that index is the next step, through disassembly of the
// framework rather than fuzzing.
//
// Build:  make hci-probe      Run:  ./build/release/hci-probe   (root changes the answer, and
// that difference is itself a data point; run unprivileged first.)

#import <Foundation/Foundation.h>
#include <IOKit/IOKitLib.h>
#include <bsm/libbsm.h>
#include <unistd.h>

static NSString *describe(IOReturn r) {
    switch (r) {
        case KERN_SUCCESS: return @"KERN_SUCCESS";
        case 0xe00002c0: return @"kIOReturnNotPrivileged";
        case 0xe00002c1: return @"kIOReturnForbidden";
        case 0xe00002c2: return @"kIOReturnBadArgument";
        case 0xe00002c4: return @"kIOReturnNoDevice";
        case 0xe00002c7: return @"kIOReturnExclusiveAccess";
        case 0xe00002d7: return @"kIOReturnNotOpen";
        case 0xe00002cc: return @"kIOReturnNotPermitted";
        default: return [NSString stringWithFormat:@"IOReturn 0x%08x", r];
    }
}

static void dumpProperties(io_service_t svc) {
    CFMutableDictionaryRef props = NULL;
    if (IORegistryEntryCreateCFProperties(svc, &props, kCFAllocatorDefault, kNilOptions) != KERN_SUCCESS || !props) {
        printf("    (properties unreadable)\n");
        return;
    }
    // Only the keys that say who this is; the property bag is large and mostly irrelevant.
    for (NSString *key in @[ @"IOClass", @"CFBundleIdentifier", @"IOParentMatch", @"VendorID", @"ProductID" ]) {
        id value = [(__bridge NSDictionary *)props objectForKey:key];
        if (value) printf("    %-19s = %s\n", key.UTF8String, [[value description] UTF8String]);
    }
    CFRelease(props);
}

static void probeClass(NSString *className) {
    printf("\n=== %s ===\n", className.UTF8String);
    CFMutableDictionaryRef matching = IOServiceMatching(className.UTF8String);
    if (!matching) { printf("  IOServiceMatching returned NULL\n"); return; }

    io_iterator_t it = IO_OBJECT_NULL;
    IOReturn r = IOServiceGetMatchingServices(kIOMainPortDefault, matching, &it);
    if (r != KERN_SUCCESS) { printf("  IOServiceGetMatchingServices: %s\n", describe(r).UTF8String); return; }

    int found = 0;
    io_service_t svc;
    while ((svc = IOIteratorNext(it)) != IO_OBJECT_NULL) {
        found++;
        char name[256] = {0};
        io_name_t regName;
        if (IORegistryEntryGetName(svc, regName) == KERN_SUCCESS) snprintf(name, sizeof name, "%s", regName);

        printf("  [%d] %s\n", found, name);
        dumpProperties(svc);

        // Types 0..3: drivers often use the connect type to distinguish client kinds, and
        // "which type opens" tells us whether the framework's own client is reachable.
        for (uint32_t type = 0; type <= 3; type++) {
            io_connect_t conn = IO_OBJECT_NULL;
            IOReturn openResult = IOServiceOpen(svc, mach_task_self(), type, &conn);
            printf("    IOServiceOpen(type=%u): %s", type, describe(openResult).UTF8String);
            if (openResult == KERN_SUCCESS && conn != IO_OBJECT_NULL) {
                printf("  [conexão estabelecida; nenhum método chamado]");
                IOServiceClose(conn);
            }
            printf("\n");
        }
        IOObjectRelease(svc);
    }
    if (!found) printf("  (nenhum service dessa classe)\n");
    IOObjectRelease(it);
}

int main(void) {
    @autoreleasepool {
        printf("hci-probe — spec 009 T0 stage 1 (enumera e abre; NÃO chama métodos)\n");
        printf("euid=%u (%s)  pid=%d\n", geteuid(), geteuid() == 0 ? "root" : "não-root", getpid());

        // Is the framework already loaded in this process? If a client of IOBluetooth exists,
        // its user client shows up as IOBluetoothHCIUserClient instances.
        printf("bluetoothd vivo? %s\n", system("pgrep -x bluetoothd > /dev/null 2>&1") == 0 ? "sim" : "não");

        probeClass(@"IOBluetoothHCIController");
        probeClass(@"IOBluetoothHCIUserClient");

        printf("\nInterpretação: kIOReturnNotPrivileged/NotPermitted aqui significa que a porta\n");
        printf("existe mas fecha para o nosso uid — o helper root teria chance. kIOReturnExclusiveAccess\n");
        printf("significa que outro cliente (quase certamente o bluetoothd) já tem o canal.\n");
    }
    return 0;
}
