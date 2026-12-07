// SPDX-License-Identifier: GPL-3.0-only
//
// Spec 009, task T0, stage 2A: does the HCI user client open for us once its current holder is
// gone?
//
// Stage 1 proved the refusal is exclusivity, not privilege (kIOReturnExclusiveAccess for types
// 0..3 as uid 501 AND as root; ioreg shows IOUserClientCreator = "pid …, bluetoothd").
//
// This probe takes the slot and gives it back in the same process. It deliberately does NOT call
// any external method: the request buffer layout is only partly known (descriptor list, 2-byte
// opcode first, 0x74 bytes in) and guessing at a kernel user client can panic the machine.
// Opening, reading our own identity back, and closing is the whole experiment.
//
// Build: make hci-stage2        Run as root: sudo ./build/release/hci-stage2

#import <Foundation/Foundation.h>
#include <IOKit/IOKitLib.h>
#include <unistd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *kLabel = "system/com.apple.bluetoothd";
static const char *kPlist = "/System/Library/LaunchDaemons/com.apple.bluetoothd.plist";
static volatile sig_atomic_t gRestoreRequested = 0;

static void onSignal(int sig) { (void)sig; gRestoreRequested = 1; }

// Runs on every exit path, including atexit. Restarts bluetoothd and says whether it came back.
static void restoreBluetoothd(void) {
    printf("\n[restore] religando o bluetoothd...\n");
    fflush(stdout);
    int running = system("pgrep -x bluetoothd > /dev/null 2>&1") == 0;
    if (!running) {
        char cmd[512];
        snprintf(cmd, sizeof cmd, "launchctl bootstrap system %s 2>/dev/null", kPlist);
        if (system(cmd) != 0) {
            snprintf(cmd, sizeof cmd, "launchctl kickstart -k %s 2>/dev/null", kLabel);
            system(cmd);
        }
    } else {
        printf("[restore] ainda estava rodando; nada a fazer\n");
    }
    for (int i = 0; i < 20; i++) {
        if (system("pgrep -x bluetoothd > /dev/null 2>&1") == 0) {
            printf("[restore] bluetoothd de volta (verificado por pgrep)\n");
            fflush(stdout);
            return;
        }
        usleep(500 * 1000);
    }
    printf("[restore] FALHOU: bluetoothd não voltou sozinho. Rode:\n"
           "  sudo launchctl bootstrap system %s\n"
           "  sudo launchctl kickstart -k system/com.apple.bluetoothd\n", kPlist);
    fflush(stdout);
}

static void atRestore(void) { restoreBluetoothd(); }

static IOReturn tryOpen(io_service_t svc, uint32_t type, io_connect_t *out) {
    io_connect_t conn = IO_OBJECT_NULL;
    IOReturn r = IOServiceOpen(svc, mach_task_self(), type, &conn);
    if (r == KERN_SUCCESS && conn != IO_OBJECT_NULL) *out = conn;
    return r;
}

