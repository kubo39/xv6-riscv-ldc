//
// the riscv Platform Level Interrupt Controller (PLIC).
//

module kernel.plic;

import core.volatile;

import kernel.memlayout;
import kernel.riscv;

void init()
{
  // set desired IRQ priorities non-zero (otherwise disabled).
  volatileStore(cast(uint*) (PLIC + UART0_IRQ * 4), 1);
  volatileStore(cast(uint*) (PLIC + VIRTIO0_IRQ * 4), 1);
}

void initHart()
{
    const hart = readTp();

    // set enable bits for this hart's S-mode
    // for the uart and virtio disk.
    volatileStore(cast(uint*) PLIC_SENABLE(hart), (1 << UART0_IRQ) | (1 << VIRTIO0_IRQ));

    // set this hart's S-mode priority threshold to 0.
    volatileStore(cast(uint*) PLIC_SPRIORITY(hart), 0);
}
