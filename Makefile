NASM ?= nasm
LD ?= ld
BUILD := build
SOURCES := src/main.asm src/cpu.asm src/io.asm src/disasm.asm src/debugger.asm src/tui.asm src/devices.asm src/ide.asm src/assembler.asm src/advanced.asm
OBJECTS := $(patsubst src/%.asm,$(BUILD)/%.o,$(SOURCES))
EXAMPLES := $(patsubst examples/%.asm,$(BUILD)/examples/%.bin,$(wildcard examples/*.asm))
SELF_EXAMPLES := $(patsubst examples/%.asm,$(BUILD)/self/%.bin,$(wildcard examples/*.asm))

.PHONY: all examples self-examples run ide test clean
all: $(BUILD)/x86studio $(BUILD)/x86asm examples

$(BUILD)/%.o: src/%.asm src/constants.inc
	mkdir -p $(dir $@)
	$(NASM) -f elf64 -g -F dwarf -I src/ -Wall $< -o $@

$(BUILD)/x86studio: $(OBJECTS)
	$(LD) -o $@ $^

$(BUILD)/ide.o: $(wildcard examples/*.asm)

$(BUILD)/x86asm: $(BUILD)/assembler_entry.o $(BUILD)/assembler.o
	$(LD) -o $@ $^

$(BUILD)/self/%.bin: examples/%.asm $(BUILD)/x86asm
	mkdir -p $(dir $@)
	./$(BUILD)/x86asm $< $@

$(BUILD)/examples/%.bin: examples/%.asm
	mkdir -p $(dir $@)
	$(NASM) -f bin $< -o $@

examples: $(EXAMPLES)

self-examples: $(SELF_EXAMPLES)

run: all
	./$(BUILD)/x86studio

ide: all
	./$(BUILD)/x86studio --ide --tui --segmented

test: all self-examples
	sh tests/smoke.sh
	sh tests/extended.sh
	sh tests/assembler.sh
	sh tests/debugger.sh
	sh tests/tui.sh
	sh tests/segmented.sh
	sh tests/devices.sh
	sh tests/ide.sh
	sh tests/advanced.sh
	sh tests/labs.sh

clean:
	rm -rf $(BUILD)
