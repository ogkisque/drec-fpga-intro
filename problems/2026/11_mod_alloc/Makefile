obj-m := mod_alloc.o

KERNELDIR ?= /lib/modules/$(shell uname -r)/build
PWD := $(shell pwd)

all:
	$(MAKE) -C $(KERNELDIR) M=$(PWD) modules

test: alloc.c cmds.h
	$(CC) -O2 -Wall alloc.c -o alloc

clean:
	$(MAKE) -C $(KERNELDIR) M=$(PWD) clean
	rm -f alloc

.PHONY: all test clean
