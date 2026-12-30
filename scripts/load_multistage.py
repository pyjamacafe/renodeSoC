# Helper invoked by scripts/boot_multistage.resc inside Renode's IronPython monitor.
# Reads optional monitor variables and loads DDR payloads, DTB, symbol ELFs, and Stage 0.

def _get_var(name):
    try:
        val = monitor.GetVariable(name)
    except Exception:
        return ""
    if val is None:
        return ""
    s = str(val).strip()
    if s in ('""', "''"):
        return ""
    return s

def _fmt_path(p):
    return p if p.startswith("@") else "@" + p

# 1. Load optional DDR binary payloads
for var, addr_var in [
    ("bl2_bin", "bl2_addr"),
    ("bl31_bin", "bl31_addr"),
    ("bl33_bin", "bl33_addr"),
    ("kernel_img", "kernel_addr"),
    ("initrd", "initrd_addr"),
]:
    path = _get_var(var)
    if path:
        addr = _get_var(addr_var)
        monitor.Parse("sysbus LoadBinary " + _fmt_path(path) + " " + addr)

# 2. Load optional Flattened Device Tree (DTB) with bootargs
dtb = _get_var("dtb")
if dtb:
    dtb_addr = _get_var("dtb_addr")
    bootargs = _get_var("bootargs").replace('"', '\\"')
    monitor.Parse('sysbus LoadFdt ' + _fmt_path(dtb) + ' ' + dtb_addr + ' "' + bootargs + '" false')

# 3. Load optional symbol-only ELF files (never overwrite PC)
for sym_var in ["bl2_elf", "bl31_elf", "bl33_elf", "vmlinux"]:
    sym_path = _get_var(sym_var)
    if sym_path:
        monitor.Parse("sysbus LoadSymbolsFrom " + _fmt_path(sym_path))

# 4. Load Stage 0 last so cpu0 PC always starts at the SRAM reset vector
stage0_bin = _get_var("stage0_bin")
stage0_elf = _get_var("stage0_elf")
sram_addr = _get_var("sram_addr")
if stage0_bin:
    monitor.Parse("sysbus LoadBinary " + _fmt_path(stage0_bin) + " " + sram_addr)
    monitor.Parse("cpu0 PC " + sram_addr)
elif stage0_elf:
    monitor.Parse("sysbus LoadELF " + _fmt_path(stage0_elf))
