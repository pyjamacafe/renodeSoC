CROSS_COMPILE ?= aarch64-elf-
CC      := $(CROSS_COMPILE)gcc
OBJCOPY := $(CROSS_COMPILE)objcopy
OBJDUMP := $(CROSS_COMPILE)objdump
SIZE    := $(CROSS_COMPILE)size
READELF := $(CROSS_COMPILE)readelf

BUILD_DIR := build
ELF       := $(BUILD_DIR)/boot.elf
BIN       := $(BUILD_DIR)/boot.bin
DIS       := $(BUILD_DIR)/boot.dis

CFLAGS := -mcpu=cortex-a78 -mgeneral-regs-only -ffreestanding -nostdlib \
          -nostartfiles -O2 -g -Wall -Wextra -Werror
ASFLAGS := -mcpu=cortex-a78 -ffreestanding -nostdlib -nostartfiles -g
LDFLAGS := -T linker.ld -nostdlib -Wl,--build-id=none -Wl,-Map=$(BUILD_DIR)/boot.map

.PHONY: all clean inspect

all: $(ELF) $(BIN) $(DIS)

$(BUILD_DIR):
	mkdir -p $(BUILD_DIR)

$(BUILD_DIR)/start.o: start.S | $(BUILD_DIR)
	$(CC) $(ASFLAGS) -c $< -o $@

$(BUILD_DIR)/main.o: main.c | $(BUILD_DIR)
	$(CC) $(CFLAGS) -c $< -o $@

$(ELF): $(BUILD_DIR)/start.o $(BUILD_DIR)/main.o linker.ld
	$(CC) $(CFLAGS) $(BUILD_DIR)/start.o $(BUILD_DIR)/main.o $(LDFLAGS) -o $@

$(BIN): $(ELF)
	$(OBJCOPY) -O binary $< $@

$(DIS): $(ELF)
	$(OBJDUMP) -d -S $< > $@

inspect: $(ELF)
	$(READELF) -h -S $(ELF)
	$(SIZE) $(ELF)

clean:
	rm -rf $(BUILD_DIR)
