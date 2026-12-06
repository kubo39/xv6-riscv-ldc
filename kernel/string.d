module kernel.string;

void* memset(void* dst, int c, uint n)
{
    auto cdst = cast(ubyte*) dst;
    for (int i; i < n; i++)
    {
        cdst[i] = cast(ubyte) c;
    }
    return dst;
}
