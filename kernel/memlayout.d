// Physical memory layout

// qemu -machine virt is set up like this,
// based on qemu's hw/riscv/virt.c:
//
// 00001000 -- boot ROM, provided by qemu
// 02000000 -- CLINT
// 0C000000 -- PLIC
// 10000000 -- uart0
// 10001000 -- virtio disk
// 80000000 -- qemu's boot ROM loads the kernel here,
//             then jumps here.
// unused RAM after 80000000.

// the kernel uses physical memory thus:
// 80000000 -- entry.S, then kernel text and data
// end -- start of kernel page allocation area
// PHYSTOP -- end RAM used by the kernel
module kernel.memlayout;

import kernel.riscv;

// qemu puts UART registers here in physical memory.
enum ulong UART0 = 0x10000000L;
enum ulong UART0_IRQ = 10;

// virtio mmio interface
enum ulong VIRTIO0 = 0x10001000;
enum ulong VIRTIO0_IRQ = 1;

// qemu puts platform-level interrupt controller (PLIC) here.
enum ulong PLIC = 0x0c000000L;

pragma(inline, true)
ulong PLIC_SENABLE(ulong hart)
{
    return PLIC + 0x2080 + hart * 0x100;
}

pragma(inline, true)
ulong PLIC_SPRIORITY(ulong hart)
{
    return PLIC + 0x201000 + hart * 0x2000;
}

// the kernel expects there to be RAM
// for use by the kernel and user pages
// from physical address 0x80000000 to PHYSTOP.
enum ulong KERNBASE = 0x80000000L;
enum ulong PHYSTOP  = KERNBASE + 128 * 1024 * 1024;

// map the trampoline page to the highest address,
// in both user and kernel space.
enum ulong TRAMPOLINE = MAXVA - PGSIZE;

// map kernel stacks beneath the trampoline,
// each surrounded by invalid guard pages.
ulong KSTACK(ulong p)
{
    return TRAMPOLINE - (p + 1) * 2 * PGSIZE;
}

// User memory layout.
// Address zero first:
//   text
//   original data and bss
//   fixed-size stack
//   expandable heap
//   ...
//   TRAPFRAME (p->trapframe, used by the trampoline)
//   TRAMPOLINE (the same page as in the kernel)
enum ulong TRAPFRAME = TRAMPOLINE - PGSIZE;
