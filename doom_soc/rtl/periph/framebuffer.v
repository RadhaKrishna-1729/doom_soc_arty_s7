
// framebuffer.v - 320x200, 8 bits per pixel (palette index) = 64000 bytes.
// True dual-port block RAM (16 x RAMB36):
//   port A - clk_cpu : CPU reads/writes 32-bit words with byte enables
//   port B - clk_vga : display reads one word per 4 pixels
// Block RAM handles the clock-domain crossing by itself.
// 64 KB cannot fit in LUT RAM on an XC7S50 without eating most of the LUTs,
// so BRAM is used here; the palette (small, hit every pixel) lives in LUTs.

module framebuffer (
    // CPU port
    input             clk_a,
    input             en_a,
    input      [3:0]  we_a,
    input      [13:0] addr_a,      // word address (16384 words, 16000 used)
    input      [31:0] din_a,
    output     [31:0] dout_a,
    // VGA port
    input             clk_b,
    input      [13:0] addr_b,
    output     [31:0] dout_b
);

bram_be_dp #(.ADDR_BITS(14), .NBYTES(4)) ram (
    .clk_a(clk_a), .en_a(en_a), .we_a(we_a), .addr_a(addr_a), .din_a(din_a), .dout_a(dout_a),
    .clk_b(clk_b), .addr_b(addr_b), .dout_b(dout_b)
);

endmodule
