NASM ?= nasm
LD ?= ld
BUILD := build
SOURCES := src/main.asm src/cpu.asm src/io.asm
OBJECTS := $(patsubst src/%.asm,$(BUILD)/%.o,$(SOURCES))
EXAMPLES := $(patsubst examples/%.asm,$(BUILD)/examples/%.bin,$(wildcard examples/*.asm))

.PHONY: all examples run test clean
all: $(BUILD)/x86studio examples

$(BUILD)/%.o: src/%.asm src/constants.inc
	mkdir -p $(dir $@)
	$(NASM) -f elf64 -g -F dwarf -I src/ -Wall $< -o $@

$(BUILD)/x86studio: $(OBJECTS)
	$(LD) -o $@ $^

$(BUILD)/examples/%.bin: examples/%.asm
	mkdir -p $(dir $@)
	$(NASM) -f bin $< -o $@

examples: $(EXAMPLES)

run: all
	./$(BUILD)/x86studio

test: all
	sh tests/smoke.sh
	sh tests/extended.sh

clean:
	rm -rf $(BUILD)
