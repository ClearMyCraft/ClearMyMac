#ifndef ScanningShims_h
#define ScanningShims_h

#include <stdint.h>
#include <stdbool.h>

#ifdef __cplusplus
extern "C" {
#endif

enum {
    CMM_OBJ_REG = 1,
    CMM_OBJ_DIR = 2,
    CMM_OBJ_LNK = 5
};

typedef struct {
    const char *name;
    uint32_t nameLen;
    uint32_t objType;
    int32_t dev;
    uint64_t ino;
    int64_t mtimeSec;
    int64_t mtimeNsec;
    uint32_t linkCount;
    int64_t onDiskBytes;
    int64_t logicalBytes;
} CMMDirEntry;

typedef struct {
    int32_t exists;
    int32_t isDirectory;
    int64_t totalBytes;
    int64_t latestMtimeSec;
    int32_t hasMtime;
    int64_t fileCount;
} CMMSumTreeResult;

typedef bool (*CMMHardLinkCheckFn)(void *ctx, int32_t dev, uint64_t ino);
typedef bool (*CMMCancelCheckFn)(void *ctx);
typedef void (*CMMDirEntryVisitorFn)(void *ctx, const CMMDirEntry *entry);

/// Reads a single directory via getattrlistbulk without following symlinks.
/// Returns >= 0 (number of entries visited) on success, or -1 if open failed.
int CMMReadDirBulk(
    const char *dirPath,
    void *visitorCtx,
    CMMDirEntryVisitorFn visitor
);

/// Iteratively sums an entire directory tree (or single file) on one volume (du -x),
/// skipping symlinks, deduplicating hard links (nlink > 1), and holding at most 1 FD open.
CMMSumTreeResult CMMSumTree(
    const char *rootPath,
    void *linkCtx,
    CMMHardLinkCheckFn isFirstLink,
    void *cancelCtx,
    CMMCancelCheckFn isCancelled
);

#ifdef __cplusplus
}
#endif

#endif /* ScanningShims_h */
