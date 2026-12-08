
// riscv_cpu.v - pipelined RV32I (+Zicsr subset, machine external interrupt)
// Memories are external and accessed through request/ready ports.

module riscv_cpu (
    input         clk, reset,
    // instruction port
    output        imem_req,
    output [31:0] imem_addr,
    input  [31:0] imem_rdata,
    input         imem_ready,
    // data port
    output        dmem_req,
    output        dmem_we,
    output [31:0] dmem_addr,
    output [31:0] dmem_wdata,
    output [ 3:0] dmem_be,
    input  [31:0] dmem_rdata,
    input         dmem_ready,
    // interrupt (level, active high)
    input         irq_ext,
    // debug
    output [31:0] Result, PCW, ALUResultW, WriteDataW
);

wire        ALUSrc, RegWrite, Branch, Jump, Jalr, MemWrite, usesrs1, usesrs2;
wire [1:0]  ResultSrc, ImmSrc;
wire [3:0]  ALUControl;
wire [31:0] InstrD;

controller c (InstrD[6:0], InstrD[14:12], InstrD[30],
              ResultSrc, MemWrite, ALUSrc,
              RegWrite, Branch, Jump, Jalr, ImmSrc, ALUControl, usesrs1, usesrs2);

datapath dp (
    .clk(clk), .reset(reset),
    .ResultSrc(ResultSrc), .ALUSrc(ALUSrc), .RegWrite(RegWrite), .ImmSrc(ImmSrc),
    .ALUControl(ALUControl), .Branch(Branch), .Jump(Jump), .Jalr(Jalr), .MemWrite(MemWrite),
    .usesrs1(usesrs1), .usesrs2(usesrs2), .InstrD(InstrD),
    .imem_req(imem_req), .imem_addr(imem_addr), .imem_rdata(imem_rdata), .imem_ready(imem_ready),
    .dmem_req(dmem_req), .dmem_we(dmem_we), .dmem_addr(dmem_addr), .dmem_wdata(dmem_wdata),
    .dmem_be(dmem_be), .dmem_rdata(dmem_rdata), .dmem_ready(dmem_ready),
    .irq_ext(irq_ext),
    .Result(Result), .PCW(PCW), .ALUResultW(ALUResultW), .WriteDataW(WriteDataW)
);

endmodule
