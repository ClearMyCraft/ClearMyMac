#include "ScanningShims.h"
#include <dispatch/dispatch.h>
#include <fcntl.h>
#include <stdatomic.h>
#include <stdlib.h>
#include <string.h>
#include <unistd.h>
#include <sys/attr.h>
#include <sys/stat.h>
#include <sys/vnode.h>

#define CMM_BULK_BUF_SIZE 65536

static struct attrlist cmm_make_attrlist(void) {
    struct attrlist al;
    memset(&al, 0, sizeof(al));
    al.bitmapcount = ATTR_BIT_MAP_COUNT;
    al.commonattr = ATTR_CMN_RETURNED_ATTRS
                  | ATTR_CMN_NAME
                  | ATTR_CMN_DEVID
                  | ATTR_CMN_OBJTYPE
                  | ATTR_CMN_MODTIME
                  | ATTR_CMN_FILEID;
    al.fileattr = ATTR_FILE_LINKCOUNT
                | ATTR_FILE_TOTALSIZE
                | ATTR_FILE_ALLOCSIZE;
    return al;
}

static void cmm_parse_entry(const char *record, CMMDirEntry *out) {
    const char *p = record + 4;
    attribute_set_t ret;
    memcpy(&ret, p, sizeof(ret));
    p += sizeof(ret);

    out->name = "";
    out->nameLen = 0;
    if (ret.commonattr & ATTR_CMN_NAME) {
        attrreference_t ref;
        memcpy(&ref, p, sizeof(ref));
        out->name = p + ref.attr_dataoffset;
        out->nameLen = ref.attr_length > 0 ? ref.attr_length - 1 : 0;
        p += sizeof(ref);
    }

    out->dev = 0;
    if (ret.commonattr & ATTR_CMN_DEVID) {
        dev_t d = 0;
        memcpy(&d, p, sizeof(d));
        out->dev = (int32_t)d;
        p += sizeof(d);
    }

    out->objType = 0;
    if (ret.commonattr & ATTR_CMN_OBJTYPE) {
        fsobj_type_t obj = 0;
        memcpy(&obj, p, sizeof(obj));
        out->objType = (uint32_t)obj;
        p += sizeof(obj);
    }

    out->mtimeSec = 0;
    out->mtimeNsec = 0;
    if (ret.commonattr & ATTR_CMN_MODTIME) {
        struct timespec mt;
        memcpy(&mt, p, sizeof(mt));
        out->mtimeSec = (int64_t)mt.tv_sec;
        out->mtimeNsec = (int64_t)mt.tv_nsec;
        p += sizeof(mt);
    }

    out->ino = 0;
    if (ret.commonattr & ATTR_CMN_FILEID) {
        uint64_t ino = 0;
        memcpy(&ino, p, sizeof(ino));
        out->ino = ino;
        p += sizeof(ino);
    }

    out->linkCount = 1;
    if (ret.fileattr & ATTR_FILE_LINKCOUNT) {
        uint32_t nlink = 1;
        memcpy(&nlink, p, sizeof(nlink));
        out->linkCount = nlink;
        p += sizeof(nlink);
    }

    int64_t totalSize = 0;
    if (ret.fileattr & ATTR_FILE_TOTALSIZE) {
        off_t tot = 0;
        memcpy(&tot, p, sizeof(tot));
        totalSize = (int64_t)tot;
        p += sizeof(tot);
    }

    int64_t allocSize = totalSize;
    if (ret.fileattr & ATTR_FILE_ALLOCSIZE) {
        off_t alloc = 0;
        memcpy(&alloc, p, sizeof(alloc));
        allocSize = (int64_t)alloc;
        p += sizeof(alloc);
    }

    out->logicalBytes = totalSize;
    out->onDiskBytes = allocSize;
}

int CMMReadDirBulk(
    const char *dirPath,
    void *visitorCtx,
    CMMDirEntryVisitorFn visitor
) {
    if (!dirPath || !visitor) return -1;
    int fd = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return -1;

    char *buf = (char *)malloc(CMM_BULK_BUF_SIZE);
    if (!buf) {
        close(fd);
        return -1;
    }

    struct attrlist al = cmm_make_attrlist();
    int totalVisited = 0;

    while (1) {
        int count = getattrlistbulk(fd, &al, buf, CMM_BULK_BUF_SIZE, 0);
        if (count <= 0) break;
        const char *cursor = buf;
        for (int i = 0; i < count; i++) {
            uint32_t recLen = 0;
            memcpy(&recLen, cursor, sizeof(recLen));
            if (recLen < 4) break;

            CMMDirEntry entry;
            cmm_parse_entry(cursor, &entry);
            if (entry.nameLen > 0 &&
                !(entry.nameLen == 1 && entry.name[0] == '.') &&
                !(entry.nameLen == 2 && entry.name[0] == '.' && entry.name[1] == '.')) {
                visitor(visitorCtx, &entry);
                totalVisited++;
            }
            cursor += recLen;
        }
    }

    free(buf);
    close(fd);
    return totalVisited;
}

