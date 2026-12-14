#ifndef MOD_ALLOC_CMDS_H
#define MOD_ALLOC_CMDS_H

#include <linux/types.h>
#include <linux/ioctl.h>

#define MOD_KMALLOC _IOW('a', 0x40, __u64)
#define MOD_VMALLOC _IOW('a', 0x41, __u64)
#define MOD_FREE    _IO('a', 0x42)

#endif
