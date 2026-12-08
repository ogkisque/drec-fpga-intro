import itertools
import os
from random import randint

import cocotb
from cocotb.clock import Clock
from cocotb.regression import TestFactory
from cocotb.triggers import ClockCycles, RisingEdge, with_timeout
from cocotbext.axi import AxiStreamBus, AxiStreamFrame, AxiStreamSource, AxiStreamSink

WIDTH    = int(os.getenv("WIDTH", "16"))
SIZE     = int(os.getenv("SIZE", "4"))
BYTES    = WIDTH // 8
MASK     = (1 << WIDTH) - 1

MATRICES = 20
TIMEOUT  = 1000000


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

    # AXI-Stream: пока TVALID=1 и TREADY=0, передатчик (выход массива)
    # обязан держать TVALID, TDATA и TLAST неизменными
    async def check_hold(self):
        dut  = self.dut
        hold = False
        prev = None
        while True:
            await RisingEdge(dut.clk)
            if not dut.rst_n.value:
                hold = False
                continue

            cur = (int(dut.m_axis_tvalid.value),
                   int(dut.m_axis_tdata.value),
                   int(dut.m_axis_tlast.value))

            if hold and cur != prev:
                dut._log.error("m_axis changed while TVALID=1 TREADY=0: %s -> %s", prev, cur)
                self.errors += 1

            hold = bool(dut.m_axis_tvalid.value) and not bool(dut.m_axis_tready.value)
            prev = cur


def rand_matrix():
    return [[randint(0, MASK) for _ in range(SIZE)] for _ in range(SIZE)]


def matmul(a, b):
    return [[sum(a[r][k] * b[k][c] for k in range(SIZE)) & MASK
             for c in range(SIZE)] for r in range(SIZE)]


def pack_row(row):
    return b"".join(x.to_bytes(BYTES, "little") for x in row)


def unpack(data):
    words = [int.from_bytes(data[i:i + BYTES], "little") for i in range(0, len(data), BYTES)]
    return [words[r * SIZE:(r + 1) * SIZE] for r in range(len(words) // SIZE)]


# Входной пакет: SIZE тактов B (столбцы, начиная с последнего),
# затем SIZE тактов A (строки) - тот же порядок, что в 02/03
def pack_input(a, b):
    data = b""
    for t in range(SIZE):
        data += pack_row([b[i][SIZE - 1 - t] for i in range(SIZE)])
    for r in range(SIZE):
        data += pack_row(a[r])
    return AxiStreamFrame(data)


def cycle_pause():
    return itertools.cycle([1, 1, 1, 0])


def rand_pause():
    while True:
        yield randint(0, 1)


def rand_burst_pause():
    while True:
        yield from [randint(0, 1)] * randint(1, 4 * SIZE)


async def run_test(dut, idle_inserter=None, backpressure_inserter=None):
    tb = TB(dut)
    tb.set_idle_generator(idle_inserter)
    tb.set_backpressure_generator(backpressure_inserter)
    await tb.reset()

    expected = []
    for _ in range(MATRICES):
        a = rand_matrix()
        b = rand_matrix()
        expected.append(matmul(a, b))
        await tb.tx.send(pack_input(a, b))

    for m, exp in enumerate(expected):
        rx_frame = await with_timeout(tb.rx.recv(), TIMEOUT, "ns")
        c = unpack(rx_frame.tdata)
        assert c == exp, f"matrix {m}: got {c}, expected {exp}"

    await ClockCycles(dut.clk, 4 * SIZE)

    assert tb.tx.empty()
    assert tb.rx.empty()
    assert dut.m_axis_tvalid.value == 0
    assert tb.errors == 0


factory = TestFactory(run_test)
factory.add_option("idle_inserter",         [None, cycle_pause, rand_pause, rand_burst_pause])
factory.add_option("backpressure_inserter", [None, cycle_pause, rand_pause, rand_burst_pause])
factory.generate_tests()


@cocotb.test(timeout_time=TIMEOUT, timeout_unit="ns")
async def stall(dut):
    tb = TB(dut)
    await tb.reset()

    tb.rx.pause = True

    expected = []
    for _ in range(MATRICES):
        a = rand_matrix()
        b = rand_matrix()
        expected.append(matmul(a, b))
        await tb.tx.send(pack_input(a, b))

    await ClockCycles(dut.clk, 20 * SIZE)

    assert dut.s_axis_tready.value == 0, "array must stop accepting data"
    assert dut.m_axis_tvalid.value == 1

    tb.rx.pause = False

    for m, exp in enumerate(expected):
        rx_frame = await tb.rx.recv()
        c = unpack(rx_frame.tdata)
        assert c == exp, f"matrix {m}: got {c}, expected {exp}"

    assert tb.errors == 0
