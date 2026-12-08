<div align="center">

# 🔥 Doom SoC on the Arty S7

**A home-built RV32I RISC-V system-on-chip that runs DOOM on a Digilent Arty S7 FPGA board**

5-stage pipelined CPU · 16 KB I/D caches · 256 MB DDR3L · VGA output · button interrupts · UART boot loader

![FPGA](https://img.shields.io/badge/FPGA-Xilinx%20Spartan--7-red)
![Board](https://img.shields.io/badge/board-Arty%20S7--25-blue)
![ISA](https://img.shields.io/badge/ISA-RV32I%20%2B%20Zicsr-orange)
![HDL](https://img.shields.io/badge/HDL-Verilog-informational)
![Tools](https://img.shields.io/badge/Vivado-2023.2-lightgrey)

</div>

---

## Contents

- [Overview](#overview)
- [Features](#features)
- [Repository layout](#repository-layout)
- [Architecture](#architecture)
- [What you need](#what-you-need)
- [Quick start: run Doom on the board](#quick-start-run-doom-on-the-board)
- [Building from source](#building-from-source)
- [Simulation](#simulation)
- [Controls](#controls)
- [Memory map](#memory-map)
- [Resource use and timing](#resource-use-and-timing)
- [Known limits](#known-limits)
- [Credits and licences](#credits-and-licences)

---

## Overview

This project takes a hand-written 5-stage RISC-V CPU and grows it into a full system that can run **[doomgeneric](https://github.com/ozkl/doomgeneric)**, a portable version of id Software's DOOM.

The CPU fetches code from DDR3 memory through caches. It draws Doom's 320 × 200 8-bit frames into a block-RAM framebuffer, which the VGA controller shows on a monitor in real time. Programs and the game data (WAD) are loaded over the board's USB-UART by a small boot ROM.

> **Detailed design notes** (cache timing, clocking, MIG settings, the self-test suite) are in [`doom_soc/README.md`](doom_soc/README.md). This page gives an overview and getting-started guide.

## Features

| Block | Details |
|---|---|
| **CPU** | RV32I, 5-stage pipeline, machine-mode CSRs, `mret`, external interrupt |
| **Caches** | 16 KB instruction + 16 KB data, direct-mapped, write-back, 128-bit lines, **2-cycle hit** |
| **Main memory** | 256 MB DDR3L through the Xilinx MIG (650 MT/s, 4:1 PHY, native 128-bit port) |
| **Video** | VGA 640 × 480 @ 60 Hz, 12-bit colour (4:4:4), 320 × 200 framebuffer scaled 2×, 256-entry palette |
| **Input** | 4 debounced buttons with press **and** release interrupts, plus UART keyboard |
| **Boot** | Boot ROM that receives a program and WAD over UART at 1 Mbaud, with checksums |
| **Timers** | Free-running microsecond and millisecond counters |
| **Clocks** | CPU 100 MHz, VGA 25 MHz, MIG reference 200 MHz, DDR3 325 MHz |

## Repository layout

```
doom_soc_arty_s7/
├── doom_soc/                  ← the SoC: hardware + software
│   ├── rtl/
│   │   ├── cpu/               RV32I pipeline (datapath, decoders, ALU, register file)
│   │   ├── mem/               caches, memory arbiter, MIG bridge (CDC), boot ROM, BRAM
│   │   ├── periph/            UART, buttons/IRQ, MMIO registers, framebuffer, VGA
│   │   └── top/               soc_core.v (the SoC) and fpga_top.v (board wrapper)
│   ├── constraints/           doom_soc.xdc: pin-out and timing constraints
│   ├── scripts/               setup_project.tcl, MIG pin/configuration file
│   ├── sim/                   testbenches (tb_soc.v, tb_vga.v) and OSS-CVC script
│   └── sw/
│       ├── boot/              boot ROM loader (boot.hex prebuilt)
│       ├── test/              self-test + button/VGA demo (prebuilt)
│       ├── doom/              doomgeneric platform layer, syscalls, linker script, Makefile
│       ├── common/            soc.h register map, small libgcc helpers
│       └── tools/load.py      PC-side loader / terminal
├── doomgeneric/               Doom engine source (ozkl/doomgeneric) + doom1.wad (shareware)
└── vivado/
    ├── arty_final/            ← the main Vivado project (includes the built bitstream)
    ├── arty/                  earlier project
    └── project_1/             earlier project
```

## Architecture

```mermaid
flowchart LR
    subgraph CPU_DOMAIN["clk_cpu · 100 MHz"]
        CPU["RV32I CPU<br/>5-stage pipeline"]
        IC["I-cache<br/>16 KB"]
        DC["D-cache<br/>16 KB"]
        ROM["Boot ROM<br/>16 KB"]
        MMIO["MMIO<br/>UART · buttons · timers · LEDs"]
        PAL["Palette<br/>256 × RGB"]
        ARB["Memory arbiter"]
        CPU --> IC
        CPU --> DC
        CPU --> ROM
        CPU --> MMIO
        CPU --> PAL
        IC --> ARB
        DC --> ARB
    end

    FB[("Framebuffer<br/>320×200 · dual-port BRAM")]
    CPU --> FB

    subgraph UI_DOMAIN["ui_clk · 81.25 MHz"]
        BR["MIG bridge<br/>(clock crossing)"]
        MIG["Xilinx MIG"]
        BR --> MIG
    end
    ARB --> BR
    MIG --> DDR[("DDR3L<br/>256 MB")]

    subgraph VGA_DOMAIN["clk_vga · 25 MHz"]
        VGA["VGA timing<br/>640×480 @ 60 Hz"]
    end
    FB --> VGA
    PAL --> VGA
    VGA --> MON["Monitor"]

    PC["PC<br/>load.py"] <-->|"USB-UART<br/>1 Mbaud"| MMIO
    BTN["BTN0–3"] -->|"interrupts"| MMIO
```

**Why caches?** One DDR3 read takes about 25–30 MIG clock cycles plus the clock crossing. One MIG burst moves 16 bits × 8 beats = 128 bits, which is exactly one cache line. With the caches, every hit, and every boot-ROM, MMIO or framebuffer access, finishes in 2 CPU cycles. A miss costs about 40–60 cycles.

## What you need

**Hardware**
- Digilent **Arty S7-25** board (Spartan-7 `xc7s25csga324-1`). The checked-in project targets the S7-25; to use an S7-50, change the part and regenerate the IP.
- A VGA monitor and a **4-bit-per-colour resistor-ladder VGA connection** on Pmods JA–JD (see [wiring](#vga-wiring))
- Micro-USB cable (power, JTAG programming and UART)

**Software**
- **Vivado 2023.2** (or newer) with the Digilent board files
- **Python 3** with `pyserial`: `pip install pyserial`
- Only to rebuild the software: a bare-metal RISC-V GCC with newlib, for example [xPack `riscv-none-elf-gcc`](https://xpack-dev-tools.github.io/riscv-none-elf-gcc-xpack/)

### VGA wiring

The design drives VGA through a home-made resistor network on the Pmod headers (bit 3 of each colour is the MSB):

| Signal | Pmod pins |
|---|---|
| Red `vga_r[0..3]` | JA1 – JA4 |
| Green `vga_g[0..3]` | JB1 – JB4 |
| Blue `vga_b[0..3]` | JC1 – JC4 |
| H-sync / V-sync | JD1 / JD2 |

## Quick start: run Doom on the board

Prebuilt files are included, so you can try it without building anything.

**1. Program the FPGA.** Open the Vivado Hardware Manager, connect to the board and program it with:

```
vivado/arty_final/arty_final.runs/impl_1/fpga_top.bit
```

LD3 lights once DDR3 calibration is complete. LD0 means the boot ROM is waiting for the loader.

**2. Load Doom and the WAD over UART.** Use your board's serial port (`COMx` on Windows, `/dev/ttyUSBx` on Linux):

```bash
pip install pyserial
cd doom_soc/sw
python3 tools/load.py COM5 doom/doom.bin --wad ../../doomgeneric/doomgeneric/doom1.wad --term
```

The 4 MB WAD takes about 45 s at 1 Mbaud. When it finishes, Doom starts and the terminal stays open for keyboard input.

> **Tip:** to check the board without Doom, load the demo instead:
> `python3 tools/load.py COM5 test/demo.bin --term`. It runs the self-test, draws a palette ramp and lets you move a square with the buttons.

If the loader says it is not talking to the boot ROM, press the red **RESET** button and run it again.

## Building from source

### FPGA bitstream

**Option A: open the existing project.** Open `vivado/arty_final/arty_final.xpr` in Vivado. It reads the RTL straight from `doom_soc/`. Run **Generate Bitstream**.

**Option B: build a fresh project.**

1. Install the Digilent board files and create a project for the Arty S7.
2. In the Vivado Tcl console:
   ```tcl
   cd <repo>/doom_soc
   source scripts/setup_project.tcl
   ```
   This adds all sources and creates `clk_wiz_0` and `mig_7series_0`.
3. If the script asks for a manual MIG step, follow the MIG settings in [`doom_soc/README.md`](doom_soc/README.md#vivado-setup).
4. Synthesise, implement, write the bitstream.

### Doom binary

The Makefile already points at the `doomgeneric/` folder in this repo:

```bash
cd doom_soc/sw/doom
make                       # needs riscv-none-elf-gcc on PATH → produces doom.bin
```

Built with `-march=rv32i_zicsr -mabi=ilp32`. Multiply and divide come from libgcc in software.

## Simulation

The SoC is verified with a behavioural DDR3/MIG model. In Vivado, set the simulation top to `tb_soc` and run about 25 ms. Outside Vivado, use `doom_soc/sim/run_cvc.sh` (OSS-CVC).

| Mode (Verilog define) | What runs |
|---|---|
| *(none)* | self-test from the boot ROM |
| `DDRBOOT` | self-test from DDR3 through the I-cache |
| `BOOTLOADER` | real boot ROM; the testbench sends the test over UART (run about 90 ms) |

The self-test covers the ALU, framebuffer, timers, CSRs, 64 KB of DDR traffic with evictions and write-backs, byte/half-word lanes, and about 7,500 button interrupts. `tb_vga` checks VGA timing, 2× scaling and palette lookup.

## Controls

| Board button | Action | | Terminal key | Action |
|---|---|---|---|---|
| **BTN0** | forward | | `Enter` / `Esc` | menu select / back |
| **BTN1** | back | | `space` | fire |
| **BTN2** | turn left | | `e` | use / open |
| **BTN3** | turn right | | `w` `a` `s` `d` | move / turn |
| **RESET** (red) | reset CPU | | `y` / `n`, `Tab`, `1`–`7` | confirm, map, weapons |

## Memory map

| Address | Size | Contents |
|---|---|---|
| `0x0000_0000` | 16 KB | Boot ROM (BRAM), reset vector |
| `0x1000_0000` | — | MMIO registers |
| `0x1000_1000` | 1 KB | Palette, 256 × `0x00RRGGBB` |
| `0x2000_0000` | 64,000 B | Framebuffer 320 × 200, 1 byte per pixel |
| `0x8000_0000` | 256 MB | DDR3L (cached). Programs load here |
| `0x8800_0000` | — | WAD load address |

<details>
<summary><b>MMIO registers</b> (<code>0x1000_0000</code> + offset)</summary>

| Offset | Name | Description |
|---|---|---|
| `0x000` | `UART_DATA` | write: send byte · read: pop received byte |
| `0x004` | `UART_STATUS` | bit 0 RX available · bit 1 TX ready |
| `0x010` | `BTN_STATE` | debounced BTN3..0 |
| `0x014` | `IRQ_PENDING` | [3:0] press · [7:4] release · [8] UART RX (write 1 to clear) |
| `0x018` | `IRQ_ENABLE` | same layout; `irq = OR(pending & enable)` → `mip.MEIP` |
| `0x020` | `TIMER_US` | microseconds since reset |
| `0x024` | `TIMER_MS` | milliseconds since reset |
| `0x030` | `VGA_STATUS` | bit 0 = vertical blank |
| `0x034` | `VGA_FRAME` | frame counter |
| `0x040` | `LED` | LD0 – LD3 |

The C definitions are in [`doom_soc/sw/common/soc.h`](doom_soc/sw/common/soc.h).
</details>

## Resource use and timing

From the checked-in `arty_final` implementation on the `xc7s25csga324-1`:

| Resource | Used | Available | % |
|---|---:|---:|---:|
| Slice LUTs | 6,575 | 14,600 | 45 % |
| Slice registers | 5,379 | 29,200 | 18 % |
| Block RAM tiles | 37 | 45 | 82 % |
| DSPs | 0 | 80 | 0 % |
| On-chip power | 0.85 W | | |

> ⚠️ **Timing is not met at 100 MHz** in this build (worst negative slack −7.06 ns). The critical path is the cache-hit signal, which drives the stall of every pipeline register. To close timing, lower `clk_cpu` (`clk_out1` of `clk_wiz_0`) and change `CLK_HZ` in `rtl/top/fpga_top.v` to match. The UART divider and timers follow `CLK_HZ`.

## Known limits

- **RV32I only.** There is no hardware multiply/divide, so libgcc does it in software and the frame rate is low.
- **Up to 0.5 instructions per cycle**, because of the 2-cycle fetch. A pipelined cache lookup would reach about 1.
- **Only four buttons** on the board. Fire, use and the menus come from the UART terminal.
- **No sound.**

## Credits and licences

- **CPU and SoC:** original work in `doom_soc/`.
- **[doomgeneric](https://github.com/ozkl/doomgeneric)** by ozkl, based on Chocolate Doom and id Software's DOOM source, released under the **GNU GPL v2**. See [`doomgeneric/LICENSE`](doomgeneric/LICENSE).
- **`doom1.wad`** is the shareware DOOM episode © id Software. It may be shared only unmodified.
- **Xilinx IP** (MIG, Clocking Wizard) is generated by Vivado under the Xilinx licence.
