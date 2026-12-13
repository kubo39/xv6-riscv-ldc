module kernel.vm;

import kernel.kalloc;
import kernel.memlayout;
import kernel.printk;
import kernel.proc : procMapstacks;
import kernel.riscv;
import kernel.string;
import kernel.trampoline;
import kernel.types;

//
// Workaround for ldc's BUG.
// SymOffExp doesn't check elemSize ==0, so crash on e->offset % elemSize.
//
extern __gshared extern(C) ubyte etext; // kernel.ld sets this to end of kernel code.

/*
 * the kernel's page table.
 */
__gshared PageTable* kernelPageTable;

struct PageTableEntry
{
    static make(PAddr paddr, ulong perm)
    {
        return PageTableEntry(PA2PTE(paddr) | perm | PTE_V);
    }

    bool valid() const
    {
        return (raw & PTE_V) != 0;
    }

private:
    ulong raw;
}
static assert(PageTableEntry.sizeof == 8);

struct PageTable
{
    PageTableEntry* walk(VAddr va, bool alloc)
    {
        PageTable* table = &this;
        if (va >= MAXVA)
            panic!"walk";

        foreach_reverse (level; 1 .. 3)
        {
            PageTableEntry* pte = &table.entries[PX(level, va)];
            if (pte.valid)
                table = cast(PageTable*) cast(ulong) PTE2PA(pte.raw);
            else
            {
                if (!alloc)
                    return null;
                table = cast(PageTable*) pageAllocator.alloc();
                if (table is null)
                    return null;
                memset(table, 0, PGSIZE);
                *pte = PageTableEntry.make(PAddr(cast(ulong) table), PTE_V);
            }
        }
        return &table.entries[PX(0, va)];
    }

private:
    @disable this(this);
    @disable ref PageTable opAssign(ref PageTable);

    PageTableEntry[512] entries;
}
static assert(PageTable.sizeof == PGSIZE);

// Make a direct-map page table for the kernel.
void init()
{
    auto kpgtbl = cast(PageTable*) pageAllocator.alloc();
    memset(kpgtbl, 0, PGSIZE);

    // uart registers
    kvmmap(kpgtbl, VAddr(UART0), PAddr(UART0), PGSIZE, PTE_R | PTE_W);

    // virtio mmio disk interface
    kvmmap(kpgtbl, VAddr(VIRTIO0), PAddr(VIRTIO0), PGSIZE, PTE_R | PTE_W);

    // PLIC
    kvmmap(kpgtbl, VAddr(PLIC), PAddr(PLIC), 0x4000000, PTE_R | PTE_W);

    // map kernel text executable and read-only.
    kvmmap(
        kpgtbl, VAddr(KERNBASE), PAddr(KERNBASE),
        cast(ulong) &etext - KERNBASE,
        PTE_R | PTE_X
    );

    // map kernel data and the physical RAM we'll make use of.
    kvmmap(
        kpgtbl, VAddr(cast(ulong) &etext), PAddr(cast(ulong) &etext),
        PHYSTOP - cast(ulong) &etext,
        PTE_R | PTE_W
    );

    // map the trampoline for trap entry/exit to
    // the highest virtual address in the kernel.
    kvmmap(kpgtbl, VAddr(TRAMPOLINE), PAddr(cast(ulong) &trampoline), PGSIZE, PTE_R | PTE_X);

    // allocate and map a kernel stack for each process.
    procMapstacks(kpgtbl);

    kernelPageTable = kpgtbl;
}

// Switch the current CPU's h/w page table register to
// the kernel's page table, and enable paging.
void initHart()
{
  // wait for any previous writes to the page table memory to finish.
  sfenceVma();

  writeCsr!"satp"(makeSatp(kernelPageTable));

  // flush stale entries from the TLB.
  sfenceVma();
}


// add a mapping to the kernel page table.
// only used when booting.
// does not flush TLB or enable paging.
void kvmmap(PageTable* kpgtbl, VAddr va, PAddr pa, ulong sz, int perm)
{
    if (!mapPages(kpgtbl, va, sz, pa, perm))
        panic!"kvmmap";
}

// Create PTEs for virtual addresses starting at va that refer to
// physical addresses starting at pa.
// va and size MUST be page-aligned.
// Returns 0 on success, -1 if walk() couldn't
// allocate a needed page-table page.
bool mapPages(PageTable* kpgtbl, VAddr va, ulong size, PAddr pa, int perm)
{
    if ((va % PGSIZE) != 0)
        panic!"mappages: va not aligned";
    if ((size % PGSIZE) != 0)
        panic!"mappages: sz not algined";
    if (size == 0)
        panic!"mappages: size == 0";

    VAddr a = va;
    VAddr last = va + size - PGSIZE;
    for (;;)
    {
        PageTableEntry* pte = kpgtbl.walk(a, true);
        if (pte is null)
            return false;
        if (pte.valid)
            panic!"mappages: remap";
        *pte = PageTableEntry.make(pa, perm | PTE_V);
        if (a == last)
            break;
        a += PGSIZE;
        pa += PGSIZE;
    }
    return true;
}

// create an empty user page table.
// returns 0 if out of memory.
PageTable* uvmCreate()
{
    auto pagetable = cast(PageTable*) pageAllocator.alloc();
    if (pagetable is null)
        return null;
    memset(pagetable, 0, PGSIZE);
    return pagetable;
}

// Remove npages of mappings starting from va. va must be
// page-aligned. It's OK if the mappings don't exist.
// Optionally free the physical memory.
void uvmUnmap(PageTable* pagetable, VAddr va, ulong npages, bool doFree)
{
    if ((va % PGSIZE) != 0)
        panic!"uvmunmap: not aligned";

    for (VAddr a = va; a < va + npages * PGSIZE; a += PGSIZE)
    {
        PageTableEntry* pte = pagetable.walk(a, false); // leaf page table entry allocated?
        if (pte is null)
            continue;
        if (!pte.valid) // has physical page been allocated?
            continue;
        if (doFree)
        {
            auto pa = PTE2PA(pte.raw);
            pageAllocator.free(cast(void*) cast(ulong) pa);
        }
        *pte = PageTableEntry.init;
    }
}

// Recursively free page-table pages.
// All leaf mappings must already have been removed.
void freeWalk(PageTable* pagetable)
{
    // there are 2^9 = 512 PTEs in a page table.
    for (int i = 0; i < 512; i++)
    {
        PageTableEntry pte = pagetable.entries[i];
        if (pte.valid && (pte.raw & (PTE_R | PTE_W | PTE_X)) == 0)
        {
            // this PTE points to a lower-level page table.
            auto child = PTE2PA(pte.raw);
            freeWalk(cast(PageTable*) cast(ulong) child);
            pagetable.entries[i] = PageTableEntry.init;
        }
        else if (pte.valid)
        {
            panic!"freewalk: leaf";
        }
    }
    pageAllocator.free(pagetable);
}

// Free user memory pages,
// then free page-table pages.
void uvmFree(PageTable* pagetable, ulong sz)
{
    if (sz > 0)
        uvmUnmap(pagetable, VAddr(0), PGROUNDUP(sz) / PGSIZE, true);
    freeWalk(pagetable);
}
