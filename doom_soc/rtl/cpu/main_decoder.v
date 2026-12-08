
// main_decoder.v - logic for main decoder
// CHANGE: added SYSTEM opcode (1110011) so CSR instructions write rd with the
//         CSR read value (the value itself is muxed in by the CSR unit in the
//         execute stage). mret/ecall/ebreak/wfi have rd=x0 so the write is a no-op.

module main_decoder (
    input  [6:0] op,
    input  [2:0] funct3,
    output [1:0] ResultSrc,
    output       MemWrite, Branch, ALUSrc,
    output       RegWrite, Jump, Jalr,
    output [1:0] ImmSrc,
    output [1:0] ALUOp,
    output       usesrs1,
    output       usesrs2
);

reg [13:0] controls;

always @(*) begin
    casez (op)
        // RegWrite_ImmSrc_ALUSrc_MemWrite_ResultSrc_ALUOp_Jump_Jalr_Branch_usesrs1_usesrs2
        7'b0000011: controls = 14'b1_00_1_0_01_00_0_0_0_1_0; // load
        7'b0100011: controls = 14'b0_01_1_1_11_00_0_0_0_1_1; // store
        7'b0110011: controls = 14'b1_00_0_0_11_10_0_0_0_1_1; // R-type
        7'b1100011: controls = 14'b0_10_0_0_00_10_0_0_1_1_1; // branch
        7'b0010011: controls = 14'b1_00_1_0_11_10_0_0_0_1_0; // I-type ALU
        7'b1101111: controls = 14'b1_11_0_0_00_00_1_0_0_0_0; // jal
        7'b1100111: controls = 14'b1_00_1_0_00_00_0_1_0_1_0; // jalr
        7'b0?10111: controls = 14'b1_00_1_0_10_00_0_0_0_0_0; // lui or auipc
        7'b1110011: controls = 14'b1_00_1_0_11_00_0_0_0_1_0; // SYSTEM (csr*, mret)
        default:    controls = 14'b0_00_0_0_11_00_0_0_0_0_0; // fence etc -> nop
    endcase
end

// usesrs1/usesrs2: only stall on a load-use hazard if the instruction really
// reads that register field.
assign {RegWrite, ImmSrc, ALUSrc, MemWrite, ResultSrc, ALUOp, Jump, Jalr, Branch, usesrs1, usesrs2} = controls;

endmodule
