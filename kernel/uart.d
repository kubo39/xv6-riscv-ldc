//
// low-level driver for 16550a UART.
//
module kernel.uart;

import core.volatile;

import kernel.memlayout;

// the UART control registers.
// some have different meanings for read vs write.
// see http://byterunner.com/16550.html
enum ulong THR             = 0;  // transmit holding register (for output bytes)
enum ulong IER             = 1; // interrupt enable register
enum ubyte IER_RX_ENABLE   = 1 << 0; // receiver interrupts
enum ubyte IER_TX_ENABLE   = 1 << 1; // transmit interrupts
enum ulong FCR             = 2; // FIFO control register
enum ubyte FCR_FIFO_ENABLE = 1 << 0;
enum ubyte FCR_FIFO_CLEAR  = 3 << 1; // clear the content of the two FIFOs
enum ulong LCR             = 3; // line control register
enum ubyte LCR_EIGHT_BITS  = 3 << 0;
enum ubyte LCR_BAUD_LATCH  = 1 << 7; // special mode to set baud rate

extern extern(C) __gshared bool panicking;
extern extern(C) __gshared bool panicked;

void init()
{
    // disable interrupts.
    volatileStore(cast(ubyte*) (UART0 + IER), 0x00);

    // special mode to set baud rate.
    volatileStore(cast(ubyte*) (UART0 + LCR), LCR_BAUD_LATCH);

    // LSB for baud rate of 38.4K.
    volatileStore(cast(ubyte*) UART0, 0x03);

    // MSB for baud rate of 38.4K.
    volatileStore(cast(ubyte*) (UART0 + 1), 0x00);

    // leave set-baud mode,
    // and set word length to 8 bits, no parity.
    volatileStore(cast(ubyte*) (UART0 + LCR), LCR_EIGHT_BITS);

    // reset and enable FIFOs.
    volatileStore(cast(ubyte*) (UART0 + FCR), FCR_FIFO_ENABLE | FCR_FIFO_CLEAR);

    // enable transmit and receive interrupts.
    volatileStore(cast(ubyte*) (UART0 + IER), IER_TX_ENABLE | IER_RX_ENABLE);
}

// write a byte to the uart without using
// interrupts, for use by kernel printk() and
// to echo characters. it spins waiting for the uart's
// output register to be empty.
void uartputcSync(char c)
{
    if (panicked)
        while (true) {}
    volatileStore(cast(ubyte*) (UART0 + THR), cast(ubyte) c);
}
