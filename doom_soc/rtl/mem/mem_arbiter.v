
// mem_arbiter.v - shares the single DDR3 line port between the D-cache and the
// I-cache (clk_cpu domain). D-cache has priority. A grant is held until ack.

module mem_arbiter (
    input              clk, rst,
    // D-cache
    input              d_req, d_we,
    input      [27:4]  d_addr,
    input      [127:0] d_wdata,
    output             d_ack,
    // I-cache
    input              i_req,
    input      [27:4]  i_addr,
    output             i_ack,
    // to bridge
    output             o_req,
    output             o_we,
    output     [27:4]  o_addr,
    output     [127:0] o_wdata,
    input              o_ack
);

localparam G_NONE = 2'd0, G_D = 2'd1, G_I = 2'd2;
reg [1:0] gnt;

always @(posedge clk) begin
    if (rst)                gnt <= G_NONE;
    else if (gnt == G_NONE) gnt <= d_req ? G_D : (i_req ? G_I : G_NONE);
    else if (o_ack)         gnt <= G_NONE;
end

assign o_req   = (gnt == G_D) ? d_req : (gnt == G_I) ? i_req : 1'b0;
assign o_we    = (gnt == G_D) & d_we;
assign o_addr  = (gnt == G_D) ? d_addr : i_addr;
assign o_wdata = d_wdata;
assign d_ack   = (gnt == G_D) & o_ack;
assign i_ack   = (gnt == G_I) & o_ack;

endmodule
