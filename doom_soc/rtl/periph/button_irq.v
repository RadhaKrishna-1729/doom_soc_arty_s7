
// button_irq.v - synchronises and debounces the 4 on-board push buttons and
// turns press/release edges into interrupt pending bits.
//
//   state[3:0]   debounced level of BTN3..BTN0 (1 = pressed)
//   pending[3:0] set on press   of BTN3..BTN0
//   pending[7:4] set on release of BTN3..BTN0
//   pending is cleared by writing 1s (clr_mask, from the MMIO block)
//   irq = |(pending & enable)  - level interrupt into the CPU (mip.MEIP)
//
// The pending / state registers are plain flip-flops (the "LUT/FF" storage
// requested), so the CPU and the buttons can touch them every cycle.

// DEBOUNCE_CYCLES default = 5 ms at 100 MHz
module button_irq #(parameter DEBOUNCE_CYCLES = 500_000) (
    input            clk, rst,
    input      [3:0] btn,
    input      [7:0] clr_mask,     // W1C strobe
    output reg [3:0] state,
    output reg [7:0] pending
);

localparam CNT_MAX = (DEBOUNCE_CYCLES < 1) ? 1 : DEBOUNCE_CYCLES;

(* ASYNC_REG = "TRUE" *) reg [3:0] s0, s1;
always @(posedge clk) begin s0 <= btn; s1 <= s0; end

reg [22:0] cnt [0:3];
reg [7:0]  set_mask;
integer k;

always @(posedge clk) begin
    if (rst) begin
        state <= 4'b0;
        for (k = 0; k < 4; k = k + 1) cnt[k] <= 0;
    end else begin
        for (k = 0; k < 4; k = k + 1) begin
            if (s1[k] == state[k])          cnt[k] <= 0;
            else if (cnt[k] == CNT_MAX - 1) begin cnt[k] <= 0; state[k] <= s1[k]; end
            else                            cnt[k] <= cnt[k] + 1'b1;
        end
    end
end

// edge detection on the debounced level
reg [3:0] state_d;
always @(posedge clk) state_d <= rst ? 4'b0 : state;

always @(*) set_mask = {state_d & ~state, state & ~state_d};

always @(posedge clk) begin
    if (rst) pending <= 8'b0;
    else     pending <= (pending & ~clr_mask) | set_mask;   // new edge wins over clear
end

endmodule
