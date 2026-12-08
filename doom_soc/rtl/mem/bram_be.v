// bram_be.v - block RAM with byte write enables, built as one 8-bit RAM per
// byte lane. Infers cleanly in Vivado and simulates in every simulator.
//
//   bram_be    : single port, synchronous read (read-first)
//   bram_be_dp : port A read/write on clk_a, port B read-only on clk_b

module bram_be #(parameter ADDR_BITS = 10, parameter NBYTES = 16) (
    input                       clk,
    input                       en,
    input      [NBYTES-1:0]     we,
    input      [ADDR_BITS-1:0]  addr,
    input      [NBYTES*8-1:0]   din,
    output     [NBYTES*8-1:0]   dout
);
genvar g;
generate for (g = 0; g < NBYTES; g = g + 1) begin : lane
    (* ram_style = "block" *) reg [7:0] mem [0:(1<<ADDR_BITS)-1];
    reg [7:0] q;
    always @(posedge clk) begin
        if (en) begin
            if (we[g]) mem[addr] <= din[g*8 +: 8];
            q <= mem[addr];
        end
    end
    assign dout[g*8 +: 8] = q;
end endgenerate
endmodule

module bram_be_dp #(parameter ADDR_BITS = 14, parameter NBYTES = 4) (
    input                       clk_a,
    input                       en_a,
    input      [NBYTES-1:0]     we_a,
    input      [ADDR_BITS-1:0]  addr_a,
    input      [NBYTES*8-1:0]   din_a,
    output     [NBYTES*8-1:0]   dout_a,
    input                       clk_b,
    input      [ADDR_BITS-1:0]  addr_b,
    output     [NBYTES*8-1:0]   dout_b
);
genvar g;
generate for (g = 0; g < NBYTES; g = g + 1) begin : lane
    (* ram_style = "block" *) reg [7:0] mem [0:(1<<ADDR_BITS)-1];
    reg [7:0] qa, qb;
    always @(posedge clk_a) begin
        if (en_a) begin
            if (we_a[g]) mem[addr_a] <= din_a[g*8 +: 8];
            qa <= mem[addr_a];
        end
    end
    always @(posedge clk_b) qb <= mem[addr_b];
    assign dout_a[g*8 +: 8] = qa;
    assign dout_b[g*8 +: 8] = qb;
end endgenerate
endmodule
