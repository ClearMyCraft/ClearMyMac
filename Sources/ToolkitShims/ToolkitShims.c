#include "ToolkitShims.h"
#include <sys/sysctl.h>
#include <sys/proc.h>
#include <sys/resource.h>
#include <libproc.h>
#include <signal.h>
#include <stdlib.h>
#include <unistd.h>
#include <math.h>
#include <mach/mach.h>
#include <mach/mach_host.h>
#include <mach/host_info.h>
#include <mach/vm_statistics.h>

#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
CFStringRef ToolkitSessionLoginItemsKind(void) {
    return kLSSharedFileListSessionLoginItems;
}

int ToolkitRemoveLoginItem(CFURLRef target) {
    LSSharedFileListRef list = LSSharedFileListCreate(kCFAllocatorDefault, kLSSharedFileListSessionLoginItems, NULL);
    if (!list) return 0;
    int removed = 0;
    CFArrayRef snapshot = LSSharedFileListCopySnapshot(list, NULL);
    if (snapshot) {
        for (CFIndex i = 0; i < CFArrayGetCount(snapshot); i++) {
            LSSharedFileListItemRef item = (LSSharedFileListItemRef)CFArrayGetValueAtIndex(snapshot, i);
            CFURLRef resolved = LSSharedFileListItemCopyResolvedURL(item, kLSSharedFileListNoUserInteraction | kLSSharedFileListDoNotMountVolumes, NULL);
            if (resolved) {
                if (CFEqual(resolved, target)) {
                    removed = (LSSharedFileListItemRemove(list, item) == noErr) ? 1 : 0;
                }
                CFRelease(resolved);
                if (removed) break;
            }
        }
        CFRelease(snapshot);
    }
    CFRelease(list);
    return removed;
}
#pragma clang diagnostic pop

int ToolkitLivePids(pid_t *outPids, int maxPids) {
    int mib[3] = { CTL_KERN, KERN_PROC, KERN_PROC_ALL };
    size_t needed = 0;
    if (sysctl(mib, 3, NULL, &needed, NULL, 0) != 0 || needed == 0) return 0;
    struct kinfo_proc *procs = malloc(needed);
    if (!procs) return 0;
    if (sysctl(mib, 3, procs, &needed, NULL, 0) != 0) {
        free(procs);
        return 0;
    }
    int count = (int)(needed / sizeof(struct kinfo_proc));
    int written = 0;
    for (int i = 0; i < count && written < maxPids; i++) {
        pid_t pid = procs[i].kp_proc.p_pid;
        if (pid <= 0) continue;
        if (procs[i].kp_proc.p_stat == SZOMB) continue;
        outPids[written++] = pid;
    }
    free(procs);
    return written;
}

int ToolkitProcPath(pid_t pid, char *outPath, unsigned long maxLength) {
    if (proc_pidpath(pid, outPath, (uint32_t)maxLength) > 0) return 1;
    return proc_name(pid, outPath, (uint32_t)maxLength) > 0 ? 1 : 0;
}

int ToolkitProcUsage(pid_t pid, double *outCpuSeconds, double *outMemoryBytes) {
    struct rusage_info_v2 usage;
    if (proc_pid_rusage(pid, RUSAGE_INFO_V2, (rusage_info_t *)&usage) != 0) return 0;
    *outCpuSeconds = (double)usage.ri_user_time + (double)usage.ri_system_time;
    *outMemoryBytes = (double)usage.ri_phys_footprint;
    return 1;
}

int ToolkitTerminate(pid_t pid) {
    return kill(pid, SIGTERM) == 0 ? 1 : 0;
}

int ToolkitTerminateForced(pid_t pid) {
    return kill(pid, SIGKILL) == 0 ? 1 : 0;
}

int ToolkitProcessExists(pid_t pid) {
    return kill(pid, 0) == 0 ? 1 : 0;
}

static int read_cpu_ticks(double *user, double *system, double *idle, double *nice) {
    natural_t processorCount = 0;
    processor_info_array_t cpuInfo = NULL;
    mach_msg_type_number_t infoCount = 0;
    kern_return_t kr = host_processor_info(mach_host_self(), PROCESSOR_CPU_LOAD_INFO, &processorCount, &cpuInfo, &infoCount);
    if (kr != KERN_SUCCESS || processorCount == 0) {
        if (cpuInfo) vm_deallocate(mach_task_self(), (vm_address_t)cpuInfo, (vm_size_t)infoCount * sizeof(integer_t));
        return 0;
    }
    double totalUser = 0, totalSystem = 0, totalIdle = 0, totalNice = 0;
    for (natural_t i = 0; i < processorCount; i++) {
        totalUser += cpuInfo[i * CPU_STATE_MAX + CPU_STATE_USER];
        totalSystem += cpuInfo[i * CPU_STATE_MAX + CPU_STATE_SYSTEM];
        totalIdle += cpuInfo[i * CPU_STATE_MAX + CPU_STATE_IDLE];
        totalNice += cpuInfo[i * CPU_STATE_MAX + CPU_STATE_NICE];
    }
    vm_deallocate(mach_task_self(), (vm_address_t)cpuInfo, (vm_size_t)infoCount * sizeof(integer_t));
    *user = totalUser;
    *system = totalSystem;
    *idle = totalIdle;
    *nice = totalNice;
    return (int)processorCount;
}

double ToolkitSystemCPUPercent(double windowSeconds) {
    double u1 = 0, s1 = 0, i1 = 0, n1 = 0;
    double u2 = 0, s2 = 0, i2 = 0, n2 = 0;
    if (read_cpu_ticks(&u1, &s1, &i1, &n1) == 0) return -1.0;
    double window = fmin(fmax(windowSeconds, 0.05), 1.0);
    usleep((useconds_t)(window * 1000000.0));
    if (read_cpu_ticks(&u2, &s2, &i2, &n2) == 0) return -1.0;
    double busy = (u2 - u1) + (s2 - s1) + (n2 - n1);
    double total = busy + (i2 - i1);
    if (total <= 0) return 0.0;
    return busy / total * 100.0;
}

int ToolkitReadCPUTicks(double *outBusy, double *outTotal) {
    double u = 0, s = 0, i = 0, n = 0;
    if (!outBusy || !outTotal) return 0;
    if (read_cpu_ticks(&u, &s, &i, &n) == 0) return 0;
    *outBusy = u + s + n;
    *outTotal = *outBusy + i;
    return 1;
}

void ToolkitSystemMemory(int64_t *outUsed, int64_t *outTotal) {
    struct host_basic_info basic;
    mach_msg_type_number_t basicCount = HOST_BASIC_INFO_COUNT;
    struct vm_statistics64 stats;
    mach_msg_type_number_t statsCount = HOST_VM_INFO64_COUNT;
    *outUsed = 0;
    *outTotal = 0;
    if (host_info(mach_host_self(), HOST_BASIC_INFO, (host_info_t)&basic, &basicCount) != KERN_SUCCESS) return;
    if (host_statistics64(mach_host_self(), HOST_VM_INFO64, (host_info64_t)&stats, &statsCount) != KERN_SUCCESS) return;
    *outTotal = (int64_t)basic.max_mem;
    int64_t pageSize = (int64_t)sysconf(_SC_PAGESIZE);
    *outUsed = (int64_t)stats.active_count * pageSize
             + (int64_t)stats.wire_count * pageSize
             + (int64_t)stats.compressor_page_count * pageSize;
}

