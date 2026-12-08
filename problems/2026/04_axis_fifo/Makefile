TOPLEVEL := axis_fifo
MODULE   := axis_fifo_tb

RTL_LIST :=  \
	src/fifo.sv \
	src/axis_fifo.sv \

DATA_WIDTH ?= 16
ADDR_WIDTH ?= 3

SIM ?= verilator
TOPLEVEL_LANG := verilog

VCD_FILE := dump.vcd

VERILOG_SOURCES += $(addprefix $(CURDIR)/, $(RTL_LIST))

export PYTHONPATH := $(CURDIR)/src:$(PYTHONPATH)
export DATA_WIDTH
export ADDR_WIDTH

ifeq ($(SIM), verilator)
EXTRA_ARGS += --trace --trace-structs
EXTRA_ARGS += -GDATA_WIDTH=$(DATA_WIDTH) -GADDR_WIDTH=$(ADDR_WIDTH)
endif

include $(shell cocotb-config --makefiles)/Makefile.sim

lint: $(RTL_LIST)
	verilator --lint-only --top-module $(TOPLEVEL) $^

clean::
	rm -rf __pycache__ src/__pycache__ results.xml

waves: $(VCD_FILE)
	gtkwave $(VCD_FILE) &

.PHONY: lint waves
