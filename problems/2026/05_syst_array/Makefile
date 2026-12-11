TOPLEVEL := sa_axi
MODULE   := sa_axi_tb

RTL_LIST :=  \
	src/pe.sv \
	src/sr.sv \
	src/sa_core.sv \
	src/sa_top.sv \
	src/delay_line.sv \
	src/fifo.sv \
	src/credit_cnt.sv \
	src/sa_flow_control.sv \
	src/transpose.sv \
	src/addr_gen.sv \
	src/sa_axi.sv \

WIDTH ?= 16
SIZE  ?= 4

SIM ?= verilator
TOPLEVEL_LANG := verilog

VCD_FILE := dump.vcd

VERILOG_SOURCES += $(addprefix $(CURDIR)/, $(RTL_LIST))

export PYTHONPATH := $(CURDIR)/src:$(PYTHONPATH)
export WIDTH
export SIZE

ifeq ($(SIM), verilator)
EXTRA_ARGS += --trace --trace-structs
EXTRA_ARGS += -GWIDTH=$(WIDTH) -GSIZE=$(SIZE)
endif

include $(shell cocotb-config --makefiles)/Makefile.sim

lint: $(RTL_LIST)
	verilator --lint-only --top-module $(TOPLEVEL) $^

clean::
	rm -rf __pycache__ src/__pycache__ results.xml

waves: $(VCD_FILE)
	gtkwave $(VCD_FILE) &

.PHONY: lint waves
