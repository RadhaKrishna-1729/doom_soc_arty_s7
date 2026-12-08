
// datapath.v - 5-stage RV32I pipeline (Zicsr subset + machine external interrupt)
//
// What changed from the original version
//  1. Memories are no longer combinational. Instruction fetch and data access go
//     through request/ready ports (imem_*, dmem_*). A hit in the caches / boot ROM
//     / MMIO / framebuffer answers in 2 cycles; a DDR3 miss takes longer. The whole
//     pipeline freezes (adv = 0) until BOTH ports have their answer for the current
//     cycle. Each port latches its answer (i_done/d_done) so a request is never
//     issued twice while the other port is still busy (important for MMIO stores).
//  2. Load/store unit moved into the CPU: stores produce byte enables + lane-shifted
//     data, loads are extracted/sign-extended here (fixes lh/sh at offset 2).
//  3. CSR unit in the execute stage: mstatus, mie, mip, mtvec, mscratch, mepc,
//     mcause, mcycle(h)/cycle(h)/time(h), misa, mhartid. Instructions: csrrw/s/c,
//     csrrwi/si/ci, mret. ecall/ebreak/wfi/fence are treated as nops.
//  4. Machine external interrupt: taken between decode and execute. The instruction
//     in decode is squashed and its PC saved in mepc; everything older completes,
//     so the interrupt is precise.

module datapath (
    input         clk, reset,
    // control from decoder (decode stage)
    input [1:0]   ResultSrc,
    input         ALUSrc, RegWrite,
    input [1:0]   ImmSrc,
    input [3:0]   ALUControl,
    input         Branch, Jump, Jalr, MemWrite,
    input         usesrs1, usesrs2,
    output [31:0] InstrD,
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
    // interrupt
    input         irq_ext,
    // debug
    output [31:0] Result,
    output reg [31:0] PCW, ALUResultW, WriteDataW
);

// ---------------------------------------------------------------------------
// Global advance: the pipeline moves only when both ports have their data
// ---------------------------------------------------------------------------
reg         i_done, d_done;
reg  [31:0] i_buf,  d_buf;
wire        imem_ok;
wire        dmem_ok;
wire        adv = imem_ok & dmem_ok;

wire [31:0] PCNext, PCPlus4;
wire [31:0] ImmExt, SrcA, SrcB, WriteData, ALUResult;
wire        Zero, TakeBranch, PCSrcE, utype;
wire        lwStall, StallF, StallD, FlushD, FlushE;
wire        take_irq;
wire        mretE_redirect;

