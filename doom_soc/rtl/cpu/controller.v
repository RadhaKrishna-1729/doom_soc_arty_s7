
// controller.v - controller for RISC-V CPU

module controller (
    input [6:0]  op,
    input [2:0]  funct3,
    input        funct7b5,
    output       [1:0] ResultSrc,
    output       MemWrite,
    output       ALUSrc,
    output       RegWrite, Branch, Jump, Jalr,
    output [1:0] ImmSrc,
    output [3:0] ALUControl,
	 output 		  usesrs1, usesrs2
);

wire [1:0] ALUOp;
wire [2:0] alu_decider;
wire branchHandleFnc7b5;

main_decoder    md (op, funct3, ResultSrc, MemWrite, Branch,
                    ALUSrc, RegWrite, Jump, Jalr, ImmSrc, ALUOp, usesrs1, usesrs2);

// we check if the instruction is branch, if it is then we accordingly alter funct3 such that
// BEQ and BNE use sub operation, BGE and BLT use SLT operation and BGEU and BLTU use SLTU operation
// hence only the zero flag is required to check whether to branch or not
assign alu_decider = Branch ? {1'b0, funct3[2:1]} : funct3;
assign branchHandleFnc7b5 = Branch ? 1'b1 : funct7b5; //funct5 needs to be altered, since BEQ, BNE end up using ADD if not done

alu_decoder     ad (op[5], alu_decider, branchHandleFnc7b5, ALUOp, ALUControl);

endmodule
