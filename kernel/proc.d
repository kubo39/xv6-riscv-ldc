module kernel.proc;

import core.atomic : atomicFetchAdd;

import kernel.kalloc;
import kernel.memlayout;
import kernel.param;
import kernel.printk;
import kernel.riscv;
import kernel.spinlock;
import kernel.string;
import kernel.trampoline;
import kernel.types;
import kernel.vm : PageTable, kvmmap, mapPages, uvmCreate, uvmFree, uvmUnmap;

__gshared Proc[NPROCS] procs;

__gshared Proc* initProc;

shared int nextpid = 1;

// helps ensure that wakeups of wait()ing
// parents are not lost. helps obey the
// memory model when using p->parent.
// must be acquired before any p->lock.
__gshared SpinLock waitLock = SpinLock("wait_lock");

// Saved registers for kernel context switches.
struct Context
{
    ulong ra;
    ulong sp;

    // callee-saved
    ulong s0;
    ulong s1;
    ulong s2;
    ulong s3;
    ulong s4;
    ulong s5;
    ulong s6;
    ulong s7;
    ulong s8;
    ulong s9;
    ulong s10;
    ulong s11;
}

// per-process data for the trap handling code in trampoline.S.
// sits in a page by itself just under the trampoline page in the
// user page table. not specially mapped in the kernel page table.
// uservec in trampoline.S saves user registers in the trapframe,
// then initializes registers from the trapframe's
// kernel_sp, kernel_hartid, kernel_satp, and jumps to kernel_trap.
// prepare_return() and userret in trampoline.S set up
// the trapframe's kernel_*, restore user registers from the
// trapframe, switch to the user page table, and enter user space.
struct Trapframe {
    /*   0 */ ulong kernel_satp;   // kernel page table
    /*   8 */ ulong kernel_sp;     // top of process's kernel stack
    /*  16 */ ulong kernel_trap;   // usertrap()
    /*  24 */ ulong epc;           // saved user program counter
    /*  32 */ ulong kernel_hartid; // saved kernel tp
    /*  40 */ ulong ra;
    /*  48 */ ulong sp;
    /*  56 */ ulong gp;
    /*  64 */ ulong tp;
    /*  72 */ ulong t0;
    /*  80 */ ulong t1;
    /*  88 */ ulong t2;
    /*  96 */ ulong s0;
    /* 104 */ ulong s1;
    /* 112 */ ulong a0;
    /* 120 */ ulong a1;
    /* 128 */ ulong a2;
    /* 136 */ ulong a3;
    /* 144 */ ulong a4;
    /* 152 */ ulong a5;
    /* 160 */ ulong a6;
    /* 168 */ ulong a7;
    /* 176 */ ulong s2;
    /* 184 */ ulong s3;
    /* 192 */ ulong s4;
    /* 200 */ ulong s5;
    /* 208 */ ulong s6;
    /* 216 */ ulong s7;
    /* 224 */ ulong s8;
    /* 232 */ ulong s9;
    /* 240 */ ulong s10;
    /* 248 */ ulong s11;
    /* 256 */ ulong t3;
    /* 264 */ ulong t4;
    /* 272 */ ulong t5;
    /* 280 */ ulong t6;
};

// Per-process state
struct Proc
{
    SpinLock lock = SpinLock("proc");

    enum State
    {
        UNUSED,
        USED,
        SLEEPING,
        RUNNABLE,
        RUNNING,
        ZOMBIE
    }

    // p->lock must be held when using these:
    Proc.State state; // Process state
    void* chan;       // If non-zero, sleeping on chan
    int killed;       // If non-zero, have been killed
    int xstate;       // Exit status to be returned to parent's wait
    int pid;          // Process ID

    // wait_lock must be held when using this:
    Proc* parent; // Parent process

    // these are private to the process, so p->lock need not be held.
    VAddr kstack;         // Virtual address of kernel stack
    ulong sz;             // Size of process memory (bytes)
    PageTable* pagetable; // User page table
    Trapframe* trapframe; // data page for trampoline.S
    Context context;      // swtch() here to run process
    char[16] name;        // Process name (debugging)
}

