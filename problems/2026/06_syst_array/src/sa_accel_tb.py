import logging
import os
from random import getrandbits, randint, randrange

import cocotb
from cocotb.clock import Clock
from cocotb.regression import TestFactory
from cocotb.triggers import ClockCycles, RisingEdge
from cocotbext.axi import AxiBus, AxiLiteBus, AxiLiteMaster, AxiRam, AxiResp

WIDTH      = int(os.getenv("WIDTH", "16"))
SIZE       = int(os.getenv("SIZE", "4"))
BYTES      = WIDTH // 8
MASK       = (1 << WIDTH) - 1
MAT_BYTES  = SIZE * SIZE * BYTES

REG_CTRL   = 0x00
REG_STATUS = 0x04
REG_B_ADDR = 0x08
REG_A_ADDR = 0x0C
REG_C_ADDR = 0x10
REG_NUM    = 0x14
REG_INFO   = 0x18

CTRL_B, CTRL_AC = 1, 2
ST_BUSY, ST_B_DONE, ST_AC_DONE = 1, 2, 4

B_BASE, A_BASE, C_BASE, REGION = 0x0000, 0x2000, 0x8000, 0x2000

TIMEOUT    = 2000000
POLLS      = 10000


class TB:
    def __init__(self, dut):
        self.dut = dut
        logging.getLogger("cocotb.sa_accel.s_axil").setLevel(logging.WARNING)
        logging.getLogger("cocotb.sa_accel.m_axi").setLevel(logging.WARNING)

        self.axil = AxiLiteMaster(AxiLiteBus.from_prefix(dut, "s_axil"), dut.clk, dut.rst_n,
                                  reset_active_level=False)
        self.ram  = AxiRam(AxiBus.from_prefix(dut, "m_axi"), dut.clk, dut.rst_n,
                           reset_active_level=False, size=2**16)
        self.ar, self.aw = [], []
        cocotb.start_soon(Clock(dut.clk, 2, units="ns").start())
        cocotb.start_soon(self.monitor())

    def set_pause(self, axil=None, axi=None):
        for gen, port in [(axil, self.axil), (axi, self.ram)]:
            if gen:
                for ch in [port.write_if.aw_channel, port.write_if.w_channel,
                           port.write_if.b_channel, port.read_if.ar_channel,
                           port.read_if.r_channel]:
                    ch.set_pause_generator(gen())

    async def reset(self):
        self.dut.rst_n.setimmediatevalue(0)
        await ClockCycles(self.dut.clk, 4)
        self.dut.rst_n.value = 1
        await ClockCycles(self.dut.clk, 2)

    async def wr(self, addr, value, resp=AxiResp.OKAY):
        assert (await self.axil.write(addr, value.to_bytes(4, "little"))).resp == resp

    async def rd(self, addr, resp=AxiResp.OKAY):
        r = await self.axil.read(addr, 4)
        assert r.resp == resp
        return int.from_bytes(r.data, "little")

    async def wait_status(self, mask):
        for _ in range(POLLS):
            status = await self.rd(REG_STATUS)
            if status & mask and not status & ST_BUSY:
                return status
        raise AssertionError(f"timeout waiting for status {mask:#x}")

    async def monitor(self):
        dut = self.dut
        while True:
            await RisingEdge(dut.clk)
            if dut.m_axi_arvalid.value and dut.m_axi_arready.value:
                self.ar.append(int(dut.m_axi_araddr.value))
            if dut.m_axi_awvalid.value and dut.m_axi_awready.value:
                self.aw.append(int(dut.m_axi_awaddr.value))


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


def rand_pause():
    while True:
        yield randint(0, 1)


def rand_burst_pause():
    while True:
        yield from [randint(0, 1)] * randint(1, 4 * SIZE)


async def run_test(dut, axil_pause=None, axi_pause=None):
    tb = TB(dut)
    tb.set_pause(axil_pause, axi_pause)
    await tb.reset()

    for _ in range(3):
        num = randint(1, 8)
        b   = rand_matrix()
        a   = [rand_matrix() for _ in range(num)]
        b_addr, a_addr, c_addr = (base + randrange(0, REGION - num * MAT_BYTES, MAT_BYTES)
                                  for base in [B_BASE, A_BASE, C_BASE])

        tb.ram.write(b_addr, pack(b))
        tb.ram.write(a_addr, b"".join(pack(m) for m in a))

        await tb.wr(REG_B_ADDR, b_addr)
        await tb.wr(REG_CTRL, CTRL_B)
        await tb.wait_status(ST_B_DONE)

        for reg, val in [(REG_A_ADDR, a_addr), (REG_C_ADDR, c_addr), (REG_NUM, num), (REG_CTRL, CTRL_AC)]:
            await tb.wr(reg, val)
        await tb.wait_status(ST_AC_DONE)

        for k, m in enumerate(a):
            c = unpack(tb.ram.read(c_addr + k * MAT_BYTES, MAT_BYTES))
            assert c == matmul(m, b), f"matrix {k}"


factory = TestFactory(run_test)
factory.add_option("axil_pause", [None, rand_pause, rand_burst_pause])
factory.add_option("axi_pause",  [None, rand_pause, rand_burst_pause])
factory.generate_tests()


@cocotb.test(timeout_time=TIMEOUT, timeout_unit="ns")
async def regs(dut):
    tb = TB(dut)
    tb.set_pause(axil=rand_pause)
    await tb.reset()

    assert await tb.rd(REG_STATUS) == 0
    assert await tb.rd(REG_INFO) == (SIZE << 16) | WIDTH

    vals = {r: getrandbits(32) for r in [REG_B_ADDR, REG_A_ADDR, REG_C_ADDR, REG_NUM]}
    for addr, val in vals.items():
        await tb.wr(addr, val)
    for addr, val in vals.items():
        assert await tb.rd(addr) == (val & 0xFFFF if addr == REG_NUM else val)

    await tb.wr(REG_A_ADDR, 0x11223344)
    await tb.axil.write(REG_A_ADDR + 1, b"\xAB")
    for addr in [REG_STATUS, REG_INFO, 0x1C]:
        await tb.wr(addr, 0, AxiResp.SLVERR)
    await tb.rd(0x1C, AxiResp.SLVERR)

    assert await tb.rd(REG_A_ADDR) == 0x1122AB44 and tb.ar == [] and tb.aw == []
