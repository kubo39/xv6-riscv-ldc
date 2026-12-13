module kernel.kmain;

import core.atomic;

import ldc.llvmasm : __asm;

import kernel.console;
import kernel.kalloc;
import kernel.plic;
import kernel.printk;
import kernel.proc;
import kernel.riscv;
import kernel.trap;
import kernel.vm;

shared bool started = false;

extern(C) void kmain()
{
    if (readTp() == 0)
    {
        kernel.console.init();
        kernel.printk.printk!("\n");
        kernel.printk.printk!("xv6 kernel is booting\n");
        kernel.printk.printk!("\n");
        kernel.kalloc.init();   // physical page allocator
        kernel.vm.init();       // create kernel page table
        kernel.vm.initHart();   // turn on paging
        kernel.proc.init();     // process table
        kernel.trap.initHart(); // install kernel trap vector
        kernel.plic.init();     // set up interrupt controller
        kernel.plic.initHart(); // ask PLIC for device interrupts
        kernel.proc.userInit(); // first user process

        started.atomicStore!(MemoryOrder.rel)(true);
    }
    else
    {
        while (!started.atomicLoad!(MemoryOrder.acq)) {}
        kernel.printk.printk!"hart %d starting\n"(readTp());
        kernel.vm.initHart();   // turn on paging
        kernel.trap.initHart(); // install kernel trap vector
        kernel.plic.initHart(); // ask PLIC for device interrupts
    }
    while (true)
    {
        __asm("wfi", "");
    }
}
