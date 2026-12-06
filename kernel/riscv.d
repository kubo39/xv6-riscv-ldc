module kernel.riscv;

import ldc.llvmasm : __asm;


ulong readCsr(string reg)()
{
    return __asm!ulong("csrr $0, " ~ reg, "=r");
}

void writeCsr(string reg)(ulong x)
{
    __asm("csrw " ~ reg ~ ", $0", "r", x);
}

// Machine Status Register, mstatus

enum MSTATUS_MPP_MASK = 3L << 11; // previous mode.
enum MSTATUS_MPP_S    = 1L << 11;

// Supervisor Interrupt Enable

enum SIE_SEIE = 1L << 9; // external
enum SIE_STIE = 1L << 5; // timer

// Machine Environment Configuration Register

enum MENVCFG_ADUE = 1L << 61;

// read and write tp, the thread pointer, which xv6 uses to hold
// this core's hartid (core number), the index into cpus[].

ulong readTp()
{
    return __asm!ulong("mv $0, tp", "=r");
}

void writeTp(ulong x)
{
    __asm("mv tp, $0", "r", x);
}

enum PGSIZE = 4096; // bytes per page

ulong PGROUNDUP(ulong sz)
{
    return (sz + PGSIZE - 1) & ~(PGSIZE - 1);
}
