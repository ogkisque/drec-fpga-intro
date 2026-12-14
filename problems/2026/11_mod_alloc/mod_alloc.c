#include <linux/module.h>
#include <linux/miscdevice.h>
#include <linux/fs.h>
#include <linux/uaccess.h>
#include <linux/slab.h>
#include <linux/vmalloc.h>
#include <linux/mutex.h>
#include "cmds.h"

#define ALLOC_NONE    0
#define ALLOC_KMALLOC 1
#define ALLOC_VMALLOC 2

static DEFINE_MUTEX(alloc_lock);
static void *buf;
static int buf_type;
static size_t buf_size;

static const char *type_name(int type)
{
    switch (type) {
    case ALLOC_KMALLOC:
        return "kmalloc";
    case ALLOC_VMALLOC:
        return "vmalloc";
    default:
        return "none";
    }
}

static void free_buf(void)
{
    if (!buf)
        return;

    if (buf_type == ALLOC_KMALLOC)
        kfree(buf);
    else
        vfree(buf);

    pr_info(KBUILD_MODNAME ": free %s %zu bytes\n", type_name(buf_type), buf_size);

    buf = NULL;
    buf_type = ALLOC_NONE;
    buf_size = 0;
}

static long do_alloc(int type, size_t size)
{
    void *ptr;

    mutex_lock(&alloc_lock);

    free_buf();

    if (type == ALLOC_KMALLOC)
        ptr = kmalloc(size, GFP_KERNEL | __GFP_NOWARN);
    else
        ptr = __vmalloc(size, GFP_KERNEL | __GFP_NOWARN | __GFP_RETRY_MAYFAIL);

    if (!ptr) {
        pr_info(KBUILD_MODNAME ": %s %zu bytes: failed\n", type_name(type), size);
        mutex_unlock(&alloc_lock);
        return -ENOMEM;
    }

    buf = ptr;
    buf_type = type;
    buf_size = size;

    pr_info(KBUILD_MODNAME ": %s %zu bytes: ok\n", type_name(type), size);

    mutex_unlock(&alloc_lock);
    return 0;
}

static long alloc_ioctl(struct file *filp, unsigned int cmd, unsigned long arg)
{
    __u64 size;

    switch (cmd) {
        case MOD_KMALLOC:
        case MOD_VMALLOC:
            if (copy_from_user(&size, (void __user *)arg, sizeof(size)))
                return -EFAULT;
            if (size == 0 || (size_t)size != size)
                return -EINVAL;
            return do_alloc(cmd == MOD_KMALLOC ? ALLOC_KMALLOC : ALLOC_VMALLOC, size);

        case MOD_FREE:
            mutex_lock(&alloc_lock);
            free_buf();
            mutex_unlock(&alloc_lock);
            return 0;

        default:
            return -ENOTTY;
    }
}

static const struct file_operations alloc_fops = {
    .owner          = THIS_MODULE,
    .unlocked_ioctl = alloc_ioctl,
    .compat_ioctl   = compat_ptr_ioctl,
};

static struct miscdevice alloc_miscdev = {
    .minor = MISC_DYNAMIC_MINOR,
    .name  = KBUILD_MODNAME,
    .fops  = &alloc_fops,
    .mode  = 0600,
};

static int __init alloc_init(void)
{
    return misc_register(&alloc_miscdev);
}

static void __exit alloc_exit(void)
{
    misc_deregister(&alloc_miscdev);
    mutex_lock(&alloc_lock);
    free_buf();
    mutex_unlock(&alloc_lock);
}

module_init(alloc_init);
module_exit(alloc_exit);

MODULE_LICENSE("GPL");
MODULE_VERSION("1.0");
MODULE_DESCRIPTION("kmalloc/vmalloc allocation test");
