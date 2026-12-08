// tb_soc.v - system testbench for soc_core.
//
// The MIG IP is replaced by mig_model (behavioural 128-bit app interface with a
// random app_rdy / app_wdf_rdy and ~20-cycle read latency), so this runs in any
// simulator (xsim, Icarus, CVC). The boot ROM is loaded with sw/test/test_rom.hex,
// the self test. The testbench presses BTN0 when the program asks for it and
// stops when the program prints PASS or FAIL.

`timescale 1ns/1ps

module tb_soc;

reg clk_cpu = 0, clk_vga = 0, ui_clk = 0;
always #5     clk_cpu = ~clk_cpu;     // 100 MHz
always #20    clk_vga = ~clk_vga;     // 25 MHz
always #6.154 ui_clk  = ~ui_clk;      // 81.25 MHz

reg rst_cpu = 1, rst_vga = 1, ui_rst = 1, calib = 0;
reg [3:0] btn = 4'b0;

wire [27:0]  app_addr;
wire [2:0]   app_cmd;
wire         app_en, app_rdy, app_wdf_end, app_wdf_wren, app_wdf_rdy, app_rd_data_valid;
wire [127:0] app_wdf_data, app_rd_data;
wire [15:0]  app_wdf_mask;
wire         uart_txd;
reg          uart_rxd = 1'b1;
wire [3:0]   led, vga_r, vga_g, vga_b;
wire         vga_hs, vga_vs;

`ifdef BOOTLOADER
// real boot ROM; the testbench sends the self test over the UART (as load.py does)
localparam BOOT = "boot.hex";
`elsif DDRBOOT
// boot ROM = 2-instruction stub that jumps to 0x8000_0000; the self test is
// preloaded into the DDR model (exercises the I-cache as well)
localparam BOOT = "boot_jump.hex";
`else
localparam BOOT = "test_rom.hex";
`endif

soc_core #(.CLK_HZ(100_000_000), .BAUD(1_000_000), .BOOT_HEX(BOOT),
           .DEBOUNCE_CYCLES(20)) dut (
    .clk_cpu(clk_cpu), .rst_cpu(rst_cpu), .clk_vga(clk_vga), .rst_vga(rst_vga),
    .ui_clk(ui_clk), .ui_rst(ui_rst), .init_calib_complete(calib),
    .app_addr(app_addr), .app_cmd(app_cmd), .app_en(app_en), .app_rdy(app_rdy),
    .app_wdf_data(app_wdf_data), .app_wdf_end(app_wdf_end), .app_wdf_mask(app_wdf_mask),
    .app_wdf_wren(app_wdf_wren), .app_wdf_rdy(app_wdf_rdy),
    .app_rd_data(app_rd_data), .app_rd_data_valid(app_rd_data_valid),
    .btn(btn), .uart_rxd(uart_rxd), .uart_txd(uart_txd), .led(led),
    .vga_r(vga_r), .vga_g(vga_g), .vga_b(vga_b), .vga_hs(vga_hs), .vga_vs(vga_vs)
);

mig_model mig (
    .clk(ui_clk), .rst(ui_rst),
    .app_addr(app_addr), .app_cmd(app_cmd), .app_en(app_en), .app_rdy(app_rdy),
    .app_wdf_data(app_wdf_data), .app_wdf_end(app_wdf_end), .app_wdf_mask(app_wdf_mask),
    .app_wdf_wren(app_wdf_wren), .app_wdf_rdy(app_wdf_rdy),
    .app_rd_data(app_rd_data), .app_rd_data_valid(app_rd_data_valid)
);

initial begin
    #100  ui_rst = 0;
    #900  calib = 1;
    #50   rst_vga = 0;
    #100  rst_cpu = 0;
end

// ---------------- UART snoop: print what the CPU sends ----------------
reg [8*8-1:0] last8 = 0;
always @(posedge clk_cpu) begin
    if (dut.mmio.u_uart.tx_start && dut.mmio.u_uart.tx_ready) begin
        $write("%c", dut.mmio.u_uart.tx_data);
        last8 = {last8[8*7-1:0], dut.mmio.u_uart.tx_data};
        if (last8[8*5-1:0] == {"test", 8'h0d}) storm = 1;      // "SoC self test"
        if (last8[8*6-1:0] == {"BTN0", 8'h0d, 8'h0a}) begin
            storm = 0;
            #2000 btn[0] = 1'b1;
            #3000 btn[0] = 1'b0;
        end
        if (last8[8*4-1:0] == "PASS") begin
            #200; $display("\n*** TEST PASSED at %0t, misses: I$=%0d D$=%0d", $time, imiss, dmiss);
            $finish;
        end
        if (last8[8*4-1:0] == "FAIL" && last8[8*6-1:8*4] == 16'h0d0a) begin
            #200; $display("\n*** TEST FAILED at %0t ns", $time);
            $finish;
        end
    end
end

`ifdef BOOTLOADER
// ---------------- UART driver: L <addr> <len> <data>, J <addr> ----------------
reg [7:0] img [0:65535];
integer img_len, k;
task tx_byte(input [7:0] b); integer j; begin
    uart_rxd = 0; #1000;
    for (j = 0; j < 8; j = j + 1) begin uart_rxd = b[j]; #1000; end
    uart_rxd = 1; #1000;
