
// soc_core.v - CPU + memory system + MMIO, everything except clock generation
// and the MIG IP itself (so it can be simulated with a behavioural MIG model).
//
// Address map
//   0x0000_0000 - 0x0000_3FFF  boot ROM, 16 KB BRAM (reset vector)    I + D (read)
//   0x1000_0000 - 0x1000_1FFF  MMIO registers + palette (see mmio_regs.v)   D
//   0x2000_0000 - 0x2000_FFFF  framebuffer 320x200x8bpp, BRAM          D
//   0x8000_0000 - 0x8FFF_FFFF  DDR3L 256 MB, through 16 KB I$ / 16 KB D$   I + D
//   anything else: reads 0, writes ignored (never hangs the bus)
//
// Every non-DDR access and every cache hit completes in 2 CPU cycles.

module soc_core #(
    parameter CLK_HZ    = 100_000_000,
    parameter BAUD      = 1_000_000,
    parameter BOOT_HEX  = "boot.hex",
    parameter DEBOUNCE_CYCLES = 500_000
) (
    input          clk_cpu,
    input          rst_cpu,
    input          clk_vga,
    input          rst_vga,
    // MIG user interface
    input          ui_clk,
    input          ui_rst,
    input          init_calib_complete,
    output [27:0]  app_addr,
    output [2:0]   app_cmd,
    output         app_en,
    input          app_rdy,
    output [127:0] app_wdf_data,
    output         app_wdf_end,
    output [15:0]  app_wdf_mask,
    output         app_wdf_wren,
    input          app_wdf_rdy,
    input  [127:0] app_rd_data,
    input          app_rd_data_valid,
    // board I/O
    input  [3:0]   btn,
    input          uart_rxd,
    output         uart_txd,
    output [3:0]   led,
    output [3:0]   vga_r, vga_g, vga_b,
    output         vga_hs, vga_vs
);

// ---------------------------------------------------------------------------
// CPU
// ---------------------------------------------------------------------------
wire        imem_req, imem_ready;
wire [31:0] imem_addr, imem_rdata;
wire        dmem_req, dmem_we, dmem_ready;
wire [31:0] dmem_addr, dmem_wdata, dmem_rdata;
wire [3:0]  dmem_be;
wire        irq;
wire [31:0] dbg_result, dbg_pcw, dbg_aluw, dbg_wdw;

riscv_cpu cpu (
    .clk(clk_cpu), .reset(rst_cpu),
    .imem_req(imem_req), .imem_addr(imem_addr), .imem_rdata(imem_rdata), .imem_ready(imem_ready),
    .dmem_req(dmem_req), .dmem_we(dmem_we), .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
    .dmem_be(dmem_be), .dmem_rdata(dmem_rdata), .dmem_ready(dmem_ready),
    .irq_ext(irq),
    .Result(dbg_result), .PCW(dbg_pcw), .ALUResultW(dbg_aluw), .WriteDataW(dbg_wdw)
);

// ---------------------------------------------------------------------------
// Boot ROM
// ---------------------------------------------------------------------------
wire [31:0] rom_a_q, rom_b_q;
boot_rom #(.INIT_FILE(BOOT_HEX)) rom (
    .clk(clk_cpu),
    .addr_a(imem_addr[13:2]), .dout_a(rom_a_q),
    .addr_b(dmem_addr[13:2]), .dout_b(rom_b_q)
);

// ---------------------------------------------------------------------------
// Caches
// ---------------------------------------------------------------------------
wire        ic_ready, dc_ready;
wire [31:0] ic_rdata, dc_rdata;
wire        icm_req, icm_we, icm_ack;
wire [27:4] icm_addr;
wire [127:0] icm_wdata;
wire        dcm_req, dcm_we, dcm_ack;
wire [27:4] dcm_addr;
wire [127:0] dcm_wdata;
wire [127:0] mem_rdata;

