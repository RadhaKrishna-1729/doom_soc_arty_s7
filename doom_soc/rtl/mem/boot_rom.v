
// boot_rom.v - 16 KB dual-port block RAM at 0x0000_0000 (reset vector).
// Port A: instruction fetch.  Port B: data loads (constants / strings).
// Initialised from boot.hex (one 32-bit word per line, $readmemh format).

module boot_rom #(parameter INIT_FILE = "boot.hex") (
    input             clk,
    input      [11:0] addr_a,
    output reg [31:0] dout_a,
    input      [11:0] addr_b,
    output reg [31:0] dout_b
);

(* ram_style = "block" *) reg [31:0] rom [0:4095];

integer n;
initial begin
    for (n = 0; n < 4096; n = n + 1) rom[n] = 32'h00000013;   // nop
    $readmemh(INIT_FILE, rom);
end

always @(posedge clk) begin
    dout_a <= rom[addr_a];
    dout_b <= rom[addr_b];
end

endmodule