end endtask
task tx_word(input [31:0] w); begin
    tx_byte(w[7:0]); tx_byte(w[15:8]); tx_byte(w[23:16]); tx_byte(w[31:24]);
end endtask
initial begin
    for (k = 0; k < 65536; k = k + 1) img[k] = 8'hxx;
    $readmemh("demo_bytes.hex", img);
    img_len = 0;
    while (img[img_len] !== 8'hxx) img_len = img_len + 1;
    #200000;                                   // let the boot ROM print its banner
    tx_byte("L"); tx_word(32'h80000000); tx_word(img_len);
    for (k = 0; k < img_len; k = k + 1) tx_byte(img[k]);
    #50000;
    tx_byte("J"); tx_word(32'h80000000);
end
`endif

// interrupt storm: toggle BTN0 every 3 us while the self test runs
reg storm = 0;
always begin
    #3000;
    if (storm) btn[0] = ~btn[0];
end

// cache miss counters (information only)
integer imiss = 0, dmiss = 0;
always @(posedge clk_cpu) begin
    if (dut.icache.state == 3'd2 && !dut.icache.cpu_ready) imiss = imiss + 1;
    if (dut.dcache.state == 3'd2 && !dut.dcache.cpu_ready) dmiss = dmiss + 1;
end

// hang detector: PC must keep moving
reg [31:0] last_pc = 0;
integer    same = 0;
always @(posedge clk_cpu) begin
    if (dut.cpu.dp.PC == last_pc) same = same + 1; else same = 0;
    last_pc = dut.cpu.dp.PC;
    if (same > 20000) begin
        $display("\n*** HANG: PC stuck at %h (t=%0t)", last_pc, $time);
        $finish;
    end
end

// periodic PC trace (enable with +trace)
integer cyc = 0;
reg xseen = 0;
integer EARLY0 = 17834;
initial if ($value$plusargs("early=%d", EARLY0)) ;
always @(posedge clk_cpu) begin
    cyc = cyc + 1;
    if ($test$plusargs("xhunt") && (^dut.cpu.dp.PC === 1'bx) && !xseen && cyc > 200) begin
        xseen = 1;
        $display("first X PC at cycle %0d, last good PC %h", cyc, last_pc);
    end
    if ($test$plusargs("early") && cyc > EARLY0 && cyc < EARLY0 + 60)
        $display("   dc st=%0d lad=%h tagq=%h hit=%b we=%h din=%h dq=%h idx=%h", dut.dcache.state, dut.dcache.l_addr, dut.dcache.tag_q, dut.dcache.hit, dut.dcache.data_we, dut.dcache.data_din, dut.dcache.data_q, dut.dcache.ram_idx);
    if ($test$plusargs("early") && cyc > EARLY0 && cyc < EARLY0 + 60)
        $display("c%0d PC=%h D=%h adv=%b dreq=%b we=%b a=%h wd=%h rd=%h drdy=%b res=%h", cyc, dut.cpu.dp.PC, dut.cpu.dp.InstrD, dut.cpu.dp.adv, dut.dmem_req, dut.dmem_we, dut.dmem_addr, dut.dmem_wdata, dut.dmem_rdata, dut.dmem_ready, dut.cpu.dp.ResultW);
end
initial if ($test$plusargs("trace")) forever begin
    #20000 $display("[%0t] PC=%h D$state=%0d I$state=%0d adv=%b", $time, dut.cpu.dp.PC,
                    dut.dcache.state, dut.icache.state, dut.cpu.dp.adv);
end

initial begin
`ifdef BOOTLOADER
    #90_000_000;
`else
    #30_000_000;
`endif
    $display("\n*** TIMEOUT");
    $finish;
end

endmodule

// ---------------------------------------------------------------------------
// Behavioural model of the MIG 7-series native app interface (4:1, BL8, x16)
// ---------------------------------------------------------------------------
module mig_model (
    input              clk, rst,
    input      [27:0]  app_addr,
    input      [2:0]   app_cmd,
    input              app_en,
    output reg         app_rdy,
    input      [127:0] app_wdf_data,
    input              app_wdf_end,
    input      [15:0]  app_wdf_mask,
    input              app_wdf_wren,
    output reg         app_wdf_rdy,
    output reg [127:0] app_rd_data,
    output reg         app_rd_data_valid
);

reg [127:0] mem [0:(1<<20)-1];     // 16 MB window, line index = app_addr[22:3]
integer i;
initial begin
    for (i = 0; i < (1<<20); i = i + 1) mem[i] = 128'b0;
`ifdef DDRBOOT
    $readmemh("test_ddr_lines.hex", mem);
`endif
end

reg [127:0] wq_data;   reg wq_full;
reg [19:0]  cq_line;   reg cq_full; reg cq_wr;
reg [19:0]  rd_line;   integer rd_lat;
reg         rd_busy;

always @(posedge clk) begin
    app_rdy           <= ($random & 3) != 0;     // ready 75% of the time
    app_wdf_rdy       <= ($random & 3) != 0;
    app_rd_data_valid <= 1'b0;
    if (rst) begin
        wq_full <= 0; cq_full <= 0; rd_busy <= 0;
    end else begin
        if (app_wdf_wren && app_wdf_rdy) begin
            if (!app_wdf_end || app_wdf_mask != 0) $display("MIG model: unexpected wdf_end/mask");
            wq_data <= app_wdf_data; wq_full <= 1;
        end
        if (app_en && app_rdy) begin
            if (app_addr[2:0] != 0) $display("MIG model: unaligned app_addr %h", app_addr);
            if (app_cmd == 3'b000) begin cq_line <= app_addr[22:3]; cq_wr <= 1; cq_full <= 1; end
            else if (app_cmd == 3'b001) begin rd_line <= app_addr[22:3]; rd_lat <= 20; rd_busy <= 1; end
            else $display("MIG model: bad cmd %b", app_cmd);
        end
        if (cq_full && wq_full) begin
            mem[cq_line] <= wq_data; cq_full <= 0; wq_full <= 0;
        end
        if (rd_busy) begin
            if (rd_lat == 0) begin
                app_rd_data <= mem[rd_line]; app_rd_data_valid <= 1; rd_busy <= 0;
            end else rd_lat <= rd_lat - 1;
        end
    end
end

endmodule
