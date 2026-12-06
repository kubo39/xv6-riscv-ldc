module kernel.kmain;

import ldc.llvmasm : __asm;

extern(C) void kmain()
{
    while (true)
    {
        __asm("wfi", "");
    }
}