typedef struct {
    char **items;
    size_t count;
    size_t capacity;
} CMMPathStack;

static void cmm_stack_push_owned(CMMPathStack *s, char *ownedPath) {
    if (!ownedPath) return;
    if (s->count == s->capacity) {
        size_t nextCap = s->capacity == 0 ? 128 : s->capacity * 2;
        char **grown = (char **)realloc(s->items, nextCap * sizeof(char *));
        if (!grown) {
            free(ownedPath);
            return;
        }
        s->items = grown;
        s->capacity = nextCap;
    }
    s->items[s->count++] = ownedPath;
}

static void cmm_stack_push(CMMPathStack *s, const char *parent, size_t parentLen, const char *name, size_t nameLen) {
    int needSlash = (parentLen > 0 && parent[parentLen - 1] != '/') ? 1 : 0;
    size_t fullLen = parentLen + (size_t)needSlash + nameLen;
    char *copy = (char *)malloc(fullLen + 1);
    if (!copy) return;
    memcpy(copy, parent, parentLen);
    if (needSlash) copy[parentLen] = '/';
    memcpy(copy + parentLen + (size_t)needSlash, name, nameLen);
    copy[fullLen] = '\0';
    cmm_stack_push_owned(s, copy);
}

static char *cmm_stack_pop(CMMPathStack *s) {
    if (s->count == 0) return NULL;
    return s->items[--s->count];
}

static void cmm_stack_free_all(CMMPathStack *s) {
    for (size_t i = 0; i < s->count; i++) {
        free(s->items[i]);
    }
    free(s->items);
    s->items = NULL;
    s->count = 0;
    s->capacity = 0;
}

/// Scans a single directory fd into `acc` and pushes child directories onto `outDirs`.
static void cmm_scan_one_dir(
    const char *dirPath,
    int32_t rootDev,
    const struct attrlist *al,
    char *buf,
    void *linkCtx,
    CMMHardLinkCheckFn isFirstLink,
    CMMPathStack *outDirs,
    CMMSumTreeResult *acc
) {
    int fd = open(dirPath, O_RDONLY | O_DIRECTORY | O_NOFOLLOW | O_CLOEXEC);
    if (fd < 0) return;

    size_t dirLen = strlen(dirPath);
    while (1) {
        int count = getattrlistbulk(fd, (void *)al, buf, CMM_BULK_BUF_SIZE, 0);
        if (count <= 0) break;

        const char *cursor = buf;
        for (int i = 0; i < count; i++) {
            uint32_t recLen = 0;
            memcpy(&recLen, cursor, sizeof(recLen));
            if (recLen < 4) break;

            CMMDirEntry entry;
            cmm_parse_entry(cursor, &entry);
            cursor += recLen;

            if (entry.nameLen == 0) continue;
            if (entry.nameLen == 1 && entry.name[0] == '.') continue;
            if (entry.nameLen == 2 && entry.name[0] == '.' && entry.name[1] == '.') continue;

            if (entry.objType == CMM_OBJ_LNK) {
                continue;
            } else if (entry.objType == CMM_OBJ_DIR) {
                if (entry.dev != rootDev) continue;
                cmm_stack_push(outDirs, dirPath, dirLen, entry.name, entry.nameLen);
            } else if (entry.objType == CMM_OBJ_REG) {
                bool first = true;
                if (entry.linkCount > 1 && isFirstLink) {
                    first = isFirstLink(linkCtx, entry.dev, entry.ino);
                }
                if (first) {
                    acc->totalBytes += entry.onDiskBytes;
                }
                if (!acc->hasMtime || entry.mtimeSec > acc->latestMtimeSec) {
                    acc->latestMtimeSec = entry.mtimeSec;
                    acc->hasMtime = 1;
                }
                acc->fileCount += 1;
            }
        }
    }
    close(fd);
}

