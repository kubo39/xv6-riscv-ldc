module kernel.spinlock;

import core.atomic : atomicLoad, atomicStore, MemoryOrder;
import ldc.intrinsics : llvm_atomic_rmw_xchg, AtomicOrdering;

import kernel.printk : panic;
import kernel.riscv;

// Mutual exclusion lock.
struct SpinLock
{
    this(string name_)
    {
        name = name_;
    }

    // Acquire the lock.
    // Loops (spins) until the lock is acquired.
    void acquire()
    {
        if (holding())
            panic!"acquire";

        // On RISC-V, __atomic_exchange_n turns into an atomic swap:
        //   a5 = 1
        //   s1 = &lk->locked
        //   amoswap.w.aq a5, a5, (s1)
        //
        // Passing __ATOMIC_ACQUIRE to __atomic_exchange_n tells
        // the C compiler and the processor to not move loads or stores
        // past this point, to ensure that the critical section's memory
        // references happen strictly after the lock is acquired.
        while (llvm_atomic_rmw_xchg!uint(&locked, 1, AtomicOrdering.Acquire)) {}
        hartid = readTp();
    }

    // Release the lock.
    void release()
    {
        if (!holding())
            panic!"release";
        
        hartid = ulong.max;

        // Release the lock, equivalent to lk->locked = 0.
        //
        // This code doesn't use a C assignment, since the C standard
        // implies that an assignment might be implemented with
        // multiple store instructions.
        //
        // On RISC-V, __atomic_store_n turns into a single atomic store:
        //   s1 = &lk->locked
        //   fence rw,w
        //   sw zero,0(s1)
        //
        // The __ATOMIC_RELEASE argument to __atomic_store_n tells the
        // the C compiler and the CPU to not move loads or stores past
        // this point, to ensure that all the stores in the critical
        // section are visible to other CPUs before the lock is released,
        // and that loads in the critical section occur strictly before
        // the lock is released.
        //
        // On RISC-V, this generates a fence instruction before the store:
        //   fence rw,w
        locked.atomicStore!(MemoryOrder.rel)(0);
    }

private:
    @disable this(this);
    @disable ref SpinLock opAssign(ref SpinLock);

    bool holding()
    {
        return locked.atomicLoad!(MemoryOrder.raw) == 1 && hartid == readTp();
    }

    shared uint locked; // Is the lock held?
    ulong hartid = ulong.max;

    // For debugging:
    string name; // Name of lock.
}
