module kernel.proc;

import kernel.memlayout;
import kernel.param;
import kernel.spinlock;
import kernel.types;

__gshared SpinLock pidLock = SpinLock("nextpid");
__gshared SpinLock waitLock = SpinLock("wait_lock");

__gshared Proc[NPROCS] procs;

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

    // these are private to the process, so p->lock need not be held.
    VAddr kstack; // Virtual address of kernel stack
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
