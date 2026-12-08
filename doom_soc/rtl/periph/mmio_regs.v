
// mmio_regs.v - memory-mapped I/O registers at 0x1000_0000 (uncached, 2-cycle access)
//
//  offset  name          access  description
//  0x000   UART_DATA     W       write: send byte      R: pop received byte
//  0x004   UART_STATUS   R       bit0 rx byte available, bit1 tx ready
//  0x010   BTN_STATE     R       debounced buttons [3:0] (1 = pressed)
//  0x014   IRQ_PENDING   R/W1C   [3:0] press, [7:4] release, [8] uart rx (level, read only)
//  0x018   IRQ_ENABLE    R/W     same bit layout; irq = |(pending & enable)
//  0x020   TIMER_US      R       free-running microsecond counter
//  0x024   TIMER_MS      R       free-running millisecond counter
//  0x030   VGA_STATUS    R       bit0 = in vertical blank
//  0x034   VGA_FRAME     R       frames displayed since reset
//  0x040   LED           R/W     on-board LEDs [3:0]
//  0x1000  PALETTE[256]  W       0x00RRGGBB (top 4 bits of each channel are used)

module mmio_regs #(parameter CLK_HZ = 100_000_000, parameter BAUD = 1_000_000,
                   parameter DEBOUNCE_CYCLES = 500_000) (
    input             clk, rst,
    // bus (issue = one-cycle strobe; rdata valid the following cycle)
    input             issue,
    input             we,
    input      [12:0] addr,
    input      [31:0] wdata,
    output reg [31:0] rdata,
    // board
    input      [3:0]  btn,
    input             uart_rxd,
    output            uart_txd,
    output reg [3:0]  led,
    // VGA
    input             vblank_async,
    output            pal_we,
    output     [7:0]  pal_idx,
    output     [11:0] pal_rgb,
    // interrupt to CPU
    output            irq
);

wire wr = issue &  we;
wire rd = issue & ~we;

// ---------------- UART ----------------
wire [7:0] rx_data;
wire       rx_avail, tx_ready;
uart #(.CLK_HZ(CLK_HZ), .BAUD(BAUD)) u_uart (
    .clk(clk), .rst(rst), .rxd(uart_rxd), .txd(uart_txd),
    .tx_start(wr && addr == 13'h000), .tx_data(wdata[7:0]), .tx_ready(tx_ready),
    .rx_pop(rd && addr == 13'h000),   .rx_data(rx_data),    .rx_avail(rx_avail)
);

// ---------------- buttons + interrupt controller ----------------
wire [3:0] btn_state;
wire [7:0] btn_pend;
reg  [8:0] irq_en;
button_irq #(.DEBOUNCE_CYCLES(DEBOUNCE_CYCLES)) u_btn (
    .clk(clk), .rst(rst), .btn(btn),
    .clr_mask((wr && addr == 13'h014) ? wdata[7:0] : 8'h00),
    .state(btn_state), .pending(btn_pend)
);
wire [8:0] pending = {rx_avail, btn_pend};
assign irq = |(pending & irq_en);

// ---------------- timers ----------------
localparam US_DIV = CLK_HZ / 1_000_000;
reg [7:0]  us_pre;
reg [9:0]  ms_pre;
reg [31:0] t_us, t_ms;
always @(posedge clk) begin
    if (rst) begin us_pre <= 0; ms_pre <= 0; t_us <= 0; t_ms <= 0; end
    else if (us_pre == US_DIV - 1) begin
        us_pre <= 0;
        t_us   <= t_us + 1;
        if (ms_pre == 999) begin ms_pre <= 0; t_ms <= t_ms + 1; end
        else ms_pre <= ms_pre + 1'b1;
    end else us_pre <= us_pre + 1'b1;
end

// ---------------- VGA status (sync vblank into clk_cpu) ----------------
(* ASYNC_REG = "TRUE" *) reg [1:0] vb_sync;
reg        vb_d;
reg [31:0] frames;
always @(posedge clk) begin
    vb_sync <= {vb_sync[0], vblank_async};
    vb_d    <= vb_sync[1];
    if (rst) frames <= 0;
    else if (vb_sync[1] & ~vb_d) frames <= frames + 1;
end

// ---------------- palette write ----------------
assign pal_we  = wr && (addr[12] == 1'b1);
assign pal_idx = addr[9:2];
assign pal_rgb = {wdata[23:20], wdata[15:12], wdata[7:4]};

// ---------------- register writes / reads ----------------
always @(posedge clk) begin
    if (rst) begin
        irq_en <= 9'b0;
        led    <= 4'b0;
    end else if (wr) begin
        case (addr)
            13'h018: irq_en <= wdata[8:0];
            13'h040: led    <= wdata[3:0];
            default: ;
        endcase
    end
end

always @(posedge clk) begin
    if (rd) begin
        case (addr)
            13'h000: rdata <= {24'b0, rx_data};
            13'h004: rdata <= {30'b0, tx_ready, rx_avail};
            13'h010: rdata <= {28'b0, btn_state};
            13'h014: rdata <= {23'b0, pending};
            13'h018: rdata <= {23'b0, irq_en};
            13'h020: rdata <= t_us;
            13'h024: rdata <= t_ms;
            13'h030: rdata <= {31'b0, vb_sync[1]};
            13'h034: rdata <= frames;
            13'h040: rdata <= {28'b0, led};
            default: rdata <= 32'b0;
        endcase
    end
end

endmodule
