# RV32I Doom SoC for the Arty S7-50

Your 5-stage pipeline, extended into a small system-on-chip:

* **DDR3L 256 MB** through the Xilinx MIG (650 MT/s, 4:1, native 128-bit port)
* **16 KB I-cache + 16 KB D-cache** in block RAM (direct-mapped, write-back)
* **2-cycle instruction fetch, 2-cycle load, 2-cycle store** on every cache hit
  and on every boot-ROM / MMIO / framebuffer access
* **VGA** 640x480@60 through a Digilent Pmod VGA, showing a 320x200 8-bit
  framebuffer (Doom's native format) doubled to 640x400
* **Buttons** BTN0-BTN3 with debouncing, press/release **interrupts**
* UART boot loader, microsecond/millisecond timers, LEDs
* Machine-mode CSRs + `mret` + external interrupt in the CPU

```
rtl/cpu      CPU (datapath.v, main_decoder.v, riscv_cpu.v changed; the rest is yours, unchanged)
rtl/mem      cache.v, mem_arbiter.v, mig_bridge.v (CDC + MIG app port), boot_rom.v, bram_be.v
rtl/periph   mmio_regs.v, uart.v, button_irq.v, framebuffer.v, vga_display.v
rtl/top      soc_core.v (everything but clocks + MIG), fpga_top.v (board top)
constraints  doom_soc.xdc
scripts      setup_project.tcl (adds files, creates clk_wiz_0 and mig_7series_0)
sim          tb_soc.v (+ behavioural MIG model), tb_vga.v, run_cvc.sh
sw/boot      boot ROM loader (boot.hex is already built)
sw/test      self test + button/VGA demo (test_rom.hex, demo.bin already built)
sw/doom      doomgeneric platform layer, newlib syscalls, linker script, Makefile
sw/tools     load.py - sends programs / the WAD over the USB-UART
```

## About "2 cycles per access"

The DDR3 itself cannot answer in 2 CPU cycles: one MIG read goes command →
DDR3 (CAS latency, PHY) → read FIFO, roughly 25-30 `ui_clk` cycles, plus the
clock-domain crossing. And the 16-bit bus does not mean two transfers: with
burst length 8 and the 4:1 PHY, one MIG command already moves
16 bit × 8 beats = **128 bits**, which is exactly one cache line.

So the design meets the 2-cycle target the way real CPUs do, with caches:

| access | CPU cycles |
|---|---|
| fetch / load / store that hits the cache | **2** |
| boot ROM, MMIO, framebuffer, palette | **2** |
| cache miss (clean line) | ~2 + one 128-bit DDR3 read (≈ 40-60) |
| cache miss (dirty line) | + one 128-bit DDR3 write first |

The pipeline freezes while either port waits; the I-fetch and the data access
of the instruction in the memory stage overlap, so a load/store hit adds no
cycles on top of the fetch.

## Clocks

| clock | source | used by |
|---|---|---|
| 100 MHz `clk_cpu` | CLK12MHZ → clk_wiz_0 | CPU, caches, MMIO |
| 200 MHz `clk_ref` | clk_wiz_0 | MIG IDELAYCTRL |
| 25 MHz `clk_vga` | clk_wiz_0 | VGA pixel clock |
| 325 MHz (650 MT/s) | CLK100MHZ (R2) → MIG MMCM | DDR3L |
| 81.25 MHz `ui_clk` | MIG | MIG app interface, bridge |

## Address map

| address | size | what |
|---|---|---|
| `0x0000_0000` | 16 KB | boot ROM (BRAM), reset vector |
| `0x1000_0000` | | MMIO registers (flip-flops) |
| `0x1000_1000` | 1 KB | palette, 256 × `0x00RRGGBB` (LUT RAM) |
| `0x2000_0000` | 64 000 B | framebuffer 320×200, 1 byte/pixel (BRAM, dual-port) |
| `0x8000_0000` | 256 MB | DDR3L, cached |

MMIO (`0x1000_0000` + offset):

| off | name | |
|---|---|---|
| 0x000 | UART_DATA | W: send byte, R: pop received byte |
| 0x004 | UART_STATUS | bit0 rx available, bit1 tx ready |
| 0x010 | BTN_STATE | debounced BTN3..0 |
| 0x014 | IRQ_PENDING | [3:0] press, [7:4] release (write 1 to clear), [8] UART rx |
| 0x018 | IRQ_ENABLE | same layout; `irq = |(pending & enable)` → mip.MEIP |
| 0x020 | TIMER_US | microseconds since reset |
| 0x024 | TIMER_MS | milliseconds since reset |
| 0x030 | VGA_STATUS | bit0 = vertical blank |
| 0x034 | VGA_FRAME | frame counter |
| 0x040 | LED | LD0-LD3 |

The framebuffer had to go in BRAM: 64 KB in LUT RAM would use most of the
XC7S50's LUTs. Block RAM is true dual-port, so the CPU and the monitor both
access it every cycle with no arbitration. The palette (read every pixel) is
LUT RAM and the button/interrupt registers are flip-flops.

## Board wiring

* **Pmod VGA**: J1 → Pmod **JB**, J2 → Pmod **JC**
* **BTN0** forward, **BTN1** back, **BTN2** turn left, **BTN3** turn right
* **Reset**: the red RESET button (BTN0 is a game button now)
* LD3 lights when DDR3 calibration completes (until software writes the LEDs);
  LD0 = boot ROM waiting for the loader

## Vivado setup

1. Install the Digilent board files and set the project board to Arty S7-50.
2. In the Tcl console: `cd <path>/doom_soc` then `source scripts/setup_project.tcl`.
   It disables `pl_riscv_cpu.v`, `instr_mem.v`, `data_mem.v`, `top.v`, … ,
   adds the new sources, creates `clk_wiz_0` and creates `mig_7series_0`
   from the board preset, switched to the native interface.
3. If the script prints that the MIG needs a manual step, re-customize
   `mig_7series_0` with these settings:
   * DDR3 SDRAM, clock period **3077 ps (325 MHz)**, PHY ratio **4:1**
   * part **MT41K128M16XX-15E**, 1.35 V, 16-bit, data mask on, **ordering Strict**
   * **AXI4 interface unchecked** (native)
   * input clock period 10000 ps (100 MHz), system clock **single-ended** on R2,
     reference clock **No Buffer**, system reset **active low**
   * internal Vref on, **XADC instantiation enabled**
   * pin-out: the Digilent board preset
4. Compare the MIG port list with the instance in `rtl/top/fpga_top.v`.
   If your MIG has no `ddr3_cs_n`, delete that port in both places.
5. Synthesize, implement, write bitstream.

## Simulation

The self test (`sw/test/test.c`) checks ALU, framebuffer, timers, CSRs, 64 KB
of DDR traffic with evictions and write-backs, byte/half-word lanes and the
button interrupt, while the testbench fires ~7 500 button interrupts during
the run. It passes in all three modes:

| mode | what runs |
|---|---|
| default | self test from the boot ROM |
| `DDRBOOT` | self test from DDR3, through the I-cache |
| `BOOTLOADER` | real boot ROM; testbench sends the test over the UART, the loader jumps to it |

In Vivado: simulation top `tb_soc`; set the Verilog define (`DDRBOOT` or
`BOOTLOADER`) in the simulation settings if wanted, and run ~25 ms (90 ms for
`BOOTLOADER`). `tb_vga` checks VGA timing, 2× scaling and palette lookup.
Outside Vivado: `sim/run_cvc.sh` (OSS-CVC).

## On the board

```
pip install pyserial
python3 sw/tools/load.py COM5 sw/test/demo.bin --term
```

The demo prints the self-test result (press BTN0 when asked), draws a palette
ramp and a white square you move with the buttons.

### Doom

```
git clone https://github.com/ozkl/doomgeneric
cd doom_soc/sw/doom
make DOOMGENERIC=<path>/doomgeneric/doomgeneric      # needs riscv-none-elf-gcc (xPack) with newlib
python3 ../tools/load.py COM5 doom.bin --wad doom1.wad --term
```

The WAD (4 MB shareware `doom1.wad`) takes about 45 s at 1 Mbaud. In the
terminal: Enter / Esc / y for menus, space = fire, e = use, digits = weapons.

## Known limits and next steps

* The CPU stays RV32I: multiply/divide are libgcc software routines
  (the Makefile builds with `-march=rv32i_zicsr` and links `-lgcc`), so the
  frame rate will be low. Doom still runs correctly.
* With a 2-cycle fetch the best case is 0.5 instructions per cycle. A
  pipelined cache read (address in fetch, compare in decode) would get to ~1.
* Timing at 100 MHz: the cache hit signal now drives the stall of every
  pipeline register. If it fails timing, run `clk_cpu` at a lower frequency
  (change `clk_out1` and `CLK_HZ` in `fpga_top.v`); the UART divider and
  timers follow `CLK_HZ`.
* Only four buttons: fire/use come from the UART until you add more
  (another Pmod, for example).
* The MIG Tcl step and the board build are untested here (no Vivado in this
  environment); the RTL is verified in simulation with a behavioural MIG.