assign utype = (ResultSrc == 2'b10);

// ---------------------------------------------------------------------------
// Fetch
// ---------------------------------------------------------------------------
reg  [31:0] PC;
assign PCPlus4 = PC + 32'd4;

assign imem_addr = PC;
assign imem_req  = ~reset & ~i_done;
assign imem_ok   = i_done | imem_ready;
wire [31:0] InstrF = i_done ? i_buf : imem_rdata;

always @(posedge clk) begin
    if (reset)          begin i_done <= 1'b0; i_buf <= 32'b0; end
    else if (adv)       i_done <= 1'b0;
    else if (imem_ready) begin i_done <= 1'b1; i_buf <= imem_rdata; end
end

// ---------------------------------------------------------------------------
// Pipeline register 1: Fetch | Decode
// ---------------------------------------------------------------------------
reg [31:0] InstrD_r, PCD;
reg        validD;
assign InstrD = InstrD_r;

always @(posedge clk) begin
    if (reset) begin
        InstrD_r <= 32'b0; PCD <= 32'b0; validD <= 1'b0;
    end else if (adv) begin
        if (FlushD) begin
            InstrD_r <= 32'b0; PCD <= 32'b0; validD <= 1'b0;
        end else if (!StallD) begin
            InstrD_r <= InstrF; PCD <= PC; validD <= 1'b1;
        end
    end
end

// ---------------------------------------------------------------------------
// Decode
// ---------------------------------------------------------------------------
reg        RegWriteW;
reg  [4:0] RdW;
reg_file   rf  (clk, RegWriteW, InstrD[19:15], InstrD[24:20], RdW, Result, SrcA, WriteData);
imm_extend ext (InstrD[31:7], ImmSrc, utype, ImmExt);

wire sysD  = (InstrD[6:0] == 7'b1110011);
wire csrD  = sysD & (InstrD[14:12] != 3'b000);
wire mretD = (InstrD == 32'h30200073);
wire memRdD = (ResultSrc == 2'b01);

// ---------------------------------------------------------------------------
// Pipeline register 2: Decode | Execute
// ---------------------------------------------------------------------------
reg [4:0]  Rs1E, Rs2E, RdE;
reg [31:0] PCE, ImmExtE, RD1E, RD2E;
reg        RegWriteE, JumpE, BranchE, MemWriteE, AluSrcE, JalrE, auipc, utypeE;
reg        csrE, mretE;
reg [1:0]  ResultSrcE;
reg [3:0]  ALUControlE;
reg [2:0]  fnct3;
reg [11:0] csrAddrE;

always @(posedge clk) begin
    if (reset || (adv && FlushE)) begin
        RD1E <= 32'b0; RD2E <= 32'b0;
        Rs1E <= 5'b0;  Rs2E <= 5'b0; RdE <= 5'b0;
        PCE <= 32'b0;  auipc <= 1'b0; fnct3 <= 3'b0;
        ImmExtE <= 32'b0;
        RegWriteE <= 1'b0; JumpE <= 1'b0; BranchE <= 1'b0; MemWriteE <= 1'b0;
        ResultSrcE <= 2'b00; ALUControlE <= 4'b0; AluSrcE <= 1'b0;
        JalrE <= 1'b0; utypeE <= 1'b0; csrE <= 1'b0; mretE <= 1'b0; csrAddrE <= 12'b0;
    end else if (adv) begin
        RD1E <= SrcA;           RD2E <= WriteData;
        Rs1E <= InstrD[19:15];  Rs2E <= InstrD[24:20]; RdE <= InstrD[11:7];
        PCE <= PCD;             auipc <= ~InstrD[5];   fnct3 <= InstrD[14:12];
        ImmExtE <= ImmExt;
        RegWriteE <= RegWrite;  JumpE <= Jump; BranchE <= Branch; MemWriteE <= MemWrite;
        ResultSrcE <= ResultSrc; ALUControlE <= ALUControl; AluSrcE <= ALUSrc;
        JalrE <= Jalr;          utypeE <= utype;
        csrE <= csrD;           mretE <= mretD;        csrAddrE <= InstrD[31:20];
    end
end

// ---------------------------------------------------------------------------
// Execute
// ---------------------------------------------------------------------------
wire [31:0] ResultM;
reg  [1:0]  ForwardAE, ForwardBE;
wire [31:0] FRD1E, FRD2E, PCBJ, input_a, PCBranchJalrJal;

mux3 #(32) alu_sel_b(RD2E, Result, ResultM, ForwardBE, FRD2E);
mux3 #(32) alu_sel_a(RD1E, Result, ResultM, ForwardAE, FRD1E);
mux3 #(32) srcamux  (32'b0, PCE, FRD1E, {~utypeE, auipc}, input_a);
mux2 #(32) srcbmux  (FRD2E, ImmExtE, AluSrcE, SrcB);

alu            alu (input_a, SrcB, ALUControlE, ALUResult, Zero);
adder #(32)    BranchJalpc(PCE, ImmExtE, PCBJ);
mux2 #(32)     jalrmux(PCBJ, {ALUResult[31:1], 1'b0}, JalrE, PCBranchJalrJal);
branching_unit bu (fnct3, Zero, ALUResult[31], TakeBranch);

// ------------------------------- CSR unit ----------------------------------
reg        mstatus_mie, mstatus_mpie;
reg        mie_meie, mie_mtie, mie_msie;
reg [31:0] mtvec, mscratch, mepc, mcause;
reg [63:0] mcycle;
reg [31:0] csr_rdata;

always @(*) begin
    case (csrAddrE)
        12'h300: csr_rdata = {19'b0, 2'b11, 3'b0, mstatus_mpie, 3'b0, mstatus_mie, 3'b0};
        12'h301: csr_rdata = 32'h40000100;                      // misa: RV32I
        12'h304: csr_rdata = {20'b0, mie_meie, 3'b0, mie_mtie, 3'b0, mie_msie, 3'b0};
        12'h305: csr_rdata = mtvec;
        12'h340: csr_rdata = mscratch;
        12'h341: csr_rdata = mepc;
        12'h342: csr_rdata = mcause;
        12'h344: csr_rdata = {20'b0, irq_ext, 11'b0};          // mip.MEIP
        12'hB00, 12'hC00, 12'hC01: csr_rdata = mcycle[31:0];
        12'hB80, 12'hC80, 12'hC81: csr_rdata = mcycle[63:32];
        default: csr_rdata = 32'b0;                             // mhartid etc = 0
    endcase
end

wire [31:0] csr_src  = fnct3[2] ? {27'b0, Rs1E} : FRD1E;
wire        csr_wen  = csrE & ((fnct3[1:0] == 2'b01) | (Rs1E != 5'd0));
reg  [31:0] csr_wdata;
always @(*) begin
    case (fnct3[1:0])
        2'b01:   csr_wdata = csr_src;
        2'b10:   csr_wdata = csr_rdata |  csr_src;
        2'b11:   csr_wdata = csr_rdata & ~csr_src;
        default: csr_wdata = csr_rdata;
    endcase
end

assign mretE_redirect = mretE;

always @(posedge clk) begin
    if (reset) begin
        mstatus_mie <= 1'b0; mstatus_mpie <= 1'b0;
        mie_meie <= 1'b0; mie_mtie <= 1'b0; mie_msie <= 1'b0;
        mtvec <= 32'b0; mscratch <= 32'b0; mepc <= 32'b0; mcause <= 32'b0;
        mcycle <= 64'b0;
    end else begin
        mcycle <= mcycle + 64'd1;
        if (adv) begin
            if (take_irq) begin
                mepc         <= PCD;
                mcause       <= 32'h8000000B;          // machine external interrupt
                mstatus_mpie <= mstatus_mie;
                mstatus_mie  <= 1'b0;
            end else if (mretE) begin
                mstatus_mie  <= mstatus_mpie;
                mstatus_mpie <= 1'b1;
            end
            if (csr_wen) begin
                case (csrAddrE)
                    12'h300: begin mstatus_mie <= csr_wdata[3]; mstatus_mpie <= csr_wdata[7]; end
                    12'h304: begin mie_meie <= csr_wdata[11]; mie_mtie <= csr_wdata[7]; mie_msie <= csr_wdata[3]; end
                    12'h305: mtvec    <= {csr_wdata[31:2], 2'b00};   // direct mode only
                    12'h340: mscratch <= csr_wdata;
                    12'h341: mepc     <= {csr_wdata[31:2], 2'b00};
                    12'h342: mcause   <= csr_wdata;
                    12'hB00: mcycle[31:0]  <= csr_wdata;
                    12'hB80: mcycle[63:32] <= csr_wdata;
                    default: ;
                endcase
            end
        end
    end
end

// Interrupt: taken when the decode stage holds a real instruction that is not
// going to be killed by a redirect, and no CSR/mret is in execute.
wire irq_pending = irq_ext & mstatus_mie & mie_meie;
assign take_irq  = irq_pending & validD & ~PCSrcE & ~mretE & ~csrE & ~lwStall;

// ---------------------------------------------------------------------------
// Pipeline register 3: Execute | Memory
// ---------------------------------------------------------------------------
reg [31:0] AluResultM, WriteDataM, PCM;
reg        RegWriteM, MemWriteM;
reg [1:0]  ResultSrcM;
reg [4:0]  RdM;
reg [2:0]  fnct3M;

always @(posedge clk) begin
    if (reset) begin
        AluResultM <= 32'b0; WriteDataM <= 32'b0; RegWriteM <= 1'b0; MemWriteM <= 1'b0;
        ResultSrcM <= 2'b0;  PCM <= 32'b0; RdM <= 5'b0; fnct3M <= 3'b0;
    end else if (adv) begin
        AluResultM <= csrE ? csr_rdata : ALUResult;
        WriteDataM <= FRD2E;
        RegWriteM  <= RegWriteE;
        MemWriteM  <= MemWriteE;
        ResultSrcM <= ResultSrcE;
        PCM        <= PCE;
        RdM        <= RdE;
        fnct3M     <= fnct3;
    end
end

// ---------------------------------------------------------------------------
// Memory stage: load/store unit
// ---------------------------------------------------------------------------
wire memRdM  = (ResultSrcM == 2'b01);
wire memOpM  = memRdM | MemWriteM;
wire [1:0] bo = AluResultM[1:0];

assign dmem_req  = memOpM & ~d_done & ~reset;
assign dmem_we   = MemWriteM;
assign dmem_addr = {AluResultM[31:2], 2'b00};
assign dmem_ok   = ~memOpM | d_done | dmem_ready;

reg [31:0] st_data;
reg [3:0]  st_be;
always @(*) begin
    case (fnct3M[1:0])
        2'b00:   begin st_data = {4{WriteDataM[7:0]}};  st_be = 4'b0001 << bo; end           // sb
        2'b01:   begin st_data = {2{WriteDataM[15:0]}}; st_be = bo[1] ? 4'b1100 : 4'b0011; end // sh
        default: begin st_data = WriteDataM;            st_be = 4'b1111; end                 // sw
    endcase
end
assign dmem_wdata = st_data;
assign dmem_be    = st_be;

always @(posedge clk) begin
    if (reset)            begin d_done <= 1'b0; d_buf <= 32'b0; end
    else if (adv)         d_done <= 1'b0;
    else if (dmem_ready)  begin d_done <= 1'b1; d_buf <= dmem_rdata; end
end

wire [31:0] rword = d_done ? d_buf : dmem_rdata;
wire [7:0]  rbyte = rword >> {bo, 3'b000};
wire [15:0] rhalf = bo[1] ? rword[31:16] : rword[15:0];
reg  [31:0] ReadData;
always @(*) begin
    case (fnct3M)
        3'b000:  ReadData = {{24{rbyte[7]}},  rbyte};   // lb
        3'b001:  ReadData = {{16{rhalf[15]}}, rhalf};   // lh
        3'b100:  ReadData = {24'b0, rbyte};             // lbu
        3'b101:  ReadData = {16'b0, rhalf};             // lhu
        default: ReadData = rword;                      // lw
    endcase
end

// result chosen in memory stage so it can be forwarded
mux3 #(32) resultmux(PCM + 32'd4, ReadData, AluResultM, ResultSrcM, ResultM);

// ---------------------------------------------------------------------------
// Pipeline register 4: Memory | Writeback
// ---------------------------------------------------------------------------
reg [31:0] ResultW;
always @(posedge clk) begin
    if (reset) begin
        ResultW <= 32'b0; RdW <= 5'b0; RegWriteW <= 1'b0;
        PCW <= 32'b0; WriteDataW <= 32'b0; ALUResultW <= 32'b0;
    end else if (adv) begin
        ResultW    <= ResultM;
        RdW        <= RdM;
        RegWriteW  <= RegWriteM;
        PCW        <= PCM;
        WriteDataW <= WriteDataM;
        ALUResultW <= AluResultM;
    end
end
assign Result = ResultW;

// ---------------------------------------------------------------------------
// Hazard unit
// ---------------------------------------------------------------------------
always @(*) begin
    if      ((Rs1E == RdM) && RegWriteM && (RdM != 0)) ForwardAE = 2'b10;
    else if ((Rs1E == RdW) && RegWriteW && (RdW != 0)) ForwardAE = 2'b01;
    else                                               ForwardAE = 2'b00;

    if      ((Rs2E == RdM) && RegWriteM && (RdM != 0)) ForwardBE = 2'b10;
    else if ((Rs2E == RdW) && RegWriteW && (RdW != 0)) ForwardBE = 2'b01;
    else                                               ForwardBE = 2'b00;
end

assign lwStall = (ResultSrcE == 2'b01) & (RdE != 5'd0) &
                 (((InstrD[19:15] == RdE) & usesrs1) | ((InstrD[24:20] == RdE) & usesrs2));

assign PCSrcE = (BranchE & TakeBranch) | JalrE | JumpE;

assign StallF = lwStall;
assign StallD = lwStall;
assign FlushE = lwStall | PCSrcE | mretE | take_irq;
assign FlushD = PCSrcE | mretE | take_irq;

// ---------------------------------------------------------------------------
// PC register
// ---------------------------------------------------------------------------
assign PCNext = mretE    ? mepc :
                PCSrcE   ? PCBranchJalrJal :
                take_irq ? mtvec :
                PCPlus4;

always @(posedge clk) begin
    if (reset)                     PC <= 32'h0000_0000;   // boot ROM
    else if (adv && (!StallF || PCSrcE || mretE)) PC <= PCNext;
end

endmodule
