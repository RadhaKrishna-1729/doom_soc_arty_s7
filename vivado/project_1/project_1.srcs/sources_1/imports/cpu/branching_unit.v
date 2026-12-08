
// branching_unit.v - logic for branching in execute stage

module branching_unit (
    input [2:0] funct3,
    input       Zero, ALUR31,
    output reg	 Branch
);

initial begin
    Branch = 1'b0;
end

//only zero flag is used compute branch taken or not(explained why in controller module)
always @(*) begin
	if (funct3[2:1] == 2'b00) Branch = (Zero ^ funct3[0]);
	else Branch = ~(Zero ^ funct3[0]);
end

endmodule
