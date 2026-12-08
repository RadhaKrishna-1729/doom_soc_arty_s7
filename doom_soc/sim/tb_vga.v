`timescale 1ns/1ps
module tb_vga;
reg clk_vga=0, clk_cpu=0; always #20 clk_vga=~clk_vga; always #5 clk_cpu=~clk_cpu;
reg rst=1; reg pal_we=0; reg [7:0] pal_idx=0; reg [11:0] pal_rgb=0;
reg fen=0; reg [3:0] fwe=0; reg [13:0] fa=0; reg [31:0] fd=0;
wire [13:0] va; wire [31:0] vd, fq; wire [3:0] r,g,b; wire hs,vs,vb;
framebuffer fb(.clk_a(clk_cpu),.en_a(fen),.we_a(fwe),.addr_a(fa),.din_a(fd),.dout_a(fq),.clk_b(clk_vga),.addr_b(va),.dout_b(vd));
vga_display v(.clk_vga(clk_vga),.rst_vga(rst),.clk_cpu(clk_cpu),.pal_we(pal_we),.pal_idx(pal_idx),.pal_rgb(pal_rgb),
  .fb_addr(va),.fb_data(vd),.vga_r(r),.vga_g(g),.vga_b(b),.vga_hs(hs),.vga_vs(vs),.vblank(vb));
integer i;
task pal(input [7:0] k, input [11:0] c); begin @(negedge clk_cpu) pal_we=1; pal_idx=k; pal_rgb=c; @(negedge clk_cpu) pal_we=0; end endtask
task fbw(input [13:0] a, input [31:0] d); begin @(negedge clk_cpu) fen=1; fwe=4'hf; fa=a; fd=d; @(negedge clk_cpu) fen=0; fwe=0; end endtask
// sample pixels: hc/vc of the output are 2 clocks behind the counters
integer hcnt=0, vcnt=0, hsl=0, vsl=0, errs=0;
reg hs_d=1, vs_d=1;
always @(posedge clk_vga) begin
  hs_d<=hs; vs_d<=vs;
  if (!rst) begin
    hcnt = hcnt+1;
    if (hs_d && !hs) begin if (hsl && hcnt!=800) begin $display("bad H period %0d",hcnt); errs=errs+1; end hsl=1; hcnt=0; end
    if (vs_d && !vs) begin if (vsl && vcnt!=420000) begin $display("bad V period %0d",vcnt); errs=errs+1; end vsl=vsl+1; vcnt=0; end
    vcnt = vcnt+1;
  end
end
// check output pixel for screen position (x,y): it appears 2 clocks after counters hit it
task expect_px(input [9:0] x, input [9:0] y, input [11:0] c); begin
  wait(v.hc==x && v.vc==y); @(posedge clk_vga); @(posedge clk_vga); #1;
  if ({r,g,b}!==c) begin $display("pixel (%0d,%0d)=%h expected %h",x,y,{r,g,b},c); errs=errs+1; end
end endtask
initial begin
  pal(8'h00,12'h000); pal(8'h11,12'hF00); pal(8'h22,12'h0F0); pal(8'h33,12'h00F); pal(8'h44,12'hFFF); pal(8'h55,12'h123);
  fbw(0, 32'h44332211);            // pixels (0..3,0) = 11 22 33 44
  fbw(15999, 32'h55000000);        // pixel (319,199) = 55
  fbw(80, 32'h00000033);           // pixel (0,1) = 33
  #100 rst=0;
  expect_px(0,40,12'hF00); expect_px(1,40,12'hF00); expect_px(2,40,12'h0F0); expect_px(4,40,12'h00F);
  expect_px(6,40,12'hFFF); expect_px(0,41,12'hF00); expect_px(0,42,12'h00F); expect_px(639,439,12'h123);
  expect_px(0,39,12'h000); expect_px(0,440,12'h000);
  wait(vsl==3);
  $display("VGA test done, errors=%0d", errs); $finish;
end
endmodule
