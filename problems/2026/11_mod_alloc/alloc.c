#include <stdio.h>
#include <errno.h>
#include <fcntl.h>
#include <unistd.h>
#include <sys/ioctl.h>
#include "cmds.h"

#define DEVICE "/dev/mod_alloc"
#define STEP   4096ULL

static int try_alloc(int fd, unsigned long cmd, __u64 size)
{
    if (ioctl(fd, cmd, &size)) {
        if (errno != ENOMEM && errno != EINVAL) {
            perror("alloc");
            return -1;
        }
        return 0;
    }

    if (ioctl(fd, MOD_FREE)) {
        perror("free");
        return -1;
    }

    return 1;
}

static int find_max(int fd, unsigned long cmd, __u64 *max)
{
    __u64 lo = 0;
    __u64 hi = STEP;
    int ret;

    while ((ret = try_alloc(fd, cmd, hi)) == 1) {
        lo = hi;
        hi *= 2;
    }
    if (ret < 0)
        return -1;

    while (hi - lo > STEP) {
        __u64 mid = lo + (hi - lo) / 2;

        ret = try_alloc(fd, cmd, mid);
        if (ret < 0)
            return -1;

        if (ret)
            lo = mid;
        else
            hi = mid;
    }

    *max = lo;
    return 0;
}

int main(void)
{
    __u64 vmalloc_max;
    __u64 kmalloc_max;
    int fd;

    fd = open(DEVICE, O_RDONLY);
    if (fd < 0) {
        perror("open " DEVICE);
        return 1;
    }

    if (find_max(fd, MOD_VMALLOC, &vmalloc_max)) {
        close(fd);
        return 1;
    }
    printf("vmalloc max: %llu bytes (%llu MiB)\n",
           (unsigned long long)vmalloc_max, (unsigned long long)(vmalloc_max >> 20));

    if (find_max(fd, MOD_KMALLOC, &kmalloc_max)) {
        close(fd);
        return 1;
    }
    printf("kmalloc max: %llu bytes (%llu KiB)\n",
           (unsigned long long)kmalloc_max, (unsigned long long)(kmalloc_max >> 10));

    close(fd);
    return 0;
}