int main(void) {
    @autoreleasepool {
        if (geteuid() != 0) {
            fprintf(stderr, "precisa de root: sudo ./build/release/hci-stage2\n");
            return 2;
        }
        printf("hci-stage2A — spec 009 T0: o HCI abre quando o detentor sai?\n");
        printf("euid=0 pid=%d\n", getpid());

        signal(SIGINT, onSignal);
        signal(SIGTERM, onSignal);
        signal(SIGHUP, onSignal);
        atexit(atRestore);

        // Guard: never leave the radio ownerless because we hung somewhere.
        alarm(45);

        char before[128] = {0};
        FILE *f = popen("pgrep -x bluetoothd | head -1", "r");
        if (f) { fgets(before, sizeof before, f); pclose(f); }
        printf("\n[antes] bluetoothd pid=%s", before);
        printf("[antes] holder do HCI: ");
        fflush(stdout);
        system("ioreg -l -c IOBluetoothHCIUserClient 2>/dev/null | grep -o 'IOUserClientCreator\" = \"[^\"]*\"' | head -2");

        // 1) release the slot
        printf("\n[1] launchctl bootout %s\n", kLabel);
        fflush(stdout);
        char cmd[512];
        snprintf(cmd, sizeof cmd, "launchctl bootout %s", kLabel);
        int rc = system(cmd);
        printf("    bootout rc=%d\n", rc);
        for (int i = 0; i < 12 && system("pgrep -x bluetoothd > /dev/null 2>&1") == 0; i++) usleep(500 * 1000);
        int holderGone = system("pgrep -x bluetoothd > /dev/null 2>&1") != 0;
        printf("    bluetoothd ainda vivo? %s\n", holderGone ? "não (slot liberado)" : "SIM — o detentor nunca saiu");
        if (!holderGone)
            printf("    ATENÇÃO: sem o detentor fora, esta run NÃO testa a pergunta da etapa 2A.\n"
                   "    O bootout falha com SIP ativo (erro 150); só kill(2) libera o slot.\n");

        if (gRestoreRequested) { printf("interrompido antes de abrir\n"); return 1; }

        // 2) try to take it
        CFMutableDictionaryRef match = IOServiceNameMatching("IOBluetoothHCIController");
        if (!match) { printf("[2] IOServiceNameMatching -> NULL\n"); return 1; }
        // IOServiceGetMatchingService consumes the matching dict and returns the service (0 = none).
        io_service_t svc = IOServiceGetMatchingService(kIOMainPortDefault, match);
        printf("[2] IOServiceGetMatchingService: svc=%u\n", svc);

        int verdict = 1;
        if (svc != IO_OBJECT_NULL) {
            io_connect_t conn = IO_OBJECT_NULL;
            IOReturn r0 = tryOpen(svc, 0, &conn);
            printf("[3] IOServiceOpen(type=0): kr=0x%08x %s\n", r0,
                   r0 == KERN_SUCCESS ? "<<< ABRIU" : "(não abriu)");
            if (r0 == KERN_SUCCESS) {
                verdict = 0;
                // Who are we, according to the kernel? Cheap, read-only, and proves the slot is ours.
                printf("[4] agora o holder é: ");
                fflush(stdout);
                system("ioreg -l -c IOBluetoothHCIUserClient 2>/dev/null | grep -o 'IOUserClientCreator\" = \"[^\"]*\"' | head -2");
                printf("    (nosso pid = %d)\n", getpid());
                IOServiceClose(conn);
                printf("[5] IOServiceClose feito; nenhum método externo foi chamado\n");
            } else {
                for (uint32_t t = 1; t <= 3; t++) {
                    io_connect_t c2 = IO_OBJECT_NULL;
                    IOReturn rt = tryOpen(svc, t, &c2);
                    printf("[3] IOServiceOpen(type=%u): kr=0x%08x\n", t, rt);
                    if (rt == KERN_SUCCESS && c2 != IO_OBJECT_NULL) { verdict = 0; IOServiceClose(c2); }
                }
            }
            IOObjectRelease(svc);
        }

        // Nunca afirmar o que não foi medido: se o detentor não saiu, o resultado não responde nada.
        if (!holderGone) {
            printf("\nVEREDITO: INTESTADO — o detentor continuou no slot, então a recusa é a de sempre\n"
                   "           (kIOReturnExclusiveAccess) e não diz nada sobre o que acontece sem ele.\n");
            verdict = 3;
        } else {
            printf("\nVEREDITO: %s\n", verdict == 0
                ? "O CANAL ABRE COM O DETENTOR FORA — F0 caminho aberto para a 2B"
                : "NEGADO MESMO SEM O DETENTOR — o gate é outro (kext/entitlement); F0 vermelho");
        }
        fflush(stdout);

        alarm(0);
        restoreBluetoothd();   // also called by atexit; idempotent
        return verdict;
    }
}
