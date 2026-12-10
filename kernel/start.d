import ldc.llvmasm : __asm;

import kernel.param;
import kernel.riscv;

extern(C) void kmain();

// entry.d needs one stack per CPU.
extern(C) __gshared align(16) ubyte[4096 * NCPU] stack0;

// entry.d jumps here in machine mode on stack0.
extern(C) void start()
{
    // set M Previous Privilege mode to Supervisor, for mret.
    auto x = readCsr!"mstatus";
    x &= ~MSTATUS_MPP_MASK;
    x |= MSTATUS_MPP_S;
    writeCsr!"mstatus"(x);

    // set M Exception Program Counter to kmain, for mret.
    // requires --code-model=medium.
    writeCsr!"mepc"(cast(ulong) &kmain);

    // disable paging for now.
    writeCsr!"satp"(0);

    // delegate all interrupts and exceptions to supervisor mode.
    writeCsr!"medeleg"(0xffff);
    writeCsr!"mideleg"(0xffff);
    writeCsr!"sie"(readCsr!"sie" | SIE_SEIE | SIE_STIE);

    // configure Physical Memory Protection to give supervisor mode
    // access to all of physical memory.
    writeCsr!"pmpaddr0"(0x3fffffffffffffUL);
    writeCsr!"pmpcfg0"(0xf);

    // enable hardware updates of page table A and D bits
    writeCsr!"menvcfg"(readCsr!"menvcfg" | MENVCFG_ADUE);

    // ask for clock interrupts.
    timerInit();

    // keep each CPU's hartid in its tp register, for cpuid().
    const id = readCsr!"mhartid";
    writeTp(id);

    // switch to supervisor mode and jump to kmain().
    __asm("mret", "");
}

// ask each hart to generate timer interrupts.
void timerInit()
{
    // enable the sstc extension (i.e. stimecmp).
    writeCsr!"menvcfg"(readCsr!"menvcfg" | MENVCFG_STCE);

    // allow supervisor to use stimecmp and time.
    writeCsr!"mcounteren"(readCsr!"mcounteren" | 2);

    // ask for the very first timer interrupt.
    writeCsr!"stimecmp"(readCsr!"time" + 1_000_000);
}
