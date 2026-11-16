# SPDX-FileCopyrightText: © 2026 Barak Hoffer
# SPDX-License-Identifier: Apache-2.0
"""The byte-write gain-cell memory through the tile's pins: write every byte (setting the page
register as it goes), read them back, overwrite random bytes -- each write must leave the other
bytes of its row alone -- then leave the memory alone for two refresh intervals (only refresh keeps
the data then; the macro's behavioural model loses a row that is not rewritten in time) and read
every byte again."""

import random

import cocotb
from cocotb.clock import Clock
from cocotb.triggers import ClockCycles, FallingEdge, RisingEdge

ROWS = 16
BYTES = 7  # a row
BYTE_BITS = 3  # ui_in[BYTE_BITS-1:0]: the byte in the row; ui_in[5:BYTE_BITS]: the row's low bits
PAGE_BITS = 1  # the row's top bits: the page register
PAGE_LOW = 7  # a write to this ui_in[5:0] sets the page (no memory byte is there)
LOW = 6 - BYTE_BITS
INTERVAL_CYCLES = 2250  # the refresh interval at the 20 ns clock
ADDRESSES = [
    (row, byte) for row in range(ROWS) for byte in range(BYTES)
    if ((row & ((1 << LOW) - 1)) << BYTE_BITS | byte) != PAGE_LOW
]


def busy(dut) -> bool:
    return bool(int(dut.uo_out.value) & 1)


def page(dut) -> int:
    return (int(dut.uo_out.value) >> 2) & ((1 << PAGE_BITS) - 1)


async def request(dut, write: bool, low: int, data: int = 0) -> int | None:
    """One request: taken on an edge where busy is low; we, address and data held until busy is
    low again. Returns the read data (None for a write)."""
    await FallingEdge(dut.clk)
    while busy(dut):
        await FallingEdge(dut.clk)
    dut.ui_in.value = (1 << 7) | (int(write) << 6) | low
    dut.uio_in.value = data
    await RisingEdge(dut.clk)  # taken here
    await FallingEdge(dut.clk)
    dut.ui_in.value = (int(write) << 6) | low  # req low again, the rest held
    while busy(dut):
        await FallingEdge(dut.clk)
    value = None if write else int(dut.uio_out.value)
    dut.ui_in.value = 0
    return value


class Memory:
    def __init__(self, dut):
        self.dut, self.page = dut, None

    async def select(self, row: int) -> int:
        """Set the page for ``row`` if it is not set; returns the address's low six bits' row part."""
        want = row >> LOW
        if want != self.page:
            await request(self.dut, True, PAGE_LOW, want)
            assert page(self.dut) == want, f"page {page(self.dut)}, wanted {want}"
            self.page = want
        return (row & ((1 << LOW) - 1)) << BYTE_BITS

    async def write(self, row: int, byte: int, data: int) -> None:
        await request(self.dut, True, await self.select(row) | byte, data)

    async def read(self, row: int, byte: int) -> int:
        return await request(self.dut, False, await self.select(row) | byte)


@cocotb.test()
async def test_byte_writes_and_refresh(dut):
    clock = Clock(dut.clk, 20, unit="ns")
    cocotb.start_soon(clock.start())
    dut.ena.value = 1
    dut.ui_in.value = 0
    dut.uio_in.value = 0
    dut.rst_n.value = 0
    await ClockCycles(dut.clk, 10)
    dut.rst_n.value = 1
    await ClockCycles(dut.clk, 5)
    assert page(dut) == 0

    memory = Memory(dut)
    rng = random.Random(1)
    golden = {}
    for row, byte in ADDRESSES:
        golden[row, byte] = rng.randrange(256)
        await memory.write(row, byte, golden[row, byte])
    for row, byte in ADDRESSES:
        assert await memory.read(row, byte) == golden[row, byte], f"row {row} byte {byte}"
    assert int(dut.uio_oe.value) == 0xFF  # the chip drives the bus while we is low

    dut._log.info("byte writes: each must leave its row's other bytes alone")
    for _ in range(3 * len(ADDRESSES)):
        row, byte = rng.choice(ADDRESSES)
        golden[row, byte] = rng.randrange(256)
        await memory.write(row, byte, golden[row, byte])
        for other in range(BYTES):
            if (row, other) in golden:
                assert await memory.read(row, other) == golden[row, other], f"row {row} byte {other} after byte {byte}"

    dut._log.info("idle for two refresh intervals")
    await ClockCycles(dut.clk, 2 * INTERVAL_CYCLES)
    for row, byte in ADDRESSES:
        assert await memory.read(row, byte) == golden[row, byte], f"row {row} byte {byte} after refresh only"