wire i_ddr = (imem_addr[31:28] == 4'h8);
wire d_ddr = (dmem_addr[31:28] == 4'h8);

cache #(.INDEX_BITS(10)) icache (
    .clk(clk_cpu), .rst(rst_cpu),
    .cpu_req(imem_req & i_ddr), .cpu_we(1'b0), .cpu_addr(imem_addr[27:0]),
    .cpu_wdata(32'b0), .cpu_be(4'b0), .cpu_ready(ic_ready), .cpu_rdata(ic_rdata),
    .mem_req(icm_req), .mem_we(icm_we), .mem_addr(icm_addr), .mem_wdata(icm_wdata),
    .mem_ack(icm_ack), .mem_rdata(mem_rdata)
);

cache #(.INDEX_BITS(10)) dcache (
    .clk(clk_cpu), .rst(rst_cpu),
    .cpu_req(dmem_req & d_ddr), .cpu_we(dmem_we), .cpu_addr(dmem_addr[27:0]),
    .cpu_wdata(dmem_wdata), .cpu_be(dmem_be), .cpu_ready(dc_ready), .cpu_rdata(dc_rdata),
    .mem_req(dcm_req), .mem_we(dcm_we), .mem_addr(dcm_addr), .mem_wdata(dcm_wdata),
    .mem_ack(dcm_ack), .mem_rdata(mem_rdata)
);

wire        br_req, br_we, br_ack;
wire [27:4] br_addr;
wire [127:0] br_wdata;

mem_arbiter arb (
    .clk(clk_cpu), .rst(rst_cpu),
    .d_req(dcm_req), .d_we(dcm_we), .d_addr(dcm_addr), .d_wdata(dcm_wdata), .d_ack(dcm_ack),
    .i_req(icm_req), .i_addr(icm_addr), .i_ack(icm_ack),
    .o_req(br_req), .o_we(br_we), .o_addr(br_addr), .o_wdata(br_wdata), .o_ack(br_ack)
);

mig_bridge bridge (
    .clk_cpu(clk_cpu), .rst_cpu(rst_cpu),
    .req(br_req), .we(br_we), .addr(br_addr), .wdata(br_wdata), .ack(br_ack), .rdata(mem_rdata),
    .ui_clk(ui_clk), .ui_rst(ui_rst), .init_calib_complete(init_calib_complete),
    .app_addr(app_addr), .app_cmd(app_cmd), .app_en(app_en), .app_rdy(app_rdy),
    .app_wdf_data(app_wdf_data), .app_wdf_end(app_wdf_end), .app_wdf_mask(app_wdf_mask),
    .app_wdf_wren(app_wdf_wren), .app_wdf_rdy(app_wdf_rdy),
    .app_rd_data(app_rd_data), .app_rd_data_valid(app_rd_data_valid)
);

// ---------------------------------------------------------------------------
// Instruction port routing
// ---------------------------------------------------------------------------
reg i_pend;
always @(posedge clk_cpu) i_pend <= rst_cpu ? 1'b0 : (imem_req & ~i_ddr & ~i_pend);

assign imem_ready = i_ddr ? ic_ready : i_pend;
assign imem_rdata = i_ddr ? ic_rdata : rom_a_q;

// ---------------------------------------------------------------------------
// Data port routing (uncached targets: 1 issue cycle + 1 response cycle)
// ---------------------------------------------------------------------------
reg        d_pend;
reg [3:0]  d_region;
wire       d_issue = dmem_req & ~d_ddr & ~d_pend;

always @(posedge clk_cpu) begin
    d_pend <= rst_cpu ? 1'b0 : d_issue;
    if (d_issue) d_region <= dmem_addr[31:28];
end

wire [31:0] mmio_rdata, fb_rdata;
reg  [31:0] unc_rdata;
always @(*) begin
    case (d_region)
        4'h0:    unc_rdata = rom_b_q;
        4'h1:    unc_rdata = mmio_rdata;
        4'h2:    unc_rdata = fb_rdata;
        default: unc_rdata = 32'b0;
    endcase
end

assign dmem_ready = d_ddr ? dc_ready : d_pend;
assign dmem_rdata = d_ddr ? dc_rdata : unc_rdata;

// ---------------------------------------------------------------------------
// MMIO
// ---------------------------------------------------------------------------
wire        vblank;
wire        pal_we;
wire [7:0]  pal_idx;
wire [11:0] pal_rgb;

mmio_regs #(.CLK_HZ(CLK_HZ), .BAUD(BAUD), .DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) mmio (
    .clk(clk_cpu), .rst(rst_cpu),
    .issue(d_issue && dmem_addr[31:28] == 4'h1), .we(dmem_we),
    .addr(dmem_addr[12:0]), .wdata(dmem_wdata), .rdata(mmio_rdata),
    .btn(btn), .uart_rxd(uart_rxd), .uart_txd(uart_txd), .led(led),
    .vblank_async(vblank), .pal_we(pal_we), .pal_idx(pal_idx), .pal_rgb(pal_rgb),
    .irq(irq)
);

// ---------------------------------------------------------------------------
// Framebuffer + VGA
// ---------------------------------------------------------------------------
wire [13:0] fb_vaddr;
wire [31:0] fb_vdata;
wire        fb_sel = d_issue && dmem_addr[31:28] == 4'h2;

framebuffer fb (
    .clk_a(clk_cpu), .en_a(fb_sel), .we_a(dmem_we ? dmem_be : 4'b0),
    .addr_a(dmem_addr[15:2]), .din_a(dmem_wdata), .dout_a(fb_rdata),
    .clk_b(clk_vga), .addr_b(fb_vaddr), .dout_b(fb_vdata)
);

vga_display vga (
    .clk_vga(clk_vga), .rst_vga(rst_vga),
    .clk_cpu(clk_cpu), .pal_we(pal_we), .pal_idx(pal_idx), .pal_rgb(pal_rgb),
    .fb_addr(fb_vaddr), .fb_data(fb_vdata),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs),
    .vblank(vblank)
);

endmodule
