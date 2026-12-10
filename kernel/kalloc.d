// Physical memory allocator, for user processes,
// kernel stacks, page-table pages.
// Allocates whole 4096-byte pages.
module kernel.kalloc;

import kernel.memlayout;
import kernel.printk : panic;
import kernel.riscv;
import kernel.spinlock;
import kernel.string : memset;

extern __gshared extern(C) ubyte[0] end; // first address after kernel.
                                         // defined by kernel.ld.

__gshared SpinLock kmemLock = SpinLock("kmem");
__gshared PageAllocator pageAllocator;

struct FreePage
{
    FreePage* next;
}

void init()
{
    freerange(end.ptr, cast(void*) PHYSTOP);
}

void freerange(void* paStart, void* paEnd)
{
    auto p = cast(ubyte*) PGROUNDUP(cast(ulong) paStart);
    for (; p + PGSIZE <= cast(ubyte*) paEnd; p += PGSIZE)
    {
        pageAllocator.free(p);
    }
}

struct PageAllocator
{
    // Allocate one 4096-byte page of physical memory.
    // Returns a pointer that the kernel can use.
    // Returns null if the memory cannot be allocated.
    void* alloc()
    {
        FreePage* p;
        {
            kmemLock.acquire();
            scope(exit) kmemLock.release();
            p = head;
            if (p is null)
                return null;
            head = p.next;
        }
        memset(p, 5 , PGSIZE); // fill with junk
        return p;
    }

    // Free the page of physical memory pointed at by pa,
    // which normally should have been returned by a
    // call to pageAllocator.alloc().
    // (The exception is when initializing the allocator
    // ; see kinit above.)
    void free(void* pa)
    {
        const addr = cast(ulong) pa;
        if (addr % PGSIZE != 0 || cast(ubyte*) pa < end.ptr || addr >= PHYSTOP)
        {
            panic!"kfree";
        }

        // Fill with junk to catch dangling refs.
        memset(pa, 1, PGSIZE);

        auto page = cast(FreePage*) pa;
        kmemLock.acquire();
        scope(exit) kmemLock.release();
        page.next = head;
        head = page;
    }

private:
    @disable this(this);
    @disable ref PageAllocator opAssign(ref PageAllocator);

    FreePage* head;
}
