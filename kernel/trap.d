module kernel.trap;

import kernel.kernelvec;
import kernel.printk;
import kernel.riscv;
import kernel.spinlock;

__gshared SpinLock ticksLock = SpinLock("time");

// set up to take exceptions and traps while in the kernel.
void initHart()
{
    writeCsr!"stvec"(cast(ulong) &kernelVec);
}

// interrupts and exceptions from kernel code go here via kernelvec,
// on whatever the current kernel stack is.
extern (C) void kernelTrap()
{
    const sepc = readCsr!"sepc";
    const sstatus = readCsr!"sstatus";
    const scause = readCsr!"scause";

    if ((sstatus & SSTATUS_SPP) == 0)
        panic!"kerneltrap: not from supervisor mode";
}
