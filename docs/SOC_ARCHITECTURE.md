# A78-NPU-SoC Architecture Documentation

## 1. Overview

**A78-NPU-SoC** is a custom dual-core 64-bit ARM Cortex-A78 system-on-chip modeled declaratively in [Renode](https://renode.io/) (`platform/a78_npu_soc.repl`). It integrates:

- **2× ARM Cortex-A78** application cores (`cpu0`, `cpu1`) with per-core ARM Generic Timers (`timer0`, `timer1`)
- **ARM GICv3** Generic Interrupt Controller with two security states (`gic`)
- **256 KiB On-Chip Boot SRAM** (`sram`) mapped at the ARMv8-A reset vector (`0x0000_0000`)
- **1 GiB DDR Main Memory** (`ddr`) at `0x8000_0000`
- **ARM PrimeCell PL011 UART** (`uart0`) clocked at 24 MHz with a 32-entry FIFO
- **ARM PrimeCell PL330 DMA Controller** (`dma0`) with 8 event/interrupt channels plus abort IRQ
- **ARM SMMUv3 IOMMU** (`smmu0`) managing DMA address translation and stream isolation
- **ARM Ethos-U85 NPU** (`npu0`, 256 MACs/cycle) registered behind `smmu0` on **StreamID 0** (Non-Secure)

The included bare-metal AArch64 boot firmware runs out of SRAM at `0x0000_0000`, parks any secondary core, configures `uart0` for `115200 8N1`, prints `"hello, world\r\n"`, flushes the transmitter, and halts cleanly in `wfi`.

---

## 2. System Block Diagram

```mermaid
flowchart TB
    subgraph Cluster["Cortex-A78 SMP Cluster"]
        CPU0["cpu0 (Cortex-A78)<br/>cpuId: 0"]
        T0["timer0<br/>ARM Generic Timer (62.5 MHz)"]
        CPU1["cpu1 (Cortex-A78)<br/>cpuId: 1 (IsHalted: true)"]
        T1["timer1<br/>ARM Generic Timer (62.5 MHz)"]
        CPU0 --- T0
        CPU1 --- T1
    end

    GIC["gic (ARM GICv3)<br/>Dist: 0x0800_0000<br/>RDist0: 0x080A_0000<br/>RDist1: 0x080C_0000"]

    BUS["System Bus (sysbus)"]

    SRAM["sram (256 KiB Boot SRAM)<br/>0x0000_0000 – 0x0003_FFFF"]
    DDR["ddr (1 GiB Main Memory)<br/>0x8000_0000 – 0xBFFF_FFFF"]
    UART["uart0 (ARM PL011)<br/>0x0900_0000 – 0x0900_0FFF"]
    DMA["dma0 (ARM PL330 DMA)<br/>0x0910_0000 – 0x0910_0FFF"]
    SMMU["smmu0 (ARM SMMUv3)<br/>0x0A00_0000 – 0x0A02_3FFF"]
    NPU["npu0 (ARM Ethos-U85, 256 MAC/cyc)<br/>Control: 0x0A10_0000 – 0x0A10_1FFF<br/>StreamID: 0 (NonSecure)"]

    CPU0 <--> BUS
    CPU1 <--> BUS
    T0 -->|"PPIs 26–30"| GIC
    T1 -->|"PPIs 26–30"| GIC
    GIC <--> BUS
    GIC -.->|"IRQ / FIQ"| CPU0
    GIC -.->|"IRQ / FIQ"| CPU1

    BUS <--> SRAM
    BUS <--> DDR
    BUS <--> UART
    BUS <--> DMA
    BUS <--> SMMU
    SMMU <-->|"ARM_SMMUv3BusController<br/>(StreamID 0)"| NPU
    BUS -->|"MMIO Control Path"| NPU

    UART -->|"SPI 1"| GIC
    DMA -->|"SPIs 16–24"| GIC
    SMMU -->|"SPIs 32–36"| GIC
    NPU -->|"SPI 40"| GIC
```

### ASCII Interconnect View

```
   +--------------------+    +--------------------+
   | cpu0 (Cortex-A78)  |    | cpu1 (Cortex-A78)  |
   |  + timer0 (62.5MHz)|    |  + timer1 (62.5MHz)|
   +---------+----------+    +---------+----------+
             |                         |
             +------------+------------+
                          |
   =======================+==== sysbus ========================================
     |         |          |           |            |           |             |
  +--+--+  +---+----+  +--+---+  +----+----+  +----+----+  +---+------+  +---+-------+
  |sram |  |  ddr   |  | gic  |  |  uart0  |  |  dma0   |  |  smmu0   |  |  (MMIO)   |
  |256K |  |  1 GiB |  |GICv3 |  |  PL011  |  |  PL330  |  |  SMMUv3  |  |           |
  |0x0  |  |0x8000M |  |0x08M |  | 0x0900M |  | 0x0910M |  | 0x0A00M  |  |           |
  +-----+  +--------+  +------+  +---------+  +---------+  +----+-----+  |           |
                                                                |        |           |
                                                       StreamID 0 (NS)   |           |
                                                                v        v           |
                                                          +---------------+          |
                                                          |     npu0      |----------+
                                                          |  Ethos-U85    |
                                                          |  0x0A10_0000  |
                                                          +---------------+
```

---

## 3. Physical Memory Map

All address windows are strictly non-overlapping and verified directly against Renode's runtime `peripherals` tree.

| Start Address | End Address | Size | Peripheral | Renode Class | Notes |
| :--- | :--- | :--- | :--- | :--- | :--- |
| `0x0000_0000` | `0x0003_FFFF` | 256 KiB | `sram` | `Memory.MappedMemory` | Boot SRAM; reset vector at `0x0000_0000`, initial SP at `0x0004_0000` |
| `0x0800_0000` | `0x0800_FFFF` | 64 KiB | `gic` (Distributor) | `IRQControllers.ARM_GenericInterruptController` | `GICD` region (`region: "distributor"`) |
| `0x080A_0000` | `0x080B_FFFF` | 128 KiB | `gic` (Redistributor 0) | `IRQControllers.ArmGicRedistributorRegistration` | Attached to `cpu0` |
| `0x080C_0000` | `0x080D_FFFF` | 128 KiB | `gic` (Redistributor 1) | `IRQControllers.ArmGicRedistributorRegistration` | Attached to `cpu1` |
| `0x0900_0000` | `0x0900_0FFF` | 4 KiB | `uart0` | `UART.PL011` | `frequency: 24000000`, `fifoSize: 32` |
| `0x0910_0000` | `0x0910_0FFF` | 4 KiB | `dma0` | `DMA.PL330_DMA` | 8 event/IRQ channels + `AbortIRQ` |
| `0x0A00_0000` | `0x0A02_3FFF` | 144 KiB | `smmu0` | `MemoryControllers.ARM_SMMUv3` | `context: cpu0` for table/queue fetches |
| `0x0A10_0000` | `0x0A10_1FFF` | 8 KiB | `npu0` | `ARM_Ethos.ARM_EthosU85` | `macsPerCycle: 256`; registered on `sysbus` & `smmu0` StreamID `0` |
| `0x8000_0000` | `0xBFFF_FFFF` | 1 GiB | `ddr` | `Memory.MappedMemory` | Main DDR memory |

---

## 4. Interrupt Routing Map

In ARM GICv3 terminology:
- **SGI**: INTIDs `0–15` (software-generated, per-CPU)
- **PPI**: INTIDs `16–31` (private peripheral interrupts, per-CPU, referenced as `gic#<cpu>@<id>`)
- **SPI**: INTIDs `32–1019` (shared peripheral interrupts; Renode routes `gic@N` to **INTID `32 + N`**)

### 4.1 Private Peripheral Interrupts (Per-CPU)

| Source | Signal | GIC Target | INTID |
| :--- | :--- | :--- | :--- |
| `timer0` / `timer1` | `NonSecureEL2PhysicalTimerIRQ` | `gic#0@26` / `gic#1@26` | 26 |
| `timer0` / `timer1` | `EL1VirtualTimerIRQ` | `gic#0@27` / `gic#1@27` | 27 |
| `timer0` / `timer1` | `NonSecureEL2VirtualTimerIRQ` | `gic#0@28` / `gic#1@28` | 28 |
| `timer0` / `timer1` | `EL3PhysicalTimerIRQ` | `gic#0@29` / `gic#1@29` | 29 |
| `timer0` / `timer1` | `EL1PhysicalTimerIRQ` | `gic#0@30` / `gic#1@30` | 30 |

### 4.2 Shared Peripheral Interrupts

| Source | Signal | Renode Wiring | SPI # | GIC INTID |
| :--- | :--- | :--- | :--- | :--- |
| `uart0` | `IRQ` (default) | `-> gic@1` | 1 | 33 |
| `dma0` | Channel/Event `0` | `0 -> gic@16` | 16 | 48 |
| `dma0` | Channel/Event `1` | `1 -> gic@17` | 17 | 49 |
| `dma0` | Channel/Event `2` | `2 -> gic@18` | 18 | 50 |
| `dma0` | Channel/Event `3` | `3 -> gic@19` | 19 | 51 |
| `dma0` | Channel/Event `4` | `4 -> gic@20` | 20 | 52 |
| `dma0` | Channel/Event `5` | `5 -> gic@21` | 21 | 53 |
| `dma0` | Channel/Event `6` | `6 -> gic@22` | 22 | 54 |
| `dma0` | Channel/Event `7` | `7 -> gic@23` | 23 | 55 |
| `dma0` | `AbortIRQ` | `AbortIRQ -> gic@24` | 24 | 56 |
| `smmu0` | `NonSecureEventQueueIRQ` | `NonSecureEventQueueIRQ -> gic@32` | 32 | 64 |
| `smmu0` | `NonSecureGlobalErrorIRQ` | `NonSecureGlobalErrorIRQ -> gic@33` | 33 | 65 |
| `smmu0` | `CommandSyncIRQ` | `CommandSyncIRQ -> gic@34` | 34 | 66 |
| `smmu0` | `SecureEventQueueIRQ` | `SecureEventQueueIRQ -> gic@35` | 35 | 67 |
| `smmu0` | `SecureGlobalErrorIRQ` | `SecureGlobalErrorIRQ -> gic@36` | 36 | 68 |
| `npu0` | `IRQ` | `IRQ -> gic@40` | 40 | 72 |

---

## 5. IP Block Details

### 5.1 Dual Cortex-A78 Cluster (`cpu0`, `cpu1`)
- **Model:** `CPU.ARMv8A` with `cpuType: "cortex-a78"`
- **Core IDs:** `cpu0` has `cpuId: 0` (`MPIDR_EL1.Aff0 = 0`), `cpu1` has `cpuId: 1` (`MPIDR_EL1.Aff0 = 1`).
- **Reset behavior:** `cpu0` starts unhalted at PC `0x0000_0000`. `cpu1` initializes with `IsHalted true` so the primary core performs single-core bring-up cleanly (and firmware also checks `MPIDR_EL1` as defense-in-depth).
- **GIC integration:** Both cores attach to `gic` with GICv3/GICv4 system-register CPU interfaces enabled automatically by `ARMv8A`.

### 5.2 ARM Generic Timers (`timer0`, `timer1`)
- **Model:** `Timers.ARM_GenericTimer` attached to each core
- **Frequency:** `62,500,000` Hz (62.5 MHz), exposed via `CNTFRQ_EL0` (`defaultCounterFrequencyRegister: 62500000`).

### 5.3 ARM GICv3 (`gic`)
- **Model:** `IRQControllers.ARM_GenericInterruptController`
- **Configuration:** `architectureVersion: .GICv3`, `supportsTwoSecurityStates: true`
- **Distributor:** `0x0800_0000` (64 KiB)
- **Redistributors:** `0x080A_0000` (`cpu0`, 128 KiB) and `0x080C_0000` (`cpu1`, 128 KiB)
- **Security context note:** Because `supportsTwoSecurityStates` is enabled, interactive Monitor reads to distributor registers must specify a CPU context, e.g.:
  ```text
  sysbus ReadDoubleWord 0x08000004 cpu0
  ```
- **Verified IDs:** `GICD_TYPER = 0xF848043E`, `GICD_IIDR = 0x0000043B` (ARM JEP106 implementer).

### 5.4 Boot SRAM (`sram`) and Main DDR (`ddr`)
- **Boot SRAM (`0x0000_0000`, 256 KiB):** Holds reset vector `_start`, firmware `.text`/`.rodata`/`.data`/`.bss`, and stack growing downward from `_stack_top = 0x0004_0000`.
- **Main DDR (`0x8000_0000`, 1 GiB):** Available for future payloads (OS kernels, DMA buffers, NPU command streams/tensors, and SMMU translation tables). Not touched by the minimal `"hello, world"` bootcode.

### 5.5 ARM SMMUv3 IOMMU (`smmu0`)
- **Model:** `MemoryControllers.ARM_SMMUv3` at `0x0A00_0000` (size `0x24000` / 144 KiB)
- **Context:** `cpu0` (used by Renode's SMMUv3 model when reading Stream Table Entries, Command Queue entries, and Stage-1 translation tables from memory).
- **Stream registration:** `npu0` is attached on **StreamID `0`** with default `SecurityState: NonSecure` via `ARM_SMMUv3RegistrationPoint`. Renode automatically installs an `ARM_SMMUv3BusController` child under `smmu0` to intercept `npu0` bus transactions when translation is enabled.
- **Verified IDs:** `SMMU_IDR0 = 0x0144100E`, `SMMU_IDR1 = 0x00E73808`, `SMMU_IIDR = 0x0000043B`.

### 5.6 ARM Ethos-U85 NPU (`npu0`)
- **Model:** `ARM_Ethos.ARM_EthosU85` at `0x0A10_0000` (size `0x2000` / 8 KiB)
- **Configuration:** `macsPerCycle: 256` (supported values in Renode's model: 128, 256, 512, 1024, 2048).
- **Bus topology:**
  ```text
  npu0: ARM_Ethos.ARM_EthosU85 @ {
          sysbus 0x0A100000;
          smmu0 0
      }
  ```
  - **Control path:** CPU writes NPU MMIO command queue registers through `sysbus` at `0x0A10_0000`.
  - **DMA / data path:** `npu0` memory accesses route through `smmu0` StreamID `0` (`ARM_SMMUv3BusController`).
- **Verified IDs:** `ID = 0x20007001`, `STATUS = 0x00000000`, `CONFIG = 0x20000118`.

> **Model note:** Upstream `ARM_SMMUv3` currently supports Stage-1 4 KiB-granule translation and bypass mode (Stage-2, 2-level stream tables, and MSI interrupts are unimplemented upstream). The current bootcode leaves `smmu0` and `npu0` in reset state.

### 5.7 ARM PL330 DMA Controller (`dma0`)
- **Model:** `DMA.PL330_DMA` at `0x0910_0000` (size `0x1000` / 4 KiB)
- **Interrupts:** 8 event/interrupt outputs (`0–7`) mapped to SPIs `16–23`, plus `AbortIRQ` mapped to SPI `24`.
- **Verified PrimeCell IDs:** `PERIPH_ID0 = 0x30`, `PERIPH_ID1 = 0x13`, `PCELL_ID0 = 0x0D`.

### 5.8 ARM PL011 UART (`uart0`)
- **Model:** `UART.PL011` at `0x0900_0000` (size `0x1000` / 4 KiB)
- **Clock & FIFO:** `frequency: 24000000` (24 MHz), `fifoSize: 32`
- **Register offsets used by bootcode:**

| Offset | Register | Boot Firmware Value | Description |
| :--- | :--- | :--- | :--- |
| `0x00` | `UARTDR` | each byte | Transmit data register |
| `0x18` | `UARTFR` | polled | Checks `BUSY` (bit 3) and `TXFF` (bit 5) |
| `0x24` | `UARTIBRD` | `13` | Integer baud divisor for 115200 @ 24 MHz |
| `0x28` | `UARTFBRD` | `1` | Fractional baud divisor for 115200 @ 24 MHz |
| `0x2C` | `UARTLCR_H` | `0x70` | 8-bit word length (`WLEN=3`), FIFOs enabled (`FEN=1`), 8N1 |
| `0x30` | `UARTCR` | `0x301` | `UARTEN` (bit 0) \| `TXE` (bit 8) \| `RXE` (bit 9) |

Baud rate derivation at 24 MHz:
$$\text{BaudDiv} = \frac{24{,}000{,}000}{16 \times 115{,}200} = 13.020833 \implies \text{IBRD} = 13,\ \text{FBRD} = \lfloor 0.020833 \times 64 + 0.5 \rfloor = 1$$

---

## 6. Bare-Metal Boot Firmware

Location: `firmware/`

- **`firmware/linker.ld`**: Places `.text.boot` at `0x0000_0000`, followed by `.text`, `.rodata`, `.data`, and `.bss` strictly inside the 256 KiB `SRAM` region (`0x0000_0000`–`0x0003_FFFF`). Defines `_stack_top = 0x0004_0000` (16-byte aligned).
- **`firmware/start.S`**:
  1. Reads `MPIDR_EL1`, masks `Aff0` (`[7:0]`), and parks non-zero cores in `wfe; wfi; b secondary_halt`.
  2. Sets `SP = _stack_top` (`0x0004_0000`).
  3. Clears `.bss` (`__bss_start` to `__bss_end`).
  4. Calls `boot_main`.
  5. Enters permanent idle loop at `halt` (`0x30: wfi`, `0x34: b halt`).
- **`firmware/main.c`**: Disables `uart0`, waits for `!BUSY`, programs `115200 8N1` with FIFO enabled, transmits `"hello, world\r\n"`, waits for `!BUSY` to drain, and returns.
- **`firmware/Makefile`**: Compiles with `aarch64-elf-gcc -mcpu=cortex-a78 -mgeneral-regs-only -ffreestanding -nostdlib -nostartfiles -O2 -g -Wall -Wextra -Werror` (`-g` is added to both `CFLAGS` and `ASFLAGS`). Using `-mgeneral-regs-only` ensures the compiler emits no FP/SIMD instructions before exception-level system registers enable NEON/FP. The `-g` flag emits full DWARF debug info in `boot.elf` for source-level GDB debugging while `objcopy -O binary` keeps `boot.bin` at 255 bytes.

### Built Image Summary

| Metric | Observed Value |
| :--- | :--- |
| ELF entry point | `0x0` |
| `.text` | `0x0000_0000`, `0xF0` bytes (240 B) |
| `.rodata` | `0x0000_00F0`, `0x0F` bytes (15 B) |
| `.bss` | `0x0000_0100`, `0x00` bytes |
| Debug info (`boot.elf`) | DWARF sections (`.debug_line`, `.debug_info`, `.debug_abbrev`, `.debug_aranges`, `.debug_loclists`, `.debug_rnglists`, `.debug_frame`) |
| Total raw binary (`boot.bin`) | **255 bytes** |
| Post-boot halted PC (`cpu0`) | `0x34` (`b halt` following `wfi` at `0x30`) |

---

## 7. Multi-Stage Bootloader & Linux Kernel Image Loading

The SoC's 256 KiB Boot SRAM (`0x0000_0000`–`0x0003_FFFF`) and 1 GiB DDR (`0x8000_0000`–`0xBFFF_FFFF`) are structured so you can develop and chain custom boot stages (e.g., Stage 0/BL1 → BL2 → BL31/EL3 monitor → BL33/U-Boot → Linux kernel + DTB + initrd) cleanly without memory overlaps.

### 7.1 Recommended Memory Layout for Multi-Stage Boot

| Address Range | Size | Stage / Purpose | Alignment / Notes |
| :--- | :--- | :--- | :--- |
| `0x0000_0000` – `0x0003_FFFF` | 256 KiB | **Stage 0 / BL1** (Boot SRAM) | Reset vector at `0x0000_0000`; stack grows down from `0x0004_0000` |
| `0x8000_0000` – `0x800F_FFFF` | 1 MiB | **BL2** (Secondary bootloader) | Optional custom loader / DDR bring-up stage |
| `0x8010_0000` – `0x80FF_FFFF` | 15 MiB | **BL31** (EL3 runtime / TF-A) | Secure monitor, PSCI handler, exception-level handoff |
| `0x8100_0000` – `0x81FF_FFFF` | 16 MiB | **BL33** (U-Boot / OS loader) | Optional non-secure bootloader before Linux |
| `0x8200_0000` – `0x87FF_FFFF` | 96 MiB | **Linux `Image`** | 2 MiB-aligned (satisfies ARM64 `Image` boot alignment rule) |
| `0x8800_0000` – `0x89FF_FFFF` | 32 MiB | **Flattened Device Tree (`.dtb`)** | 2 MiB-aligned, ≤ 2 MiB FDT size recommended |
| `0x8A00_0000` – `0x8FFF_FFFF` | 96 MiB | **Initrd / Initramfs** | Optional root filesystem image |
| `0x9000_0000` – `0xBFFF_FFFF` | 768 MiB | **Free System RAM** | Kernel heap/page allocator, PL330 DMA buffers, Ethos-U85 tensors, SMMUv3 tables |

### 7.2 Renode Memory-Loading Commands

All commands operate on `sysbus`:

| Command | Purpose |
| :--- | :--- |
| `sysbus LoadELF @path [useVirtualAddress] [cpu]` | Loads ELF segments into memory and sets the CPU PC to the ELF entry point (and loads symbols). |
| `sysbus LoadBinary @path <addr> [cpu] [offset] [size]` | Loads a flat binary (e.g., `boot.bin`, `bl2.bin`, Linux `Image`, `initrd`) directly to `<addr>` without altering PC. |
| `sysbus LoadFdt @path <addr> "<bootargs>" [append] [disabledNodes] [context]` | Loads a `.dtb` to `<addr>` and optionally patches `/chosen/bootargs`. Pass `append=false` to replace existing `bootargs`. |
| `sysbus LoadSymbolsFrom @path [useVirtualAddress] [textAddress] [context]` | Loads debug symbols from an ELF (e.g., `bl2.elf`, `bl31.elf`, `vmlinux`) **without** modifying memory contents or PC. |
| `sysbus LoadHEX @path [cpu]` | Loads an Intel HEX image. |
| `sysbus LoadSRecord @path [cpu]` | Loads a Motorola S-Record image. |
| `sysbus LoadUImage @path [cpu]` | Loads a legacy U-Boot `uImage` headered binary. |

> **Multi-ELF PC-overwrite rule:** Each `sysbus LoadELF` updates the target CPU's PC to that ELF's entry point. When loading multiple stages, load secondary payloads as flat binaries (`LoadBinary`) plus symbol-only ELFs (`LoadSymbolsFrom`), and load your **Stage 0 ELF last** (or explicitly reset `cpu0 PC 0x00000000`).

### 7.3 Using `scripts/boot_multistage.resc`

`scripts/boot_multistage.resc` (assisted by `scripts/load_multistage.py`) automates this load order and starts the GDB server on `$gdb_port` (default `3333`). Override any combination of variables before including it:

| Variable | Default | Description |
| :--- | :--- | :--- |
| `$gdb_port` | `3333` | TCP port for GDB server (`cpu0` + `cpu1`) |
| `$stage0_elf` | `@firmware/build/boot.elf` | Stage 0 ELF (loaded last so PC starts at entry) |
| `$stage0_bin` | `""` | Alternative flat Stage 0 binary loaded at `$sram_addr` (`0x00000000`) |
| `$bl2_bin` / `$bl2_addr` | `""` / `0x80000000` | Optional BL2 flat binary |
| `$bl31_bin` / `$bl31_addr` | `""` / `0x80100000` | Optional BL31 flat binary |
| `$bl33_bin` / `$bl33_addr` | `""` / `0x81000000` | Optional BL33 / U-Boot flat binary |
| `$kernel_img` / `$kernel_addr` | `""` / `0x82000000` | Optional ARM64 Linux `Image` |
| `$dtb` / `$dtb_addr` | `""` / `0x88000000` | Optional Flattened Device Tree (`.dtb`) |
| `$bootargs` | `"earlycon=pl011,0x09000000 console=ttyAMA0,115200 root=/dev/ram0 rw"` | Kernel command line passed to `sysbus LoadFdt` |
| `$initrd` / `$initrd_addr` | `""` / `0x8A000000` | Optional initrd / initramfs |
| `$bl2_elf`, `$bl31_elf`, `$bl33_elf`, `$vmlinux` | `""` | Optional symbol-only ELFs (`LoadSymbolsFrom`) |

#### Example: Stage 0 + BL2 + Linux Kernel + DTB + Initrd
```bash
renode --disable-gui --plain --console -e '
  $stage0_elf=@path/to/bl1.elf;
  $bl2_bin=@path/to/bl2.bin;
  $bl2_elf=@path/to/bl2.elf;
  $kernel_img=@path/to/Image;
  $vmlinux=@path/to/vmlinux;
  $dtb=@path/to/a78_npu_soc.dtb;
  $initrd=@path/to/rootfs.cpio.gz;
  $bootargs="earlycon=pl011,0x09000000 console=ttyAMA0,115200 rdinit=/init";
  include @scripts/boot_multistage.resc;
  start
'
```

#### Example: Raw Flat Binary Stage 0
```bash
renode --disable-gui --plain --console -e '
  $stage0_elf="";
  $stage0_bin=@firmware/build/boot.bin;
  $sram_addr=0x00000000;
  include @scripts/boot_multistage.resc
'
```

### 7.4 ARM64 Linux Kernel Boot Protocol Checklist (for Custom Bootloaders)

When your final bootloader stage jumps directly to an uncompressed ARM64 Linux `Image`:

1. **Exception level:** Enter at **EL2** (recommended so KVM/virtualization can initialize) or **Non-Secure EL1**.
2. **Registers:**
   - `x0` = physical address of the DTB (e.g., `0x8800_0000`)
   - `x1 = x2 = x3 = 0` (reserved by ARM64 boot protocol)
3. **Processor state:**
   - MMU disabled (`SCTLR_ELx.M = 0`)
   - Data cache disabled and clean/invalidated for the loaded kernel/DTB/initrd ranges
   - Interrupts masked (`DAIF = 0b1111`)
4. **Secondary core (`cpu1`) bring-up:**
   - Implement either a **PSCI** handler at EL3 (recommended; Renode exposes `PSCIHookExtensions` for `CPU_ON`/`CPU_OFF`) or a `spin-table` release address in your bootloader and declare `enable-method` accordingly in the DTB.
5. **Required Device Tree nodes for this SoC:**
   - `/memory@80000000`: `device_type = "memory"`, `reg = <0x0 0x80000000 0x0 0x40000000>` (reserve SRAM/bootloader regions via `/reserved-memory` if needed)
   - `/cpus`: two `compatible = "arm,cortex-a78"` nodes with `reg = <0x0>` and `reg = <0x1>`
   - `/interrupt-controller@8000000`: `compatible = "arm,gic-v3"`, distributor `<0x0 0x08000000 0x0 0x10000>`, redistributors `<0x0 0x080A0000 0x0 0x40000>` (`#redistributor-regions = <1>`)
   - `/timer`: `compatible = "arm,armv8-timer"`, PPIs 29/30/27/26 (`<1 13 ...>`, `<1 14 ...>`, `<1 11 ...>`, `<1 10 ...>`)
   - `/uart@9000000`: `compatible = "arm,pl011", "arm,primecell"`, `reg = <0x0 0x09000000 0x0 0x1000>`, SPI 1 (`<0 1 4>`), 24 MHz fixed clock
   - `/dma-controller@9100000` (optional): `compatible = "arm,pl330", "arm,primecell"`, `reg = <0x0 0x09100000 0x0 0x1000>`, SPIs 16–24
   - `/iommu@a000000` (optional): `compatible = "arm,smmu-v3"`, `reg = <0x0 0x0A000000 0x0 0x24000>`, SPIs 32–34 (`eventq`, `gerror`, `priq`/sync per bindings)
   - `/npu@a100000` (optional): custom/vendor node with `iommus = <&smmu0 0>`, SPI 40 (`<0 40 4>`)

---

## 8. GDB Debugging Guide

Both `scripts/boot_sram.resc` and `scripts/boot_multistage.resc` attach a GDB server to both Cortex-A78 cores via:

```text
machine StartGdbServer $gdb_port
```

- **Default port:** `localhost:3333` (override with `$gdb_port=<port>` or `scripts/run_gdb.sh --port <port>`)
- **SMP thread mapping:** Thread 1 = `A78-NPU-SoC.cpu0`, Thread 2 = `A78-NPU-SoC.cpu1`
- **Single-core alternative:** To expose only one core on a port, run `machine StartGdbServer 3333 true cpu0` in the Renode monitor.
- **Startup behavior:** Emulation remains paused until GDB connects and issues `continue` (or `start` is typed in the Renode monitor).

### 8.1 Start the GDB Server

```bash
# Default SRAM boot (scripts/boot_sram.resc) on port 3333
./scripts/run_gdb.sh

# Custom port, multi-stage script, and UART0 log file
./scripts/run_gdb.sh --port 3333 --script scripts/boot_multistage.resc --uart-log /tmp/uart0.log
```

### 8.2 Connect with GNU GDB (or LLDB)

```bash
aarch64-elf-gdb firmware/build/boot.elf \
  -ex "target remote localhost:3333"
```

Useful GDB commands once connected:
```gdb
info threads                                  # List cpu0 and cpu1
info registers pc sp                          # Inspect PC and stack pointer
break boot_main                               # Break at C entry point
continue                                      # Resume execution
add-symbol-file path/to/bl2.elf 0x80000000    # Add symbols for later boot stages
add-symbol-file path/to/vmlinux               # Add Linux kernel symbols (linked VMA)
monitor sysbus ReadDoubleWord 0x08000004 cpu0 # Query Renode monitor from GDB
monitor reset                                 # Reset emulation via Renode monitor
```

For macOS **LLDB**:
```bash
lldb firmware/build/boot.elf -o "gdb-remote localhost:3333"
```

### 8.3 Verified Automated GDB Session (`tests/verify_gdb.sh`)

```bash
./tests/verify_gdb.sh
```
Observed output:
```text
Connected GDB server on port 3333; running batch verification...
=== GDB OUTPUT ===
_start () at start.S:7
7	    mrs     x0, mpidr_el1
  Id   Target Id                   Frame 
* 1    Thread 1 "A78-NPU-SoC.cpu0" _start () at start.S:7
  2    Thread 2 "A78-NPU-SoC.cpu1" _start () at start.S:7
pc             0x0                 0x0 <_start>
sp             0x0                 0x0 <_start>
Breakpoint 1 at 0x60: file main.c, line 25.

Thread 1 "A78-NPU-SoC.cpu0" hit Breakpoint 1, boot_main () at main.c:62
62	    uart_init();
pc             0x60                0x60 <boot_main>
sp             0x40000             0x40000
Breakpoint 2 at 0x30: file start.S, line 29.

Thread 1 "A78-NPU-SoC.cpu0" hit Breakpoint 2, _start () at start.S:29
29	    wfi
pc             0x30                0x30 <_start+48>
[Inferior 1 (Remote target) detached]
=== UART0 OUTPUT ===
hello, world
==================
PASS: GDB multi-core attach, breakpoints (boot_main, halt), and UART0 'hello, world' verified.
```

> **Note:** Do not probe the GDB server port with a bare TCP connect-and-close before launching GDB, as dropping an unauthenticated TCP connection can interfere with Renode's GDB stub handshake. `tests/verify_gdb.sh` waits on Renode's log message (`GDB server with all CPUs started on port :<port>`) instead.

---

## 9. Build, Simulation, and Verification

### 9.1 Prerequisites
- **AArch64 bare-metal toolchain & debugger:** `aarch64-elf-gcc` / `aarch64-elf-binutils` (verified with GCC 16.2.0, Binutils 2.47) and `aarch64-elf-gdb` (verified with GDB 18.1)
- **Renode:** `v1.17.1+20261229git4494e65c2` or newer (required for upstream `ARM_Ethos.ARM_EthosU85`)

### 9.2 Build Firmware
```bash
make -C firmware clean && make -C firmware all inspect
```

### 9.3 Run Interactive GUI Session (with GDB Hook on Port 3333)
```bash
renode scripts/boot_sram.resc
```
(In the Renode monitor, type `start` or connect GDB and run `continue`, and observe `"hello, world"` in the `uart0` analyzer window.)

### 9.4 Run Headless Verification
```bash
./scripts/run_headless.sh
```
Observed output:
```text
--- UART0 OUTPUT ---
hello, world
--- END UART0 OUTPUT ---
PASS: Observed 'hello, world' on uart0.
```

### 9.5 Run GDB Multi-Core Verification
```bash
./tests/verify_gdb.sh
```

### 9.6 Run Register & Topology Verification Script
```bash
renode --disable-gui --plain --console -e "include @tests/verify_soc.resc; quit"
```
Key verified output:
- `peripherals` tree contains `cpu0`, `cpu1`, `timer0`, `timer1`, `gic` (distributor + 2 redistributors), `sram`, `ddr`, `uart0`, `dma0`, `smmu0` (with `ARM_SMMUv3BusController`), and `npu0` registered at both `sysbus <0x0A100000, 0x0A101FFF>` and `smmu0` (`Stream: 0, SecurityState: NonSecure`).
- `DDR[0x80000000] = 0xDEADBEEF`, `DDR[0xBFFFFFFC] = 0xCAFEBABE`
- `GIC_TYPER = 0xF848043E`, `GIC_IIDR = 0x0000043B`
- `PL330_PERIPH_ID0 = 0x00000030`, `PL330_PERIPH_ID1 = 0x00000013`, `PL330_PCELL_ID0 = 0x0000000D`
- `SMMU_IDR0 = 0x0144100E`, `SMMU_IDR1 = 0x00E73808`, `SMMU_IIDR = 0x0000043B`
- `NPU_ID = 0x20007001`, `NPU_STATUS = 0x00000000`, `NPU_CONFIG = 0x20000118`
- Both `firmware/build/boot.elf` and raw `firmware/build/boot.bin` (loaded at `0x0000_0000`) print `"hello, world"` on `uart0`, keep `cpu1` halted (`IsHalted: True`), and park `cpu0` cleanly at PC `0x34`.
- `scripts/boot_multistage.resc` verified loading a sample `bl2_bin` payload at `0x8000_0000` (`0x12345678`, `0xDEADBEEF`) while keeping `cpu0` entry at `0x0000_0000`, starting the GDB server, printing `"hello, world"`, and halting at `0x34`.

### 9.7 Optional Robot Framework Test Suite
A Robot Framework test suite is provided at `tests/boot_hello.robot`. To run it with `renode-test`, first install Renode's Python test requirements:
```bash
pip install -r <renode-install-dir>/tests/requirements.txt
renode-test tests/boot_hello.robot
```

---

## 10. Scope & Deployment Note

This SoC is a **functional virtual platform** for Renode. The included SRAM bootcode intentionally stops after printing `"hello, world"` and halting—leaving `ddr`, `dma0`, `smmu0`, `npu0`, and `cpu1` initialized at reset and ready for custom multi-stage bootloader and Linux bring-up. Because Renode models implement register-level behavior in C# rather than synthesizable RTL, this platform cannot be synthesized directly to an FPGA bitstream.
