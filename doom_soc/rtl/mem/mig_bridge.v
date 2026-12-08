
// mig_bridge.v - moves one 128-bit cache line between the CPU clock domain
// (100 MHz) and the MIG user-interface clock domain (ui_clk = 325/4 = 81.25 MHz),
// and drives the MIG 7-series *native* app interface.
//
// Why 128 bits: the Arty S7 DDR3L is x16. With the 4:1 PHY ratio and burst
// length 8, one MIG command moves 16 bits x 8 beats = 128 bits. That is one cache
// line, so every line fill / write-back is exactly one MIG command.
//
// CDC: request/acknowledge toggle handshake. The payload registers on each side
// are held stable while the toggle crosses (>= 2 destination clocks), so they are
// constrained with set_max_delay -datapath_only (see constraints/doom_soc.xdc).

module mig_bridge (
    // ---------------- CPU domain ----------------
    input              clk_cpu,
    input              rst_cpu,
    input              req,
    input              we,
    input      [27:4]  addr,
    input      [127:0] wdata,
    output             ack,        // 1-cycle pulse; rdata valid in the same cycle
    output     [127:0] rdata,

    // ---------------- MIG ui_clk domain ----------------
    input              ui_clk,
    input              ui_rst,
    input              init_calib_complete,
    output reg [27:0]  app_addr,
    output reg [2:0]   app_cmd,
    output reg         app_en,
    input              app_rdy,
    output reg [127:0] app_wdf_data,
    output reg         app_wdf_end,
    output     [15:0]  app_wdf_mask,
    output reg         app_wdf_wren,
    input              app_wdf_rdy,
    input      [127:0] app_rd_data,
    input              app_rd_data_valid
);

// ===================== CPU side =====================
(* KEEP = "true" *) reg         c_we    = 1'b0;
(* KEEP = "true" *) reg [27:4]  c_addr  = 24'b0;
(* KEEP = "true" *) reg [127:0] c_wdata = 128'b0;
reg        c_req_tgl = 1'b0;
reg        c_busy    = 1'b0;
(* ASYNC_REG = "TRUE" *) reg [1:0] c_ack_sync = 2'b0;
reg        c_ack_prev = 1'b0;
reg        u_ack_tgl  = 1'b0;
(* KEEP = "true" *) reg [127:0] u_rdata = 128'b0;

wire c_ack_edge = c_ack_sync[1] ^ c_ack_prev;

always @(posedge clk_cpu) begin
    c_ack_sync <= {c_ack_sync[0], u_ack_tgl};
    c_ack_prev <= c_ack_sync[1];
    if (rst_cpu) begin
        c_busy <= 1'b0;
    end else if (!c_busy && req) begin
        c_we      <= we;
        c_addr    <= addr;
        c_wdata   <= wdata;
        c_req_tgl <= ~c_req_tgl;
        c_busy    <= 1'b1;
    end else if (c_busy && c_ack_edge) begin
        c_busy    <= 1'b0;
    end
end

assign ack   = c_busy & c_ack_edge;
assign rdata = u_rdata;               // stable until the next request

// ===================== ui_clk side =====================
(* ASYNC_REG = "TRUE" *) reg [1:0] u_req_sync = 2'b0;
reg u_req_prev = 1'b0;
reg u_pend     = 1'b0;
wire u_req_edge = u_req_sync[1] ^ u_req_prev;

localparam U_IDLE = 2'd0, U_WR = 2'd1, U_RD = 2'd2, U_RDW = 2'd3;
reg [1:0] ustate = U_IDLE;
reg       cmd_done, dat_done;

assign app_wdf_mask = 16'h0000;     // whole line always written

always @(posedge ui_clk) begin
    u_req_sync <= {u_req_sync[0], c_req_tgl};
    u_req_prev <= u_req_sync[1];
    if (u_req_edge) u_pend <= 1'b1;

    if (ui_rst) begin
        ustate       <= U_IDLE;
        app_en       <= 1'b0;
        app_wdf_wren <= 1'b0;
        app_wdf_end  <= 1'b0;
        app_cmd      <= 3'b001;
        app_addr     <= 28'b0;
        cmd_done     <= 1'b0;
        dat_done     <= 1'b0;
    end else begin
        case (ustate)
            U_IDLE: if ((u_pend || u_req_edge) && init_calib_complete) begin
                u_pend   <= 1'b0;
                // byte address -> MIG address in 16-bit column units
                app_addr <= {1'b0, c_addr, 3'b000};
                cmd_done <= 1'b0;
                dat_done <= 1'b0;
                app_en   <= 1'b1;
                if (c_we) begin
                    app_cmd      <= 3'b000;           // write
                    app_wdf_data <= c_wdata;
                    app_wdf_wren <= 1'b1;
                    app_wdf_end  <= 1'b1;
                    ustate       <= U_WR;
                end else begin
                    app_cmd      <= 3'b001;           // read
                    ustate       <= U_RD;
                end
            end

            U_WR: begin
                if (app_en && app_rdy) begin
                    app_en   <= 1'b0;
                    cmd_done <= 1'b1;
                end
                if (app_wdf_wren && app_wdf_rdy) begin
                    app_wdf_wren <= 1'b0;
                    app_wdf_end  <= 1'b0;
                    dat_done     <= 1'b1;
                end
                if ((cmd_done || (app_en && app_rdy)) &&
                    (dat_done || (app_wdf_wren && app_wdf_rdy))) begin
                    u_ack_tgl <= ~u_ack_tgl;
                    ustate    <= U_IDLE;
                end
            end

            U_RD: if (app_rdy) begin
                app_en <= 1'b0;
                ustate <= U_RDW;
            end

            U_RDW: if (app_rd_data_valid) begin
                u_rdata   <= app_rd_data;
                u_ack_tgl <= ~u_ack_tgl;
                ustate    <= U_IDLE;
            end
        endcase
    end
end

endmodule
