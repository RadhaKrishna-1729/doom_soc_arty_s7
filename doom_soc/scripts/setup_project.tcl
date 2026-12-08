# setup_project.tcl - add the Doom SoC to your existing Vivado project (Arty S7-25).
#
# Usage (Vivado Tcl console, with your project open):
#     cd <path to>/doom_soc
#     source scripts/setup_project.tcl
#
# Needs the Digilent board files installed (Arty S7-25) so the MIG can take its
# DDR3L pin-out and timing from the board preset.
#
# Target: Arty S7-25, FPGA XC7S25-CSGA324-1 (same package and pinout as the S7-50).

set root [file normalize [file dirname [info script]]/..]
puts "doom_soc root: $root"

# ---------------------------------------------------------------- board ----
set bp [lindex [get_board_parts -quiet *arty-s7-25*] end]
if {$bp ne ""} {
    set_property board_part $bp [current_project]
    puts "Board part set to $bp"
} else {
    puts "WARNING: Arty S7-25 board files not found. Install Digilent vivado-boards,"
    puts "         or configure the MIG pins by hand (see README)."
    # Without the board files at least make sure the FPGA part is right.
    if {[catch {set_property part xc7s25csga324-1 [current_project]} err]} {
        puts "         Could not set part xc7s25csga324-1: $err"
    } else {
        puts "         Project part set to xc7s25csga324-1."
    }
}

# Sanity check: the project must be on an XC7S25
set cur_part [get_property PART [current_project]]
if {![string match "xc7s25*" $cur_part]} {
    puts "WARNING: project part is $cur_part, expected xc7s25csga324-1 (Arty S7-25)."
}

# -------------------------------------------------------------- sources ----
# Old single-port memory files are replaced by the SoC. Disable them if present.
foreach old {pl_riscv_cpu.v pl_reg_fd.v instr_mem.v data_mem.v reset_ff.v top.v} {
    set f [get_files -quiet */$old]
    if {$f ne ""} { set_property is_enabled false $f; puts "disabled $old" }
}
# Files with the same name as the new ones get removed so the new copies are used
foreach f [glob $root/rtl/*/*.v] {
    set old [get_files -quiet */[file tail $f]]
    if {$old ne ""} { remove_files $old }
}
add_files -norecurse [glob $root/rtl/cpu/*.v $root/rtl/mem/*.v $root/rtl/periph/*.v $root/rtl/top/*.v]
add_files -norecurse $root/sw/boot/boot.hex
set_property file_type {Memory Initialization Files} [get_files */boot.hex]
add_files -fileset constrs_1 -norecurse $root/constraints/doom_soc.xdc
set_property top fpga_top [current_fileset]

# Simulation
add_files -fileset sim_1 -norecurse [glob $root/sim/*.v]
add_files -fileset sim_1 -norecurse [glob $root/sw/test/*.hex] $root/sim/boot_jump.hex
set_property top tb_soc [get_filesets sim_1]

# ------------------------------------------------------------ clock wizard --
if {[get_ips -quiet clk_wiz_0] eq ""} {
    create_ip -name clk_wiz -vendor xilinx.com -library ip -module_name clk_wiz_0
}
set_property -dict [list \
    CONFIG.PRIM_IN_FREQ {12.000} \
    CONFIG.PRIM_SOURCE {Single_ended_clock_capable_pin} \
    CONFIG.CLKOUT2_USED {true} \
    CONFIG.CLKOUT3_USED {true} \
    CONFIG.CLKOUT1_REQUESTED_OUT_FREQ {100.000} \
    CONFIG.CLKOUT2_REQUESTED_OUT_FREQ {200.000} \
    CONFIG.CLKOUT3_REQUESTED_OUT_FREQ {25.000} \
    CONFIG.USE_RESET {true} \
    CONFIG.RESET_TYPE {ACTIVE_HIGH} \
    CONFIG.USE_LOCKED {true} \
] [get_ips clk_wiz_0]
# NOTE: the XC7S25 has only 3 clock management tiles. The MIG uses one and
# clk_wiz_0 uses one, so one is left. Do not add more MMCM/PLL primitives
# without checking the utilization report.
#
# If CPU timing at 100 MHz fails, lower CLKOUT1_REQUESTED_OUT_FREQ here
# (e.g. 80.000 or 66.667) and change CLK_HZ in rtl/top/fpga_top.v to match.

# --------------------------------------------------------------------- MIG --
# Start from the Digilent board preset (correct pins, 325 MHz / 650 MT/s, x16
# MT41K128M16), then switch it to the native interface, strict ordering and
# XADC enabled, which is what rtl/mem/mig_bridge.v expects.
if {[get_ips -quiet mig_7series_0] eq ""} {
    create_ip -name mig_7series -vendor xilinx.com -library ip -module_name mig_7series_0
}
set mig_ok 0
if {$bp ne ""} {
    if {[catch {set_property CONFIG.BOARD_MIG_PARAM {ddr3_sdram} [get_ips mig_7series_0]} err]} {
        puts "MIG board preset failed: $err"
    } else {
        set ipdir [get_property IP_DIR [get_ips mig_7series_0]]
        set prjs [glob -nocomplain $ipdir/*.prj $ipdir/*/*.prj]
        if {[llength $prjs] > 0} {
            set fh [open [lindex $prjs 0] r]; set txt [read $fh]; close $fh
            # native interface instead of AXI
            regsub -all {<PortInterface>AXI</PortInterface>}  $txt {<PortInterface>NATIVE</PortInterface>} txt
            regsub -all {<C0_S_AXI[^>]*>[^<]*</C0_S_AXI[^>]*>} $txt {} txt
            regsub -all {<AXIParameters>.*?</AXIParameters>}    $txt {} txt
            # strict ordering, XADC on
            regsub -all {<Ordering>[^<]*</Ordering>}  $txt {<Ordering>Strict</Ordering>} txt
            regsub -all {<XADC_En>[^<]*</XADC_En>}    $txt {<XADC_En>Enabled</XADC_En>} txt
            # reference clock comes from clk_wiz_0 (200 MHz, already buffered)
            regsub -all {<RefClkType>[^<]*</RefClkType>} $txt {<RefClkType>No Buffer</RefClkType>} txt
            regsub -all {<ModuleName>[^<]*</ModuleName>} $txt {<ModuleName>mig_7series_0</ModuleName>} txt
            set newprj $root/scripts/mig_arty_s7_25_native.prj
            set fh [open $newprj w]; puts $fh $txt; close $fh
            if {![catch {set_property CONFIG.XML_INPUT_FILE $newprj [get_ips mig_7series_0]} err]} {
                set mig_ok 1
                puts "MIG configured from $newprj"
            } else { puts "MIG prj load failed: $err" }
        }
    }
}
if {!$mig_ok} {
    puts "******************************************************************"
    puts "* MIG needs a manual step: right-click mig_7series_0 -> Re-customize"
    puts "* and follow the 'MIG settings' list in README.md.                 "
    puts "******************************************************************"
}

generate_target all [get_ips]
puts "Done. Check that the mig_7series_0 port list matches fpga_top.v (see README)."
puts "After synthesis, read the utilization report: the XC7S25 has 45 BRAM36 and 14,600 LUTs."