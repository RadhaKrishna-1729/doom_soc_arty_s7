
// vga_display.v - 640x480 @ 60 Hz (25 MHz pixel clock) for the Digilent Pmod VGA
// (4 bits per colour). Shows the 320x200 framebuffer doubled to 640x400,
// centred vertically (40 black lines top and bottom).
//
// Palette: 256 x 12-bit in distributed (LUT) RAM. Written from the CPU clock
// domain, read asynchronously by the pixel pipeline.

module vga_display (
    input             clk_vga,
    input             rst_vga,
    // palette write port (clk_cpu domain)
    input             clk_cpu,
    input             pal_we,
    input      [7:0]  pal_idx,
    input      [11:0] pal_rgb,     // {R[3:0], G[3:0], B[3:0]}
    // framebuffer read port
    output     [13:0] fb_addr,
    input      [31:0] fb_data,
    // VGA pins
    output reg [3:0]  vga_r, vga_g, vga_b,
    output reg        vga_hs, vga_vs,
    // status
    output            vblank
);

localparam H_VIS = 640, H_FP = 16, H_SY = 96, H_BP = 48, H_TOT = 800;
localparam V_VIS = 480, V_FP = 10, V_SY = 2,  V_BP = 33, V_TOT = 525;
localparam Y0 = 40, Y1 = 440;

// ---------------- palette (LUT RAM) ----------------
(* ram_style = "distributed" *) reg [11:0] palette [0:255];
always @(posedge clk_cpu) if (pal_we) palette[pal_idx] <= pal_rgb;

// ---------------- counters ----------------
reg [9:0] hc = 0, vc = 0;
always @(posedge clk_vga) begin
    if (rst_vga) begin hc <= 0; vc <= 0; end
    else if (hc == H_TOT - 1) begin
        hc <= 0;
        vc <= (vc == V_TOT - 1) ? 10'd0 : vc + 1'b1;
    end else hc <= hc + 1'b1;
end

wire       img = (hc < H_VIS) && (vc >= Y0) && (vc < Y1);
wire [7:0] fy  = (vc - Y0) >> 1;                       // 0..199
wire [8:0] fx  = hc[9:1];                              // 0..319
wire [15:0] pix = {fy, 8'b0} + {2'b0, fy, 6'b0} + {7'b0, fx};   // fy*320 + fx
assign fb_addr = pix[15:2];

wire hs_n = ~((hc >= H_VIS + H_FP) && (hc < H_VIS + H_FP + H_SY));
wire vs_n = ~((vc >= V_VIS + V_FP) && (vc < V_VIS + V_FP + V_SY));
assign vblank = (vc >= V_VIS);

// ---------------- pipeline: stage 1 (BRAM read in flight) ----------------
reg [1:0] sel1;
reg       img1, hs1, vs1;
always @(posedge clk_vga) begin
    sel1 <= pix[1:0];
    img1 <= img;
    hs1  <= hs_n;
    vs1  <= vs_n;
end

// ---------------- stage 2: palette lookup, register outputs ----------------
wire [7:0]  idx = fb_data >> {sel1, 3'b000};
wire [11:0] rgb = palette[idx];

always @(posedge clk_vga) begin
    vga_hs <= hs1;
    vga_vs <= vs1;
    if (img1) {vga_r, vga_g, vga_b} <= rgb;
    else      {vga_r, vga_g, vga_b} <= 12'h000;
end

endmodule
