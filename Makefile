# Makefile for ARM Cortex-M3 struct vs args comparison
# Builds O0 / O1 / O2, outputs to out/O0/ out/O1/ out/O2/

CC      := arm-none-eabi-gcc
OBJDUMP := arm-none-eabi-objdump

SRCS    := struct_pass.c args_pass.c struct_caller.c args_caller.c
OPTS    := O0 O1 O2

OUTDIRS := $(foreach opt,$(OPTS),out/$(opt))

# All disasm targets
DASM_ALL := $(foreach opt,$(OPTS),$(foreach src,$(SRCS),out/$(opt)/$(src:.c=.disasm)))

.PHONY: all clean

all: $(DASM_ALL)

$(OUTDIRS):
	mkdir -p $@

# Object compilation rules
out/O0/%.o: %.c | out/O0
	$(CC) -O0 -mcpu=cortex-m3 -mthumb -c -o $@ $<

out/O1/%.o: %.c | out/O1
	$(CC) -O1 -mcpu=cortex-m3 -mthumb -c -o $@ $<

out/O2/%.o: %.c | out/O2
	$(CC) -O2 -mcpu=cortex-m3 -mthumb -c -o $@ $<

# Disassembly rules
out/O0/%.disasm: out/O0/%.o
	$(OBJDUMP) -d $< > $@

out/O1/%.disasm: out/O1/%.o
	$(OBJDUMP) -d $< > $@

out/O2/%.disasm: out/O2/%.o
	$(OBJDUMP) -d $< > $@

clean:
	rm -rf out/
