
// fpga_top.v - Arty S7-50 board wrapper: clocks, DDR3L (MIG), SoC.
//
// Clocks
//   CLK12MHZ (F14)  -> clk_wiz_0 -> clk_cpu 100 MHz, clk_ref 200 MHz (MIG IDELAYCTRL),
//                                   clk_vga 25 MHz
//   CLK100MHZ (R2, bank 34) -> MIG sys_clk_i -> MIG MMCM -> 325 MHz DDR clock
//                              (650 MT/s), ui_clk = 81.25 MHz (4:1)
//
// Buttons: BTN0..BTN3 are game input now, so CPU reset is the red RESET button
// (ck_rst, active low).
//
// VGA: home-made resistor network on Pmod pins (no Pmod VGA board)
//   vga_r -> JA1..JA4, vga_g -> JB1..JB4, vga_b -> JC1..JC4, HS -> JD1, VS -> JD2
//   bit [3] of each colour is the MSB (largest-weight resistor), bit [0] the LSB

module fpga_top (
    input         CLK12MHZ,
    input         CLK100MHZ,
    input         ck_rst,          // active low
    input  [3:0]  btn,
    input         uart_txd_in,     // PC -> FPGA
    output        uart_rxd_out,    // FPGA -> PC
    output [3:0]  led,
    output [3:0]  vga_r,
    output [3:0]  vga_g,
    output [3:0]  vga_b,
    output        vga_hs,
    output        vga_vs,
    // DDR3L
    inout  [15:0] ddr3_dq,
    inout  [1:0]  ddr3_dqs_n,
    inout  [1:0]  ddr3_dqs_p,
    output [13:0] ddr3_addr,
    output [2:0]  ddr3_ba,
    output        ddr3_ras_n,
    output        ddr3_cas_n,
    output        ddr3_we_n,
    output        ddr3_reset_n,
    output [0:0]  ddr3_ck_p,
    output [0:0]  ddr3_ck_n,
    output [0:0]  ddr3_cke,
    output [0:0]  ddr3_cs_n,
    output [1:0]  ddr3_dm,
    output [0:0]  ddr3_odt
);

// ---------------------------------------------------------------------------
// Clocks
// ---------------------------------------------------------------------------
wire clk_cpu, clk_ref, clk_vga, locked;

clk_wiz_0 clkgen (
    .clk_in1 (CLK12MHZ),
    .clk_out1(clk_cpu),     // 100 MHz
    .clk_out2(clk_ref),     // 200 MHz
    .clk_out3(clk_vga),     // 25 MHz
    .reset   (1'b0),
    .locked  (locked)
);

// ---------------------------------------------------------------------------
// MIG (native interface)
// ---------------------------------------------------------------------------
wire         ui_clk, ui_rst, init_calib_complete;
wire [27:0]  app_addr;
wire [2:0]   app_cmd;
wire         app_en, app_rdy;
wire [127:0] app_wdf_data;
wire         app_wdf_end, app_wdf_wren, app_wdf_rdy;
wire [15:0]  app_wdf_mask;
wire [127:0] app_rd_data;
wire         app_rd_data_end, app_rd_data_valid;
wire         app_sr_active, app_ref_ack, app_zq_ack;

mig_7series_0 mig (
    .ddr3_dq            (ddr3_dq),
    .ddr3_dqs_n         (ddr3_dqs_n),
    .ddr3_dqs_p         (ddr3_dqs_p),
    .ddr3_addr          (ddr3_addr),
    .ddr3_ba            (ddr3_ba),
    .ddr3_ras_n         (ddr3_ras_n),
    .ddr3_cas_n         (ddr3_cas_n),
    .ddr3_we_n          (ddr3_we_n),
    .ddr3_reset_n       (ddr3_reset_n),
    .ddr3_ck_p          (ddr3_ck_p),
    .ddr3_ck_n          (ddr3_ck_n),
    .ddr3_cke           (ddr3_cke),
    .ddr3_cs_n          (ddr3_cs_n),
    .ddr3_dm            (ddr3_dm),
    .ddr3_odt           (ddr3_odt),
    .sys_clk_i          (CLK100MHZ),
    .clk_ref_i          (clk_ref),
    .app_addr           (app_addr),
    .app_cmd            (app_cmd),
    .app_en             (app_en),
    .app_wdf_data       (app_wdf_data),
    .app_wdf_end        (app_wdf_end),
    .app_wdf_mask       (app_wdf_mask),
    .app_wdf_wren       (app_wdf_wren),
    .app_rd_data        (app_rd_data),
    .app_rd_data_end    (app_rd_data_end),
    .app_rd_data_valid  (app_rd_data_valid),
    .app_rdy            (app_rdy),
    .app_wdf_rdy        (app_wdf_rdy),
    .app_sr_req         (1'b0),
    .app_ref_req        (1'b0),
    .app_zq_req         (1'b0),
    .app_sr_active      (app_sr_active),
    .app_ref_ack        (app_ref_ack),
    .app_zq_ack         (app_zq_ack),
    .ui_clk             (ui_clk),
    .ui_clk_sync_rst    (ui_rst),
    .init_calib_complete(init_calib_complete),
    .sys_rst            (locked & ck_rst)          // active low
);

// ---------------------------------------------------------------------------
// Resets (synchronised into each domain)
// ---------------------------------------------------------------------------
wire rst_async = ~ck_rst | ~locked | ~init_calib_complete;

(* ASYNC_REG = "TRUE" *) reg [2:0] rst_cpu_sync = 3'b111;
always @(posedge clk_cpu or posedge rst_async)
    if (rst_async) rst_cpu_sync <= 3'b111;
    else           rst_cpu_sync <= {rst_cpu_sync[1:0], 1'b0};
wire rst_cpu = rst_cpu_sync[2];

(* ASYNC_REG = "TRUE" *) reg [2:0] rst_vga_sync = 3'b111;
always @(posedge clk_vga or posedge rst_async)
    if (rst_async) rst_vga_sync <= 3'b111;
    else           rst_vga_sync <= {rst_vga_sync[1:0], 1'b0};
wire rst_vga = rst_vga_sync[2];

// ---------------------------------------------------------------------------
// SoC
// ---------------------------------------------------------------------------
wire [3:0] led_sw;

soc_core #(.CLK_HZ(100_000_000), .BAUD(1_000_000), .BOOT_HEX("boot.hex")) soc (
    .clk_cpu(clk_cpu), .rst_cpu(rst_cpu),
    .clk_vga(clk_vga), .rst_vga(rst_vga),
    .ui_clk(ui_clk), .ui_rst(ui_rst), .init_calib_complete(init_calib_complete),
    .app_addr(app_addr), .app_cmd(app_cmd), .app_en(app_en), .app_rdy(app_rdy),
    .app_wdf_data(app_wdf_data), .app_wdf_end(app_wdf_end), .app_wdf_mask(app_wdf_mask),
    .app_wdf_wren(app_wdf_wren), .app_wdf_rdy(app_wdf_rdy),
    .app_rd_data(app_rd_data), .app_rd_data_valid(app_rd_data_valid),
    .btn(btn), .uart_rxd(uart_txd_in), .uart_txd(uart_rxd_out), .led(led_sw),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs)
);

// LED3 also shows DDR calibration until software takes over the LEDs
assign led = led_sw | {init_calib_complete & (led_sw == 4'b0), 3'b000};


endmodule
