import logging
import os
from random import randint, randrange

import cocotb
from cocotb.clock import Clock
from cocotb.regression import TestFactory
from cocotb.triggers import ClockCycles, RisingEdge
from cocotbext.axi import AxiBus, AxiRam

WIDTH     = int(os.getenv("WIDTH", "16"))
SIZE      = int(os.getenv("SIZE", "4"))
BYTES     = WIDTH // 8
MASK      = (1 << WIDTH) - 1
MAT_BYTES = SIZE * SIZE * BYTES
AXSIZE    = (SIZE * BYTES).bit_length() - 1

B_BASE    = 0x0000
A_BASE    = 0x2000
C_BASE    = 0x8000
REGION    = 0x2000

TIMEOUT   = 1000000
WAIT      = 100000


class TB:
    def __init__(self, dut):
        self.dut = dut
        logging.getLogger("cocotb.sa_axi.m_axi").setLevel(logging.WARNING)
        self.ram = AxiRam(AxiBus.from_prefix(dut, "m_axi"), dut.clk, dut.rst_n,
                          reset_active_level=False, size=2**16)

        self.errors, self.ar, self.aw = 0, [], []
        cocotb.start_soon(Clock(dut.clk, 2, units="ns").start())
        cocotb.start_soon(self.monitor())

    def set_pause(self, read=None, write=None):
        if read:
            for ch in [self.ram.read_if.ar_channel, self.ram.read_if.r_channel]:
                ch.set_pause_generator(read())
        if write:
            for ch in [self.ram.write_if.aw_channel, self.ram.write_if.w_channel,
                       self.ram.write_if.b_channel]:
                ch.set_pause_generator(write())

    async def reset(self):
        dut = self.dut
        for sig in [dut.i_b_start, dut.i_ac_start, dut.i_num, dut.rst_n]:
            sig.setimmediatevalue(0)
        await ClockCycles(dut.clk, 4)
        dut.rst_n.value = 1
        await ClockCycles(dut.clk, 2)

    async def start(self, sig, done):
        sig.value = 1
        await RisingEdge(self.dut.clk)
        sig.value = 0
        await ClockCycles(self.dut.clk, 2)
        await self.wait_high(done)
        assert self.dut.o_busy.value == 0

    async def wait_high(self, sig):
        for _ in range(WAIT):
            if sig.value:
                return
            await RisingEdge(self.dut.clk)
        raise AssertionError(f"timeout waiting for {sig._name}")

    async def monitor(self):
        dut  = self.dut
        prev = {}
        beat = 0
        while True:
            await RisingEdge(dut.clk)
            for ch, log in [("ar", self.ar), ("aw", self.aw), ("w", None)]:
                p     = f"m_axi_{ch}"
                names = ["data", "last"] if ch == "w" else ["addr", "len", "size", "burst"]
                cur   = tuple(int(getattr(dut, p + n).value) for n in names)
                valid = bool(getattr(dut, p + "valid").value)
                ready = bool(getattr(dut, p + "ready").value)

                if prev.get(ch) and prev[ch] != (valid, cur):
                    dut._log.error("%s changed while VALID=1 READY=0", p)
                    self.errors += 1
                prev[ch] = (valid, cur) if valid and not ready else None

                if not (valid and ready):
                    continue
                if ch == "w":
                    self.errors += cur[1] != (beat == SIZE - 1)
                    beat = 0 if cur[1] else beat + 1
                else:
                    if cur[1:] != (SIZE - 1, AXSIZE, 1) or cur[0] % MAT_BYTES:
                        dut._log.error("%s bad burst %s", p, cur)
                        self.errors += 1
                    log.append(cur[0])


def rand_matrix():
    return [[randint(0, MASK) for _ in range(SIZE)] for _ in range(SIZE)]


def matmul(a, b):
    return [[sum(a[r][k] * b[k][c] for k in range(SIZE)) & MASK
             for c in range(SIZE)] for r in range(SIZE)]


def pack(m):
    return b"".join(x.to_bytes(BYTES, "little") for row in m for x in row)


def unpack(data):
    w = [int.from_bytes(data[i:i + BYTES], "little") for i in range(0, len(data), BYTES)]
    return [w[r * SIZE:(r + 1) * SIZE] for r in range(SIZE)]


def rand_addr(base, num):
    return base + randrange(MAT_BYTES, REGION - (num + 1) * MAT_BYTES, MAT_BYTES)


def rand_pause():
    while True:
        yield randint(0, 1)


def rand_burst_pause():
    while True:
        yield from [randint(0, 1)] * randint(1, 4 * SIZE)


async def matmul_round(tb, num):
    dut = tb.dut
    b   = rand_matrix()
    a   = [rand_matrix() for _ in range(num)]
    b_addr, a_addr, c_addr = rand_addr(B_BASE, 1), rand_addr(A_BASE, num), rand_addr(C_BASE, num)

    tb.ram.write(b_addr, pack(b))
    tb.ram.write(a_addr, b"".join(pack(m) for m in a))
    ar, aw = len(tb.ar), len(tb.aw)

    dut.i_b_addr.value = b_addr
    await tb.start(dut.i_b_start, dut.o_b_done)

    dut.i_a_addr.value, dut.i_c_addr.value, dut.i_num.value = a_addr, c_addr, num
    await tb.start(dut.i_ac_start, dut.o_ac_done)

    for k, m in enumerate(a):
        c = unpack(tb.ram.read(c_addr + k * MAT_BYTES, MAT_BYTES))
        assert c == matmul(m, b), f"matrix {k}"

    assert tb.ar[ar:] == [b_addr] + [a_addr + k * MAT_BYTES for k in range(num)]
    assert tb.aw[aw:] == [c_addr + k * MAT_BYTES for k in range(num)]


async def run_test(dut, read_pause=None, write_pause=None):
    tb = TB(dut)
    tb.set_pause(read_pause, write_pause)
    await tb.reset()

    for _ in range(4):
        await matmul_round(tb, randint(1, 8))

    assert tb.errors == 0


factory = TestFactory(run_test)
factory.add_option("read_pause",  [None, rand_pause, rand_burst_pause])
factory.add_option("write_pause", [None, rand_pause, rand_burst_pause])
factory.generate_tests()


@cocotb.test(timeout_time=TIMEOUT, timeout_unit="ns")
async def long_stream(dut):
    tb = TB(dut)
    tb.set_pause(rand_pause, rand_burst_pause)
    await tb.reset()

    await matmul_round(tb, 64)

    assert tb.errors == 0


@cocotb.test(timeout_time=TIMEOUT, timeout_unit="ns")
async def ignore_start(dut):
    tb = TB(dut)
    tb.set_pause(rand_burst_pause)
    await tb.reset()

    dut.i_b_addr.value, dut.i_b_start.value = B_BASE, 1
    await RisingEdge(dut.clk)
    dut.i_b_start.value, dut.i_num.value, dut.i_ac_start.value = 0, 1, 1
    await RisingEdge(dut.clk)
    dut.i_b_addr.value, dut.i_b_start.value, dut.i_ac_start.value = B_BASE + MAT_BYTES, 1, 0
    await RisingEdge(dut.clk)
    dut.i_b_start.value = 0

    await tb.wait_high(dut.o_b_done)
    await ClockCycles(dut.clk, 20)

    assert tb.ar == [B_BASE] and tb.aw == []
    assert dut.o_ac_done.value == 0 and dut.o_busy.value == 0
    assert tb.errors == 0
