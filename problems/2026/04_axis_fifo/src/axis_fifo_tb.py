import itertools
import os
from random import randint, randbytes

import cocotb
from cocotb.clock import Clock
from cocotb.regression import TestFactory
from cocotb.triggers import ClockCycles, RisingEdge, with_timeout
from cocotbext.axi import AxiStreamBus, AxiStreamFrame, AxiStreamSource, AxiStreamSink

DATA_WIDTH = int(os.getenv("DATA_WIDTH", "16"))
ADDR_WIDTH = int(os.getenv("ADDR_WIDTH", "3"))
DEPTH      = 1 << ADDR_WIDTH
BYTES      = DATA_WIDTH // 8

NR_FRAMES  = 32
MAX_BEATS  = 3 * DEPTH
TIMEOUT    = 1000000


class TB:
    def __init__(self, dut):
        self.dut = dut

        self.tx = AxiStreamSource(
            AxiStreamBus.from_prefix(dut, "s_axis"),
            dut.clk,
            dut.rst_n,
            reset_active_level=False
        )

        self.rx = AxiStreamSink(
            AxiStreamBus.from_prefix(dut, "m_axis"),
            dut.clk,
            dut.rst_n,
            reset_active_level=False
        )

        self.errors = 0
        self.s_cnt  = 0
        self.m_cnt  = 0

        cocotb.start_soon(Clock(dut.clk, 2, units="ns").start())
        cocotb.start_soon(self.check_hold())

    def set_idle_generator(self, generator=None):
        if generator:
            self.tx.set_pause_generator(generator())

    def set_backpressure_generator(self, generator=None):
        if generator:
            self.rx.set_pause_generator(generator())

    async def reset(self):
        self.dut.rst_n.setimmediatevalue(1)
        await ClockCycles(self.dut.clk, 2)
        self.dut.rst_n.value = 0
        await ClockCycles(self.dut.clk, 4)
        self.dut.rst_n.value = 1
        await ClockCycles(self.dut.clk, 2)

    async def check_hold(self):
        dut  = self.dut
        hold = False
        prev = None
        while True:
            await RisingEdge(dut.clk)
            if not dut.rst_n.value:
                hold = False
                continue

            if dut.s_axis_tvalid.value and dut.s_axis_tready.value:
                self.s_cnt += 1
            if dut.m_axis_tvalid.value and dut.m_axis_tready.value:
                self.m_cnt += 1

            cur = (int(dut.m_axis_tvalid.value),
                   int(dut.m_axis_tdata.value),
                   int(dut.m_axis_tlast.value))

            if hold and cur != prev:
                dut._log.error("m_axis changed while TVALID=1 TREADY=0: %s -> %s", prev, cur)
                self.errors += 1

            hold = bool(dut.m_axis_tvalid.value) and not bool(dut.m_axis_tready.value)
            prev = cur


def cycle_pause():
    return itertools.cycle([1, 1, 1, 0])


def rand_pause():
    while True:
        yield randint(0, 1)


def rand_burst_pause():
    while True:
        yield from [randint(0, 1)] * randint(1, 2 * DEPTH)


async def run_test(dut, idle_inserter=None, backpressure_inserter=None):
    tb = TB(dut)
    tb.set_idle_generator(idle_inserter)
    tb.set_backpressure_generator(backpressure_inserter)
    await tb.reset()

    frames = []
    for i in range(NR_FRAMES):
        beats = 1 if i == 0 else randint(1, MAX_BEATS)
        frame = AxiStreamFrame(randbytes(beats * BYTES))
        frames.append(frame)
        await tb.tx.send(frame)

    for i, frame in enumerate(frames):
        rx_frame = await with_timeout(tb.rx.recv(), TIMEOUT, "ns")
        assert rx_frame.tdata == frame.tdata, \
            f"frame {i}: got {rx_frame.tdata.hex()}, expected {frame.tdata.hex()}"

    await ClockCycles(dut.clk, 10)

    assert tb.tx.empty()
    assert tb.rx.empty()
    assert dut.m_axis_tvalid.value == 0
    assert tb.errors == 0


factory = TestFactory(run_test)
factory.add_option("idle_inserter",         [None, cycle_pause, rand_pause, rand_burst_pause])
factory.add_option("backpressure_inserter", [None, cycle_pause, rand_pause, rand_burst_pause])
factory.generate_tests()


@cocotb.test(timeout_time=TIMEOUT, timeout_unit="ns")
async def full(dut):
    tb = TB(dut)
    await tb.reset()

    tb.rx.pause = True

    data = [randbytes(BYTES) for _ in range(DEPTH + 4)]
    for d in data:
        await tb.tx.send(AxiStreamFrame(d))

    await ClockCycles(dut.clk, 3 * DEPTH)

    assert dut.s_axis_tready.value == 0, "FIFO must be full"
    assert dut.m_axis_tvalid.value == 1
    assert tb.s_cnt == DEPTH, f"{tb.s_cnt} beats accepted, FIFO depth is {DEPTH}"
    assert tb.m_cnt == 0

    tb.rx.pause = False

    for i, d in enumerate(data):
        rx_frame = await tb.rx.recv()
        assert rx_frame.tdata == d, f"beat {i}: got {rx_frame.tdata.hex()}, expected {d.hex()}"

    await ClockCycles(dut.clk, 2)

    assert dut.s_axis_tready.value == 1, "FIFO must be empty"
    assert dut.m_axis_tvalid.value == 0
    assert tb.errors == 0