// Allocate a page for each process's kernel stack.
// Map it high in memory, followed by an invalid
// guard page.
void procMapstacks(PageTable* kpgtbl)
{
    Proc* p;

    for (p = procs.ptr; p < &procs[NPROCS - 1] + 1; p++)
    {
        void* pa = pageAllocator.alloc();
        if (pa is null)
            panic!"kalloc";
        ulong va = KSTACK(cast(int) (p - procs.ptr));
        kvmmap(kpgtbl, VAddr(va), PAddr(cast(ulong) pa), PGSIZE, PTE_R | PTE_W);
    }
}

// initialize th proc table.
void init()
{
    foreach (ref proc; procs)
    {
        proc.state = Proc.State.UNUSED;
        proc.kstack = VAddr(KSTACK(&proc - procs.ptr));
    }
}

int allocpid()
{
    return nextpid.atomicFetchAdd(1);
}

// Look in the process table for an UNUSED proc.
// If found, initialize state required to run in the kernel,
// and return with p->lock held.
// If there are no free procs, or a memory allocation fails, return 0.
Proc* allocproc()
{
    Proc* p;

    for (p = procs.ptr; p < &procs[NPROCS - 1] + 1; p++)
    {
        p.lock.acquire();
        if (p.state == Proc.State.UNUSED)
        {
            goto found;
        }
        else
        {
            p.lock.release();
        }
    }
    return null;

found:
    p.pid = allocpid();
    p.state = Proc.State.USED;

    // Allocate a trapframe page.
    if ((p.trapframe = cast(Trapframe*) pageAllocator.alloc()) is null)
    {
        freeproc(p);
        p.lock.release();
        return null;
    }

    // An empty user page table.
    p.pagetable = procPagetable(p);
    if (p.pagetable is null)
    {
        freeproc(p);
        p.lock.release();
        return null;
    }

    // Set up new context to start executing at forkret,
    // which returns to user space.
    memset(&p.context, 0, p.context.sizeof);
    p.context.ra = cast(ulong) &forkret;
    p.context.sp = cast(ulong) p.kstack + PGSIZE;

    return p;
}

// free a proc structure and the data hanging from it,
// including user pages.
// p->lock must be held.
void freeproc(Proc* p)
{
    if (p.trapframe !is null)
        pageAllocator.free(p.trapframe);
    p.trapframe = null;
    if (p.pagetable !is null)
        procFreePagetable(p.pagetable, p.sz);
    p.pagetable = null;
    p.sz = 0;
    p.pid = 0;
    p.name[0] = 0;
    p.chan = null;
    p.killed = 0;
    p.xstate = 0;
    p.state = Proc.State.UNUSED;
}

// Create a user page table for a given process, with no user memory,
// but with trampoline and trapframe pages.
PageTable* procPagetable(Proc* p)
{
    PageTable* pagetable;

    // An empty page table.
    pagetable = uvmCreate();
    if (pagetable is null)
        return null;

    // map the trampoline code (for system call return)
    // at the highest user virtual address.
    // only the supervisor uses it, on the way
    // to/from user space, so not PTE_U.
    if (!mapPages(pagetable, VAddr(TRAMPOLINE), PGSIZE, PAddr(cast(ulong) &trampoline),
                  PTE_R | PTE_X))
    {
        uvmFree(pagetable, 0);
        return null;
    }

    // map the trapframe page just below the trampoline page, for
    // trampoline.S.
    if (!mapPages(pagetable, VAddr(TRAPFRAME), PGSIZE, PAddr(cast(ulong) p.trapframe),
                  PTE_R | PTE_W))
    {
        uvmUnmap(pagetable, VAddr(TRAMPOLINE), 1, false);
        uvmFree(pagetable, 0);
        return null;
    }

    return pagetable;
}

// Free a process's page table, and free the
// physical memory it refers to.
void procFreePagetable(PageTable* pagetable, ulong sz)
{
    uvmUnmap(pagetable, VAddr(TRAMPOLINE), 1, false);
    uvmUnmap(pagetable, VAddr(TRAPFRAME), 1, false);
    uvmFree(pagetable, sz);
}

// Set up first user process.
void userInit()
{
    Proc* p;

    p = allocproc();
    initProc = p;

    p.state = Proc.State.RUNNABLE;

    p.lock.release();
}

// A fork child's very first scheduling by scheduler()
// will swtch to forkret.
extern(C) void forkret()
{
    panic!"forkret: not implemented yet";
}
