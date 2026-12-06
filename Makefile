MAKEFLAGS += --no-builtin-rules
.SUFFIXES:

K=kernel
U=user

QEMU = qemu-system-riscv64

DC = ldc2
LD = ld.lld

DFLAGS = -mtriple=riscv64-unknown-none-elf -O --frame-pointer=all -g
DFLAGS += -mattr=+m,+a,+c,+relax
DFLAGS += -code-model=medium
DFLAGS += -fno-builtin
DFLAGS += --checkaction=halt
DFLAGS += --relocation-model=static
DFLAGS += -betterC
DFLAGS += -transition=tls

LDFLAGS = --discard-locals

OBJS = $(patsubst %.d,%.o,$(wildcard $K/*.d))

$K/kernel: $(OBJS) $K/kernel.ld
	$(LD) $(LDFLAGS) -T $K/kernel.ld -o $@ $(OBJS)

$K/%.o: $K/%.d
	$(DC) $(DFLAGS) -c -of=$@ $<

ifndef CPUS
CPUS := 3
endif

QEMUOPTS = -machine virt -bios none -kernel $K/kernel -m 128M -smp $(CPUS) -nographic

qemu: $K/kernel
	$(QEMU) $(QEMUOPTS)

.PHONY: clean
clean:
	rm -f */*.o $K/kernel
