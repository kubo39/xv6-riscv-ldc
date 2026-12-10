module kernel.riscv;

import ldc.llvmasm : __asm;

import kernel.types;

pragma(inline, true)
ulong readCsr(string reg)()
{
    return __asm!ulong("csrr $0, " ~ reg, "=r");
}

pragma(inline, true)
void writeCsr(string reg)(ulong x)
{
    __asm("csrw " ~ reg ~ ", $0", "r", x);
}

// Machine Status Register, mstatus

enum MSTATUS_MPP_MASK = 3L << 11; // previous mode.
enum MSTATUS_MPP_S    = 1L << 11;

// Supervisor Status Register, sstatus

enum SSTATUS_SPP = 1L << 8; // Previous mode, 1=Supervisor, 0=User

// Supervisor Interrupt Enable

enum SIE_SEIE = 1L << 9; // external
enum SIE_STIE = 1L << 5; // timer

// Machine Environment Configuration Register

enum MENVCFG_STCE = 1L << 63;
enum MENVCFG_ADUE = 1L << 61;

// use riscv's sv39 page table scheme.
enum SATP_SV39 = 8L << 60;

pragma(inline, true)
ulong makeSatp(void* pagetable)
{
    return SATP_SV39 | (cast(ulong) pagetable >> 12);
}

// read and write tp, the thread pointer, which xv6 uses to hold
// this core's hartid (core number), the index into cpus[].

pragma(inline, true)
ulong readTp()
{
    return __asm!ulong("mv $0, tp", "=r");
}

pragma(inline, true)
void writeTp(ulong x)
{
    __asm("mv tp, $0", "r", x);
}

// flush the TLB.
pragma(inline, true)
void sfenceVma()
{
  // the zero, zero means flush all TLB entries.
  __asm("sfence.vma zero, zero", "~{memory}");
}


alias PageTable = ulong*; // 512 PTEs

enum PGSIZE  = 4096; // bytes per page
enum PGSHIFT = 12;   // bits of offset within a page

pragma(inline, true)
ulong PGROUNDUP(ulong sz)
{
    return (sz + PGSIZE - 1) & ~(PGSIZE - 1);
}

enum PTE_V = 1L << 0; // valid
enum PTE_R = 1L << 1;
enum PTE_W = 1L << 2;
enum PTE_X = 1L << 3;
enum PTE_U = 1L << 4; // user can access

// shift a physical address to the right place for a PTE.
pragma(inline, true)
ulong PA2PTE(PAddr pa)
{
    return (pa >> 12) << 10;
}

pragma(inline, true)
PAddr PTE2PA(ulong pte)
{
    return PAddr((pte >> 10) << 12);
}

// extract the three 9-bit page table indices from a virtual address.
enum PXMASK = 0x1FF; // 9 bits

pragma(inline, true)
ulong PXSHIFT(int level)
{
    return PGSHIFT + (9 * level);
}

pragma(inline, true)
ulong PX(int level, VAddr va)
{
    return (va >> cast(int) PXSHIFT(level)) & PXMASK;
}

// one beyond the highest possible virtual address.
// MAXVA is actually one bit less than the max allowed by
// Sv39, to avoid having to sign-extend virtual addresses
// that have the high bit set.
enum ulong MAXVA = 1L << (9 + 9 + 9 + 12 - 1);
