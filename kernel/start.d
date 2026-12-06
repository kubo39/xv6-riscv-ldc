enum NCPU = 3;

// entry.S needs one stack per CPU.
extern(C) __gshared ubyte[4096 * NCPU] stack0;

// entry.S jumps here in machine mode on stack0.
extern(C) void start()
{
    while (true)
    {
    }
}

