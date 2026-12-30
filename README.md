# A78-NPU-SoC (Renode)

A custom dual-core **ARM Cortex-A78** SoC modeled in [Renode](https://renode.io/) that boots bare-metal AArch64 firmware from on-chip SRAM, prints `hello, world` over PL011 UART, and halts cleanly.

## Features

- **2× ARM Cortex-A78** (`cpu0`, `cpu1`) with per-core ARM Generic Timers (62.5 MHz)
- **ARM GICv3** (`gic`) with distributor and per-core redistributors (two security states)
- **256 KiB Boot SRAM** (`sram`) at `0x0000_0000`
- **1 GiB DDR** (`ddr`) at `0x8000_0000`
- **ARM PL011 UART** (`uart0`) at `0x0900_0000` (24 MHz, 32-entry FIFO, `115200 8N1`)
- **ARM PL330 DMA** (`dma0`) at `0x0910_0000` (8 event IRQs + abort IRQ)
- **ARM SMMUv3 IOMMU** (`smmu0`) at `0x0A00_0000`
- **ARM Ethos-U85 NPU** (`npu0`, 256 MACs/cycle) at `0x0A10_0000`, registered behind `smmu0` on **StreamID 0**

Full hardware specification, memory map, IRQ table, block diagram, and verification details are in [docs/SOC_ARCHITECTURE.md](docs/SOC_ARCHITECTURE.md).

## Repository Layout

```text
renodeSoC/
├── docs/
│   └── SOC_ARCHITECTURE.md   # Architecture, memory map, multi-stage boot & GDB guide
├── firmware/
│   ├── Makefile              # Builds boot.elf (-g DWARF), boot.bin, boot.dis
│   ├── linker.ld             # 256 KiB SRAM layout (entry 0x0, stack 0x40000)
│   ├── start.S               # Core affinity check, SP/BSS setup, call boot_main, wfi halt
│   └── main.c                # PL011 init (115200 8N1 @ 24 MHz) & "hello, world\r\n"
├── platform/
│   └── a78_npu_soc.repl      # Renode SoC platform description
├── scripts/
│   ├── boot_sram.resc        # Interactive Renode boot script (with GDB server on :3333)
│   ├── boot_multistage.resc  # Multi-stage boot loader (BL1/BL2/BL31/BL33/Linux/DTB/initrd)
│   ├── load_multistage.py    # IronPython helper invoked by boot_multistage.resc
│   ├── run_gdb.sh            # Headless launcher exposing GDB server on localhost:3333
│   └── run_headless.sh       # Headless runner verifying "hello, world" on uart0
├── tests/
│   ├── verify_soc.resc       # Peripheral tree, register sanity & ELF boot check
│   ├── verify_gdb.sh         # End-to-end GDB multi-core attach & breakpoint check
│   └── boot_hello.robot      # Robot Framework test suite (requires renode-test deps)
└── README.md
```

## Quickstart

### Prerequisites
- `aarch64-elf-gcc` / `aarch64-elf-binutils` (e.g. `brew install aarch64-elf-gcc`)
- `aarch64-elf-gdb` (e.g. `brew install aarch64-elf-gdb`) for GDB debugging
- Renode `v1.17.1+20261229git4494e65c2` or newer (for `ARM_Ethos.ARM_EthosU85`)

### Build & Run (Headless)
```bash
make -C firmware
./scripts/run_headless.sh
```

### Debug with GDB
Terminal 1 (start Renode with GDB server on `localhost:3333`):
```bash
./scripts/run_gdb.sh
```
Terminal 2 (attach GNU GDB):
```bash
aarch64-elf-gdb firmware/build/boot.elf -ex "target remote localhost:3333"
```
Run the automated GDB test:
```bash
./tests/verify_gdb.sh
```

### Load Multi-Stage Bootloader / Linux Images
```bash
renode --disable-gui --plain --console -e '
  $stage0_elf=@firmware/build/boot.elf;
  $bl2_bin=@path/to/bl2.bin;
  $kernel_img=@path/to/Image;
  $dtb=@path/to/a78_npu_soc.dtb;
  $initrd=@path/to/rootfs.cpio.gz;
  include @scripts/boot_multistage.resc
'
```
See [docs/SOC_ARCHITECTURE.md](docs/SOC_ARCHITECTURE.md#7-multi-stage-bootloader--linux-kernel-image-loading) for the full DDR layout, ARM64 Linux boot protocol checklist, and Device Tree notes.

### Run Peripheral & Register Verification
```bash
renode --disable-gui --plain --console -e "include @tests/verify_soc.resc; quit"
```

### Run Interactive Session (with GDB Hook on `:3333`)
```bash
renode scripts/boot_sram.resc
```
