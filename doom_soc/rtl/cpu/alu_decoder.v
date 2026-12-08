
// alu_decoder.v - logic for ALU decoder

module alu_decoder (
    input            opb5,
    input [2:0]      funct3,
    input            funct7b5,
    input [1:0]      ALUOp,
    output reg [3:0] ALUControl
);

always @(*) begin
    case (ALUOp)
        2'b00: ALUControl = 4'b0000;             // addition
        2'b01: ALUControl = 4'b1000;             // subtraction
        default:
            case (funct3) // R-type or I-type ALU
                3'b000: begin
                    // True for R-type subtract
                    if   (funct7b5 & opb5) ALUControl = 4'b1000; //sub
                    else ALUControl = 4'b0000; // add, addi
                end
					 3'b101: begin
						if(funct7b5) ALUControl = 4'b0101; //sra
						else	ALUControl = 4'b1101;	//srl
					 end
                default: ALUControl = {1'b0, funct3}; 
            endcase
    endcase
end

endmodule

