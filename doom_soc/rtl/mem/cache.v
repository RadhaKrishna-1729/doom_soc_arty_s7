
// cache.v - direct-mapped, write-back / write-allocate cache in block RAM.
//
//   line size  : 16 bytes = 128 bits = exactly one MIG transaction
//                (16-bit DDR3 bus x burst of 8 = 128 bits)
//   lines      : 2^INDEX_BITS  (default 1024 -> 16 KB)
//   address    : 28-bit offset inside the 256 MB DDR3 window
//
// Timing seen by the CPU (this is the "2 cycles per access"):
//   cycle 1 (IDLE)   : request seen, tag + data RAMs are read
//   cycle 2 (LOOKUP) : tag compare; on a hit cpu_ready=1 (load data returned,
//                      or store bytes written into the line and the line marked dirty)
//   miss             : [write back dirty victim] -> refill from DDR3 -> retry
//
// The same module is used for the I-cache (cpu_we tied low, so nothing ever
// becomes dirty and the write-back path is trimmed by synthesis).
//
// After reset the cache spends 2^INDEX_BITS cycles invalidating its tags.

module cache #(parameter INDEX_BITS = 10) (
    input              clk,
    input              rst,
    // CPU side
    input              cpu_req,
    input              cpu_we,
    input      [27:0]  cpu_addr,
    input      [31:0]  cpu_wdata,
    input      [ 3:0]  cpu_be,
    output             cpu_ready,
    output     [31:0]  cpu_rdata,
    // memory side (one 128-bit line per transaction)
    output reg         mem_req,
    output reg         mem_we,
    output reg [27:4]  mem_addr,
    output reg [127:0] mem_wdata,
    input              mem_ack,
    input      [127:0] mem_rdata
);

localparam LINES    = 1 << INDEX_BITS;
localparam TAG_BITS = 28 - 4 - INDEX_BITS;
localparam TW       = TAG_BITS + 2;            // {valid, dirty, tag}

localparam S_INIT = 3'd0, S_IDLE = 3'd1, S_LOOKUP = 3'd2,
           S_WB   = 3'd3, S_RF   = 3'd4, S_RETRY  = 3'd5;

reg [2:0] state;
reg [INDEX_BITS-1:0] init_cnt;

// latched request
reg [27:0] l_addr;
reg        l_we;
reg [31:0] l_wdata;
reg [ 3:0] l_be;

wire [INDEX_BITS-1:0] cpu_idx = cpu_addr[INDEX_BITS+3:4];
wire [INDEX_BITS-1:0] l_idx   = l_addr[INDEX_BITS+3:4];
wire [TAG_BITS-1:0]   l_tag   = l_addr[27:INDEX_BITS+4];
wire [1:0]            l_word  = l_addr[3:2];

wire [INDEX_BITS-1:0] ram_idx = (state == S_INIT) ? init_cnt :
                                (state == S_IDLE) ? cpu_idx  : l_idx;

// ---------------- RAMs (synchronous read, read-first) ----------------------
wire [127:0] data_q;
reg  [TW-1:0] tag_q;

reg  [15:0]  data_we;
reg  [127:0] data_din;
reg          tag_we;
reg  [TW-1:0] tag_din;

bram_be #(.ADDR_BITS(INDEX_BITS), .NBYTES(16)) data_ram (
    .clk(clk), .en(1'b1), .we(data_we), .addr(ram_idx), .din(data_din), .dout(data_q)
);

(* ram_style = "block" *) reg [TW-1:0] tag_ram [0:LINES-1];
always @(posedge clk) begin
    if (tag_we) tag_ram[ram_idx] <= tag_din;
    tag_q <= tag_ram[ram_idx];
end

// ---------------- lookup ----------------------------------------------------
wire                q_valid = tag_q[TW-1];
wire                q_dirty = tag_q[TW-2];
wire [TAG_BITS-1:0] q_tag   = tag_q[TAG_BITS-1:0];
wire                hit     = (state == S_LOOKUP) && q_valid && (q_tag == l_tag);

assign cpu_ready = hit;
assign cpu_rdata = data_q[l_word*32 +: 32];

// ---------------- RAM write controls ----------------------------------------
always @(*) begin
    data_we  = 16'b0;
    data_din = {4{l_wdata}};
    tag_we   = 1'b0;
    tag_din  = {TW{1'b0}};
    case (state)
        S_INIT: begin
            tag_we  = 1'b1;
            tag_din = {TW{1'b0}};
        end
        S_LOOKUP: if (hit && l_we) begin
            data_we = {12'b0, l_be} << (l_word * 4);
            tag_we  = 1'b1;
            tag_din = {1'b1, 1'b1, l_tag};
        end
        S_RF: if (mem_ack) begin
            data_we  = 16'hFFFF;
            data_din = mem_rdata;
            tag_we   = 1'b1;
            tag_din  = {1'b1, 1'b0, l_tag};
        end
        default: ;
    endcase
end

// ---------------- state machine ---------------------------------------------
always @(posedge clk) begin
    if (rst) begin
        state    <= S_INIT;
        init_cnt <= {INDEX_BITS{1'b0}};
        mem_req  <= 1'b0;
        mem_we   <= 1'b0;
        mem_addr <= 24'b0;
        mem_wdata<= 128'b0;
        l_addr <= 28'b0; l_we <= 1'b0; l_wdata <= 32'b0; l_be <= 4'b0;
    end else begin
        case (state)
            S_INIT: begin
                init_cnt <= init_cnt + 1'b1;
                if (&init_cnt) state <= S_IDLE;
            end

            S_IDLE: if (cpu_req) begin
                l_addr  <= cpu_addr;
                l_we    <= cpu_we;
                l_wdata <= cpu_wdata;
                l_be    <= cpu_be;
                state   <= S_LOOKUP;
            end

            S_LOOKUP: begin
                if (hit) begin
                    state <= S_IDLE;
                end else if (q_valid && q_dirty) begin
                    // write back the victim line first
                    mem_req   <= 1'b1;
                    mem_we    <= 1'b1;
                    mem_addr  <= {q_tag, l_idx};
                    mem_wdata <= data_q;
                    state     <= S_WB;
                end else begin
                    mem_req  <= 1'b1;
                    mem_we   <= 1'b0;
                    mem_addr <= l_addr[27:4];
                    state    <= S_RF;
                end
            end

            S_WB: if (mem_ack) begin
                mem_req  <= 1'b0;
                mem_we   <= 1'b0;
                state    <= S_RF;
            end

            S_RF: begin
                if (!mem_req) begin
                    // start the refill one cycle after the write-back finished
                    mem_req  <= 1'b1;
                    mem_addr <= l_addr[27:4];
                end else if (mem_ack) begin
                    mem_req <= 1'b0;
                    state   <= S_RETRY;   // line written into RAM on this edge
                end
            end

            S_RETRY: state <= S_LOOKUP;   // RAMs re-read at l_idx this cycle

            default: state <= S_IDLE;
        endcase
    end
end

endmodule
