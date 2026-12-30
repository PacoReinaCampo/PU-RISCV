# Build the same test for both architectural widths. No C runtime is required.
CROSS ?= /opt/riscv/gdb/bin/riscv64-unknown-elf-
CC := /opt/riscv/gcc/bin/riscv64-unknown-elf-gcc
OBJCOPY := $(CROSS)objcopy
OBJDUMP := $(CROSS)objdump
CASES := rv32mi-p-regions rv64mi-p-regions rv32mi-p-protection rv64mi-p-protection rv32mi-p-word rv64mi-p-word rv32mi-p-mnmivec rv64mi-p-mnmivec
.PHONY: all clean
all: $(addsuffix .hex,$(CASES)) $(addsuffix .dump,$(CASES))
rv32%: WIDTH=32
rv64%: WIDTH=64
rv32%: ABI=ilp32
rv64%: ABI=lp64
%.elf: conformance.S layout.ld
	$(CC) -march=rv$(WIDTH)i_zicsr -mabi=$(ABI) -nostdlib -nostartfiles -Wl,--no-relax,--build-id=none,-T,layout.ld -DCASE_$(lastword $(subst -, ,$*)) -o $@ $<
%.hex: %.elf
	$(OBJCOPY) -O ihex $< $@
%.dump: %.elf
	$(OBJDUMP) -d -s $< > $@
clean:
	rm -f $(addsuffix .elf,$(CASES)) $(addsuffix .hex,$(CASES)) $(addsuffix .dump,$(CASES))
