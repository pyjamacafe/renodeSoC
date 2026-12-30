*** Variables ***
${PLATFORM}             ${CURDIR}/../platform/a78_npu_soc.repl
${BOOT_ELF}             ${CURDIR}/../firmware/build/boot.elf
${BOOT_BIN}             ${CURDIR}/../firmware/build/boot.bin

*** Keywords ***
Create SoC Machine
    Execute Command     mach create "A78-NPU-SoC"
    Execute Command     machine LoadPlatformDescription @${PLATFORM}
    Create Log Tester   1
    Create Terminal Tester  sysbus.uart0

*** Test Cases ***
Should Enumerate All SoC IPs Including NPU Behind SMMUv3
    Create SoC Machine
    ${peripherals}=     Execute Command  peripherals
    Should Contain      ${peripherals}  cpu0 (ARMv8A)
    Should Contain      ${peripherals}  cpu1 (ARMv8A)
    Should Contain      ${peripherals}  gic (ARM_GenericInterruptController)
    Should Contain      ${peripherals}  timer0 (ARM_GenericTimer)
    Should Contain      ${peripherals}  timer1 (ARM_GenericTimer)
    Should Contain      ${peripherals}  sram (MappedMemory)
    Should Contain      ${peripherals}  ddr (MappedMemory)
    Should Contain      ${peripherals}  uart0 (PL011)
    Should Contain      ${peripherals}  dma0 (PL330_DMA)
    Should Contain      ${peripherals}  smmu0 (ARM_SMMUv3)
    Should Contain      ${peripherals}  npu0 (ARM_EthosU85)
    Should Contain      ${peripherals}  Stream: 0

Should Pass Peripheral Register And DDR Sanity Checks
    Create SoC Machine
    Execute Command     sysbus WriteDoubleWord 0x80000000 0xDEADBEEF
    Execute Command     sysbus WriteDoubleWord 0xBFFFFFFC 0xCAFEBABE
    ${ddr_lo}=          Execute Command  sysbus ReadDoubleWord 0x80000000
    ${ddr_hi}=          Execute Command  sysbus ReadDoubleWord 0xBFFFFFFC
    Should Be Equal As Integers  ${ddr_lo}  0xDEADBEEF
    Should Be Equal As Integers  ${ddr_hi}  0xCAFEBABE

    ${gic_typer}=       Execute Command  sysbus ReadDoubleWord 0x08000004 cpu0
    Should Not Be Equal As Integers  ${gic_typer}  0

    ${dma_pid0}=        Execute Command  sysbus ReadDoubleWord 0x09100FE0
    Should Be Equal As Integers  ${dma_pid0}  0x30

    ${smmu_idr0}=       Execute Command  sysbus ReadDoubleWord 0x0A000000
    Should Not Be Equal As Integers  ${smmu_idr0}  0

    ${npu_id}=          Execute Command  sysbus ReadDoubleWord 0x0A100000
    Should Not Be Equal As Integers  ${npu_id}  0

Should Boot ELF From SRAM And Print Hello World
    Create SoC Machine
    Execute Command     cpu1 IsHalted true
    Execute Command     cpu0 IsHalted false
    Execute Command     sysbus LoadELF @${BOOT_ELF}
    Wait For Line On Uart  hello, world  timeout=5
    ${cpu1_halted}=     Execute Command  cpu1 IsHalted
    Should Contain      ${cpu1_halted}  True

Should Boot Raw Binary From SRAM And Print Hello World
    Create SoC Machine
    Execute Command     cpu1 IsHalted true
    Execute Command     cpu0 IsHalted false
    Execute Command     sysbus LoadBinary @${BOOT_BIN} 0x00000000
    Wait For Line On Uart  hello, world  timeout=5