CMMSumTreeResult CMMSumTree(
    const char *rootPath,
    void *linkCtx,
    CMMHardLinkCheckFn isFirstLink,
    void *cancelCtx,
    CMMCancelCheckFn isCancelled
) {
    CMMSumTreeResult res;
    memset(&res, 0, sizeof(res));
    if (!rootPath) return res;
    if (isCancelled && isCancelled(cancelCtx)) return res;

    struct stat st;
    if (lstat(rootPath, &st) != 0) return res;
    if (S_ISLNK(st.st_mode)) return res;

    res.exists = 1;
    if (!S_ISDIR(st.st_mode)) {
        res.isDirectory = 0;
        if (S_ISREG(st.st_mode)) {
            bool countBytes = true;
            if (st.st_nlink > 1 && isFirstLink) {
                countBytes = isFirstLink(linkCtx, (int32_t)st.st_dev, (uint64_t)st.st_ino);
            }
            res.totalBytes = countBytes ? (int64_t)st.st_blocks * 512 : 0;
            res.latestMtimeSec = (int64_t)st.st_mtimespec.tv_sec;
            res.hasMtime = 1;
            res.fileCount = 1;
        }
        return res;
    }

    res.isDirectory = 1;
    const int32_t rootDev = (int32_t)st.st_dev;
    const struct attrlist al = cmm_make_attrlist();

    char *buf = (char *)malloc(CMM_BULK_BUF_SIZE);
    if (!buf) return res;

    // Expand up to 2 shallow levels so giant single-root bundles (Xcode.app, DerivedData/*,
    // git worktree node_modules) expose dozens of subtrees for multi-core work stealing.
    CMMPathStack frontier = { NULL, 0, 0 };
    cmm_scan_one_dir(rootPath, rootDev, &al, buf, linkCtx, isFirstLink, &frontier, &res);

    if (frontier.count > 0 && frontier.count < 24) {
        CMMPathStack nextFrontier = { NULL, 0, 0 };
        for (size_t i = 0; i < frontier.count; i++) {
            cmm_scan_one_dir(frontier.items[i], rootDev, &al, buf, linkCtx, isFirstLink, &nextFrontier, &res);
            free(frontier.items[i]);
        }
        free(frontier.items);
        frontier = nextFrontier;
    }

    if (frontier.count > 0 && frontier.count < 24) {
        CMMPathStack nextFrontier = { NULL, 0, 0 };
        for (size_t i = 0; i < frontier.count; i++) {
            cmm_scan_one_dir(frontier.items[i], rootDev, &al, buf, linkCtx, isFirstLink, &nextFrontier, &res);
            free(frontier.items[i]);
        }
        free(frontier.items);
        frontier = nextFrontier;
    }

    if (frontier.count <= 1) {
        // Small directory: finish right on this thread with zero dispatch overhead.
        size_t visited = 0;
        char *dir = NULL;
        while ((dir = cmm_stack_pop(&frontier)) != NULL) {
            if (isCancelled && ((visited++ & 31) == 0) && isCancelled(cancelCtx)) {
                free(dir);
                break;
            }
            cmm_scan_one_dir(dir, rootDev, &al, buf, linkCtx, isFirstLink, &frontier, &res);
            free(dir);
        }
        cmm_stack_free_all(&frontier);
        free(buf);
        return res;
    }

    free(buf);

    // Parallel dynamic work-stealing across up to 8 GCD workers for large subtrees.
    const size_t jobCount = frontier.count;
    const size_t workerCount = jobCount < 8 ? jobCount : 8;
    __block _Atomic size_t nextJob = 0;
    CMMSumTreeResult *partials = (CMMSumTreeResult *)calloc(workerCount, sizeof(CMMSumTreeResult));
    if (!partials) {
        cmm_stack_free_all(&frontier);
        return res;
    }

    char **jobPaths = frontier.items;
    dispatch_apply(workerCount, dispatch_get_global_queue(QOS_CLASS_USER_INITIATED, 0), ^(size_t w) {
        char *wBuf = (char *)malloc(CMM_BULK_BUF_SIZE);
        if (!wBuf) return;
        CMMPathStack localStack = { NULL, 0, 0 };
        CMMSumTreeResult localAcc;
        memset(&localAcc, 0, sizeof(localAcc));

        while (1) {
            size_t idx = atomic_fetch_add_explicit(&nextJob, 1, memory_order_relaxed);
            if (idx >= jobCount) break;
            cmm_stack_push_owned(&localStack, jobPaths[idx]);
            jobPaths[idx] = NULL;

            char *sub = NULL;
            while ((sub = cmm_stack_pop(&localStack)) != NULL) {
                cmm_scan_one_dir(sub, rootDev, &al, wBuf, linkCtx, isFirstLink, &localStack, &localAcc);
                free(sub);
            }
        }

        cmm_stack_free_all(&localStack);
        free(wBuf);
        partials[w] = localAcc;
    });

    for (size_t w = 0; w < workerCount; w++) {
        res.totalBytes += partials[w].totalBytes;
        res.fileCount += partials[w].fileCount;
        if (partials[w].hasMtime && (!res.hasMtime || partials[w].latestMtimeSec > res.latestMtimeSec)) {
            res.latestMtimeSec = partials[w].latestMtimeSec;
            res.hasMtime = 1;
        }
    }

    for (size_t i = 0; i < jobCount; i++) {
        free(jobPaths[i]);
    }
    free(jobPaths);
    free(partials);
    return res;
}
