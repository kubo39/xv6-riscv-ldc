//
// Console input and output, to the uart.
// Reads are line at a time.
//
module kernel.console;

import kernel.uart;

enum BACKSPACE = 0x100; // erase the last output character

//
// send one character to the uart, but don't use
// interrupts or sleep(). safe to be called from
// interrupts, e.g. by printk and to echo input
// characters.
//
void consputc(char c)
{
    if (c == BACKSPACE)
    {
        uartputcSync('\b');
        uartputcSync(' ');
        uartputcSync('\b');
    }
    else
    {
        uartputcSync(c);
    }
}

void init()
{
    kernel.uart.init();
}
