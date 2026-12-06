module kernel.kmain;

import core.atomic;

import ldc.llvmasm : __asm;

import kernel.riscv;

shared bool started = false;

extern(C) void kmain()
{
    if (readTp() == 0)
    {
        started.atomicStore!(MemoryOrder.rel)(true);
    }
    else
    {
        while (!started.atomicLoad!(MemoryOrder.acq)) {}
    }
    while (true)
    {
        __asm("wfi", "");
    }
}
