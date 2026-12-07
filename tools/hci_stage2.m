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
// Build: make hci-stage2        Run as root: sudo ./build/release/hci-stage2 --kill
//
// --kill is the mode that actually tests the question. Without SIP you cannot bootout Apple's own
// daemon ("Boot-out failed: 150 … while System Integrity Protection is engaged"), but a signal
// works — that is why Lucid v1 uses SIGTERM plus a watchdog. So: TERM bluetoothd, race the open
// before launchd respawns it, close immediately, and confirm the daemon took the slot back.

#import <Foundation/Foundation.h>
#include <IOKit/IOKitLib.h>
#include <unistd.h>
#include <signal.h>
#include <stdio.h>
#include <stdlib.h>
#include <string.h>

static const char *kLabel = "system/com.apple.bluetoothd";
static int g_argc = 0;
static char **g_argv = NULL;
static const char *cmdline_flags(void) { return g_argc > 1 ? g_argv[1] : ""; }
static char pidBuf[32];
static const char *pidOfBluetoothd(void) {
    pidBuf[0] = 0;
    FILE *f = popen("pgrep -x bluetoothd | head -1", "r");
    if (f) { fgets(pidBuf, sizeof pidBuf, f); pclose(f); }
    return pidBuf;
}
static const char *kPlist = "/System/Library/LaunchDaemons/com.apple.bluetoothd.plist";
static volatile sig_atomic_t gRestoreRequested = 0;
volatile sig_atomic_t g_stoppedPid = 0;

static void onSignal(int sig) { (void)sig; gRestoreRequested = 1; }

// Runs on every exit path, including atexit. Restarts bluetoothd and says whether it came back.
static void restoreBluetoothd(void) {
    printf("\n[restore] religando o bluetoothd...\n");
    fflush(stdout);
    extern volatile sig_atomic_t g_stoppedPid;
    if (g_stoppedPid > 1) {
        kill((pid_t)g_stoppedPid, SIGCONT);
        printf("[restore] SIGCONT em %d (o congelado voltou a rodar)\n", g_stoppedPid);
        g_stoppedPid = 0;
    }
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

int main(int argc, char **argv) {
    g_argc = argc; g_argv = argv;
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
        system("ioreg -p IOService -c IOBluetoothHCIController -r -l 2>/dev/null | grep -o 'IOUserClientCreator\" = \"[^\"]*\"' | sort -u | head -3");

        // --kill: signal the holder (SIP does not block signals) instead of booting out the job.
        int useKill = strstr(cmdline_flags(), "--kill") != NULL;

        // 1) release the slot
        int useFreeze = strstr(cmdline_flags(), "--freeze") != NULL;
        pid_t stoppedPid = 0;   // quem deixamos congelado e que PRECISA ser religado na saída

        pid_t origPid = 0;
        if (useKill) {
            origPid = (pid_t)atoi(pidOfBluetoothd());
            printf("\n[1] kill -TERM bluetoothd (pid %d)\n", origPid);
            fflush(stdout);
            if (origPid > 1) kill(origPid, SIGTERM);
            // Espera o ORIGINAL morrer (não "existe um bluetoothd": o launchd religa em ~1 s e isso
            // já foi medido — a janela de corrida é de cerca de um segundo).
            for (int i = 0; i < 60; i++) {
                if (kill(origPid, 0) != 0) { printf("    original morreu em %d ms\n", i * 50); break; }
                usleep(50 * 1000);
            }
        } else {
            printf("\n[1] launchctl bootout %s\n", kLabel);
            fflush(stdout);
            char cmd[512];
            snprintf(cmd, sizeof cmd, "launchctl bootout %s", kLabel);
            int rc = system(cmd);
            printf("    bootout rc=%d\n", rc);
            for (int i = 0; i < 12 && system("pgrep -x bluetoothd > /dev/null 2>&1") == 0; i++) usleep(500 * 1000);
        }
        int holderGone = (origPid <= 1) || (kill(origPid, 0) != 0);
        printf("    bluetoothd ainda vivo? %s\n", holderGone ? "não (slot liberado)" : "SIM — o detentor nunca saiu");
        if (!holderGone)
            printf("    ATENÇÃO: sem o detentor fora, esta run NÃO testa a pergunta da etapa 2A.\n"
                   "    (bootout é recusado com SIP ativo; só kill(2) libera o slot)\n");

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
            IOReturn r0 = 0xe00002c7;
            if (useKill) {
                // --freeze reproduz o watchdog do Lucid v1 (replacement_stop): assim que o launchd
                // relança o bluetoothd, congelamos ANTES de ele abrir o HCI, e então tentamos nós.
                // Distingue "cliente-zumbi do kext" de "o substituto chegou primeiro".
                double t0 = CFAbsoluteTimeGetCurrent();
                for (int i = 0; i < 600; i++) {
                    if (useFreeze && stoppedPid == 0) {
                        pid_t fresh = (pid_t)atoi(pidOfBluetoothd());
                        if (fresh > 1 && fresh != origPid) {
                            if (kill(fresh, SIGSTOP) == 0) {
                                stoppedPid = fresh;
                                g_stoppedPid = fresh;
                                printf("    congelado o substituto pid %d em %.0f ms\n", fresh, (CFAbsoluteTimeGetCurrent() - t0) * 1000);
                            }
                        }
                    }
                    io_object_t s2 = IOServiceGetMatchingService(kIOMainPortDefault, IOServiceNameMatching("IOBluetoothHCIController"));
                    if (s2 != IO_OBJECT_NULL) { r0 = tryOpen(s2, 0, &conn); IOObjectRelease(s2); }
                    if (r0 == KERN_SUCCESS) { printf("    ABRIU após %.0f ms (tentativa %d)\n", (CFAbsoluteTimeGetCurrent() - t0) * 1000, i + 1); break; }
                    usleep(10 * 1000);
                }
                if (r0 != KERN_SUCCESS) printf("    não abriu em %.0f ms (último kr=0x%08x)\n", (CFAbsoluteTimeGetCurrent() - t0) * 1000, r0);
                if (useFreeze && stoppedPid > 0) {
                    // Existe ainda um IOBluetoothHCIUserClient com o detentor morto? Isso é o
                    // desempate cliente-zumbi vs corrida.
                    printf("    user clients do HCI agora: %s\n",
                           system("ioreg -p IOService -c IOBluetoothHCIController -r -l 2>/dev/null | grep -c IOBluetoothHCIUserClient") == 0 ? "(contado acima)" : "(vazio)");
                }
            } else {
                r0 = tryOpen(svc, 0, &conn);
            }
            printf("[3] IOServiceOpen(type=0): kr=0x%08x %s\n", r0,
                   r0 == KERN_SUCCESS ? "<<< ABRIU" : "(não abriu)");
            if (r0 == KERN_SUCCESS) {
                verdict = 0;
                // Who are we, according to the kernel? Cheap, read-only, and proves the slot is ours.
                printf("[4] agora o holder é: ");
                fflush(stdout);
                system("ioreg -p IOService -c IOBluetoothHCIController -r -l 2>/dev/null | grep -o 'IOUserClientCreator\" = \"[^\"]*\"' | sort -u | head -3");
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
