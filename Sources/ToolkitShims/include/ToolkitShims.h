#ifndef TOOLKIT_SHIMS_H
#define TOOLKIT_SHIMS_H

#include <CoreServices/CoreServices.h>
#include <sys/types.h>
#include <stdint.h>

CFStringRef ToolkitSessionLoginItemsKind(void);
int ToolkitRemoveLoginItem(CFURLRef url);
int ToolkitLivePids(pid_t *outPids, int maxPids);
int ToolkitProcPath(pid_t pid, char *outPath, unsigned long maxLength);
int ToolkitProcUsage(pid_t pid, double *outCpuSeconds, double *outMemoryBytes);
int ToolkitTerminate(pid_t pid);
int ToolkitTerminateForced(pid_t pid);
int ToolkitProcessExists(pid_t pid);
double ToolkitSystemCPUPercent(double windowSeconds);
int ToolkitReadCPUTicks(double *outBusy, double *outTotal);
void ToolkitSystemMemory(int64_t *outUsed, int64_t *outTotal);

#endif
