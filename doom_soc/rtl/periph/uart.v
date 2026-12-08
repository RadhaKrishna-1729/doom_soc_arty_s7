
// uart.v - 8N1 UART with a 64-byte receive FIFO (clk_cpu domain).
// Used by the boot loader to receive the program / WAD, for printf, and by the
// Doom port for extra keys (Enter, Esc, fire, use) until more buttons exist.

module uart #(parameter CLK_HZ = 100_000_000, parameter BAUD = 1_000_000) (
    input            clk, rst,
    input            rxd,
    output reg       txd,
    // tx
    input            tx_start,
    input      [7:0] tx_data,
    output           tx_ready,
    // rx fifo
    input            rx_pop,
    output     [7:0] rx_data,
    output           rx_avail
);

localparam DIV  = CLK_HZ / BAUD;
localparam HALF = DIV / 2;

// ---------------- TX ----------------
reg [15:0] tx_cnt;
reg [3:0]  tx_bit;
reg [9:0]  tx_shift;
reg        tx_busy;
assign tx_ready = ~tx_busy;

always @(posedge clk) begin
    if (rst) begin
        txd <= 1'b1; tx_busy <= 1'b0; tx_cnt <= 0; tx_bit <= 0; tx_shift <= 10'h3FF;
    end else if (!tx_busy) begin
        txd <= 1'b1;
        if (tx_start) begin
            tx_shift <= {1'b1, tx_data, 1'b0};
            tx_busy  <= 1'b1;
            tx_cnt   <= 0;
            tx_bit   <= 0;
        end
    end else begin
        txd <= tx_shift[0];
        if (tx_cnt == DIV - 1) begin
            tx_cnt   <= 0;
            tx_shift <= {1'b1, tx_shift[9:1]};
            if (tx_bit == 4'd9) tx_busy <= 1'b0;
            else                tx_bit  <= tx_bit + 1'b1;
        end else tx_cnt <= tx_cnt + 1'b1;
    end
end

// ---------------- RX ----------------
(* ASYNC_REG = "TRUE" *) reg [1:0] rx_sync = 2'b11;
always @(posedge clk) rx_sync <= {rx_sync[0], rxd};
wire rx = rx_sync[1];

reg [15:0] rx_cnt;
reg [3:0]  rx_bit;
reg [7:0]  rx_shift;
reg        rx_busy;
reg        rx_strobe;

always @(posedge clk) begin
    rx_strobe <= 1'b0;
    if (rst) begin
        rx_busy <= 1'b0; rx_cnt <= 0; rx_bit <= 0;
    end else if (!rx_busy) begin
        if (!rx) begin rx_busy <= 1'b1; rx_cnt <= 0; rx_bit <= 0; end
    end else begin
        if ((rx_bit == 0) ? (rx_cnt == HALF - 1) : (rx_cnt == DIV - 1)) begin
            rx_cnt <= 0;
            if (rx_bit == 0) begin
                if (rx) rx_busy <= 1'b0;          // false start bit
                else    rx_bit  <= 1;
            end else if (rx_bit <= 8) begin
                rx_shift <= {rx, rx_shift[7:1]};
                rx_bit   <= rx_bit + 1'b1;
            end else begin                        // stop bit
                rx_busy <= 1'b0;
                if (rx) rx_strobe <= 1'b1;
            end
        end else rx_cnt <= rx_cnt + 1'b1;
    end
end

// ---------------- RX FIFO (distributed RAM) ----------------
reg [7:0] fifo [0:63];
reg [6:0] wp, rp;
wire empty = (wp == rp);
wire full  = (wp[5:0] == rp[5:0]) && (wp[6] != rp[6]);

always @(posedge clk) begin
    if (rst) begin wp <= 0; rp <= 0; end
    else begin
        if (rx_strobe && !full) begin fifo[wp[5:0]] <= rx_shift; wp <= wp + 1'b1; end
        if (rx_pop && !empty) rp <= rp + 1'b1;
    end
end

assign rx_avail = ~empty;
assign rx_data  = fifo[rp[5:0]];

endmodule
