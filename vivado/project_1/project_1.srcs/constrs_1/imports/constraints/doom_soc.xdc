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

## ---------------- Pmod VGA: J1 -> Pmod JB, J2 -> Pmod JC ----------------
## JB: pins 1-4 = R0..R3, pins 7-10 = B0..B3
set_property -dict { PACKAGE_PIN P17 IOSTANDARD LVCMOS33 } [get_ports { jb[0] }];
set_property -dict { PACKAGE_PIN P18 IOSTANDARD LVCMOS33 } [get_ports { jb[1] }];
set_property -dict { PACKAGE_PIN R18 IOSTANDARD LVCMOS33 } [get_ports { jb[2] }];
set_property -dict { PACKAGE_PIN T18 IOSTANDARD LVCMOS33 } [get_ports { jb[3] }];
set_property -dict { PACKAGE_PIN P14 IOSTANDARD LVCMOS33 } [get_ports { jb[4] }];
set_property -dict { PACKAGE_PIN P15 IOSTANDARD LVCMOS33 } [get_ports { jb[5] }];
set_property -dict { PACKAGE_PIN N15 IOSTANDARD LVCMOS33 } [get_ports { jb[6] }];
set_property -dict { PACKAGE_PIN P16 IOSTANDARD LVCMOS33 } [get_ports { jb[7] }];
## JC: pins 1-4 = G0..G3, pin 7 = HS, pin 8 = VS
set_property -dict { PACKAGE_PIN U15 IOSTANDARD LVCMOS33 } [get_ports { jc[0] }];
set_property -dict { PACKAGE_PIN V16 IOSTANDARD LVCMOS33 } [get_ports { jc[1] }];
set_property -dict { PACKAGE_PIN U17 IOSTANDARD LVCMOS33 } [get_ports { jc[2] }];
set_property -dict { PACKAGE_PIN U18 IOSTANDARD LVCMOS33 } [get_ports { jc[3] }];
set_property -dict { PACKAGE_PIN U16 IOSTANDARD LVCMOS33 } [get_ports { jc[4] }];
set_property -dict { PACKAGE_PIN P13 IOSTANDARD LVCMOS33 } [get_ports { jc[5] }];
set_property SLEW FAST [get_ports { jb[*] jc[*] }];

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
