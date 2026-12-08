## doom_soc.xdc - Arty S7-50 constraints for fpga_top
## DDR3L pins are NOT listed here: they come from the MIG IP's own constraints
## (generated from the Digilent board preset).

## ---------------- Clocks ----------------
set_property -dict { PACKAGE_PIN F14 IOSTANDARD LVCMOS33 } [get_ports { CLK12MHZ }];
create_clock -add -name sys_clk12 -period 83.333 -waveform {0 41.667} [get_ports { CLK12MHZ }];

## 100 MHz oscillator sits in the DDR bank (34) and feeds the MIG directly
set_property -dict { PACKAGE_PIN R2 IOSTANDARD SSTL135 } [get_ports { CLK100MHZ }];

## ---------------- Reset (red RESET button, active low) ----------------
set_property -dict { PACKAGE_PIN C18 IOSTANDARD LVCMOS33 } [get_ports { ck_rst }];

## ---------------- Buttons (game input) ----------------
set_property -dict { PACKAGE_PIN G15 IOSTANDARD LVCMOS33 } [get_ports { btn[0] }];
set_property -dict { PACKAGE_PIN K16 IOSTANDARD LVCMOS33 } [get_ports { btn[1] }];
set_property -dict { PACKAGE_PIN J16 IOSTANDARD LVCMOS33 } [get_ports { btn[2] }];
set_property -dict { PACKAGE_PIN H13 IOSTANDARD LVCMOS33 } [get_ports { btn[3] }];

## ---------------- LEDs ----------------
set_property -dict { PACKAGE_PIN E18 IOSTANDARD LVCMOS33 } [get_ports { led[0] }];
set_property -dict { PACKAGE_PIN F13 IOSTANDARD LVCMOS33 } [get_ports { led[1] }];
set_property -dict { PACKAGE_PIN E13 IOSTANDARD LVCMOS33 } [get_ports { led[2] }];
set_property -dict { PACKAGE_PIN H15 IOSTANDARD LVCMOS33 } [get_ports { led[3] }];

## ---------------- USB-UART ----------------
set_property -dict { PACKAGE_PIN R12 IOSTANDARD LVCMOS33 } [get_ports { uart_rxd_out }];
set_property -dict { PACKAGE_PIN V12 IOSTANDARD LVCMOS33 } [get_ports { uart_txd_in }];

## ---------------- VGA: resistor network on Pmod pins (no Pmod VGA board) ----------------
## bit [3] of each colour = MSB. Pins as given in the user's earlier project XDC.
## Red -> Pmod JA pins 1-4
set_property -dict { PACKAGE_PIN L17 IOSTANDARD LVCMOS33 } [get_ports { vga_r[0] }]; # JA1
set_property -dict { PACKAGE_PIN L18 IOSTANDARD LVCMOS33 } [get_ports { vga_r[1] }]; # JA2
set_property -dict { PACKAGE_PIN M14 IOSTANDARD LVCMOS33 } [get_ports { vga_r[2] }]; # JA3
set_property -dict { PACKAGE_PIN N14 IOSTANDARD LVCMOS33 } [get_ports { vga_r[3] }]; # JA4
## Green -> Pmod JB pins 1-4
set_property -dict { PACKAGE_PIN P17 IOSTANDARD LVCMOS33 } [get_ports { vga_g[0] }]; # JB1
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { vga_g[1] }]; # JB2
set_property -dict { PACKAGE_PIN R18 IOSTANDARD LVCMOS33 } [get_ports { vga_g[2] }]; # JB3
set_property -dict { PACKAGE_PIN T18 IOSTANDARD LVCMOS33 } [get_ports { vga_g[3] }]; # JB4
## Blue -> Pmod JC pins 1-4
set_property -dict { PACKAGE_PIN U15 IOSTANDARD LVCMOS33 } [get_ports { vga_b[0] }]; # JC1
set_property -dict { PACKAGE_PIN V16 IOSTANDARD LVCMOS33 } [get_ports { vga_b[1] }]; # JC2
set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports { vga_b[2] }]; # JC3
set_property -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports { vga_b[3] }]; # JC4
## Sync -> Pmod JD pins 1-2
set_property -dict { PACKAGE_PIN V15 IOSTANDARD LVCMOS33 } [get_ports { vga_hs }]; # JD1
set_property -dict { PACKAGE_PIN U12 IOSTANDARD LVCMOS33 } [get_ports { vga_vs }]; # JD2
set_property SLEW FAST [get_ports { vga_r[*] vga_g[*] vga_b[*] vga_hs vga_vs }];

## ---------------- Clock-domain crossings ----------------
## clk_cpu (100 MHz) <-> ui_clk (81.25 MHz): toggle handshake, payload held stable
## clk_cpu <-> clk_vga (25 MHz): vblank synchroniser, palette LUT-RAM read
set clk_cpu [get_clocks -of_objects [get_pins clkgen/clk_out1]]
set clk_vga [get_clocks -of_objects [get_pins clkgen/clk_out3]]
set clk_ui  [get_clocks -of_objects [get_pins mig/ui_clk]]

set_max_delay -datapath_only -from $clk_cpu -to $clk_ui  10.000
set_max_delay -datapath_only -from $clk_ui  -to $clk_cpu 10.000
set_max_delay -datapath_only -from $clk_cpu -to $clk_vga 10.000
set_max_delay -datapath_only -from $clk_vga -to $clk_cpu 10.000

## asynchronous resets / calibration flag into the synchronisers
set_false_path -to [get_pins -hierarchical -filter {NAME =~ *rst_cpu_sync_reg*/PRE}]
set_false_path -to [get_pins -hierarchical -filter {NAME =~ *rst_vga_sync_reg*/PRE}]

## ---------------- Configuration ----------------
set_property CONFIG_VOLTAGE 3.3 [current_design];
set_property CFGBVS VCCO [current_design];
set_property BITSTREAM.CONFIG.CONFIGRATE 50 [current_design];
set_property BITSTREAM.CONFIG.SPI_BUSWIDTH 4 [current_design];
set_property CONFIG_MODE SPIx4 [current_design];
set_property INTERNAL_VREF 0.675 [get_iobanks 34];
