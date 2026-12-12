/* Linux test fixture: make a second writer's change between the metadata
 * probe and the commit, without depending on process scheduling. */
#define _GNU_SOURCE
#include <stdio.h>
#include <stdlib.h>
#include <string.h>
#include <sys/syscall.h>
#include <sys/xattr.h>
#include <unistd.h>

ssize_t listxattr(const char *path, char *names, size_t size)
{
    const char *target = getenv("QE_TEST_TARGET");
    const char *replacement = getenv("QE_TEST_REPLACEMENT");

    if (target && !strcmp(path, target)) {
        if (!names && replacement) {
            if (rename(replacement, path) < 0)
                abort();
        } else if (names && !replacement) {
            if (setxattr(path, "user.qe-added", "1", 1, XATTR_CREATE) < 0)
                abort();
        }
    }
    return syscall(SYS_listxattr, path, names, size);
}
