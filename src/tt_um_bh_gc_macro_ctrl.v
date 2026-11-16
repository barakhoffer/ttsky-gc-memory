/*
 * Copyright (c) 2026 Barak Hoffer
 * SPDX-License-Identifier: Apache-2.0
 * Refresh controller for tt_um_bh_gc_macro.
 * Clock 20 ns; read 4 ns, write 2 ns,
 * precharge 2 ns; every row refreshed within 0.5 x 45 us.
 */
`timescale 1ns/1ps
module tt_um_bh_gc_macro_ctrl #(
    parameter ADDR_BITS = 4,
    parameter BYTE_BITS = 3,
    parameter BYTES = 7,
    parameter BYTE = 8,
    parameter COLS = 56,
    parameter ROWS = 16,              // rows per bank
    parameter READ_CYCLES = 1,
    parameter WRITE_CYCLES = 1,
    parameter PRECHARGE_CYCLES = 1,
    parameter REFRESH_CYCLES = 70
) (
    input  clk,
    input  rst_n,
    // user side: a request is taken on a clock edge where busy is low
    input  req,
    input  we,
    input  [ADDR_BITS+BYTE_BITS-1:0] addr,  // {row, byte}
    input  [BYTE-1:0] din,
    output reg [BYTE-1:0] dout,
    output reg dout_valid,
    output busy,
    // macro side
    output reg m_re,
    output reg m_we,
    output [BYTES-1:0] m_pch,      // a byte's precharge (low: on)
    output m_pch_rep,              // the replica column's: never back on early, so rdy holds
    output [ADDR_BITS-1:0] m_addr,
    output [COLS-1:0] m_din,
    input  [COLS-1:0] m_dout
);
    localparam S_IDLE = 3'd0, S_READ = 3'd1, S_HOLD = 3'd2, S_WRITE = 3'd3, S_PRE = 3'd4, S_ARM = 3'd5;
    reg [2:0] state;
    reg [0:0] count;
    reg [6:0] tick;
    reg pending, refreshing, writing;
    reg masked;                // a byte write
    reg open_q;                // a byte write's written bytes' precharge back on (wmask holds)
    reg pch_q;
    wire [BYTE_BITS-1:0] bsel = addr[BYTE_BITS-1:0];
    wire [BYTES-1:0] wmask = {{BYTES-1{1'b0}}, 1'b1} << bsel;  // one byte (past the row: none)
    assign m_pch = {BYTES{pch_q}} & ~({BYTES{open_q}} & wmask);
    assign m_pch_rep = pch_q;
    reg [3:0] ref_row;

    // the user's address and data go to the macro as they are (held until busy falls); a refresh
    // switches the address to its row a cycle before re rises (S_ARM), and back after it ends
    assign m_addr = refreshing ? ref_row : addr[ADDR_BITS+BYTE_BITS-1:BYTE_BITS];
    wire [COLS-1:0] macro_dout = m_dout;
    // the macro's write driver inverts din: a write stores ~din, a read returns what is stored.
    // A refresh drives din high: the macro writes each column's sensed bit back itself. Outside a
    // user write din is high too (the write bit lines low: see the generator's comment).
    reg din_q;
    wire din_on = din_q || (state == S_IDLE && !pending && req && we);
    wire [BYTES-1:0] wen = wmask & {BYTES{din_q}};
    wire [COLS-1:0] wbits;  // wen, a bit a column
    genvar gb;
    generate for (gb = 0; gb < BYTES; gb = gb + 1) begin : g_wbits
        assign wbits[gb*BYTE +: BYTE] = {BYTE{wen[gb]}};
    end endgenerate
    wire [COLS-1:0] macro_din = ~({BYTES{din}} & wbits);  // (a byte write: the others high)
    assign m_din = macro_din;

    // reset: asserted at once, released on the clock (two flops), so no flop sees rst_n's
    // release close to an edge; busy until then
    reg [1:0] rst_sync;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) rst_sync <= 2'b00;
        else rst_sync <= {rst_sync[0], 1'b1};
    end
    wire rst_q = rst_sync[1];
    assign busy = !rst_q || (state != S_IDLE) || pending;

    always @(posedge clk or negedge rst_q) begin
        if (!rst_q) begin
            tick <= 0;
            pending <= 1'b0;
        end else begin
            // a tick arriving as a refresh starts is the next row's, so it wins
            if (tick == REFRESH_CYCLES - 1) begin
                tick <= 0;
                pending <= 1'b1;
            end else begin
                tick <= tick + 1'b1;
                if (state == S_IDLE && pending) pending <= 1'b0;
            end
        end
    end

    // dout: a latch, open while clk is low in a user read's last cycle and closing on the edge that
    // ends the read -- where a flop would take the data (the macro's dout holds until pch falls,
    // after that edge); it then holds until the next read. Its enable is a flop, which changes only
    // after a rising edge, while clk is high: it cannot glitch open, and it has half a cycle.
    reg dout_open_q;  // high through a user read's last cycle (set by the edge that starts it)
    wire dout_open = !clk && dout_open_q;
    // verilator lint_off LATCH
    // (a byte port: the request's byte; a byte past the row reads 0)
    always @(*) if (dout_open) dout = bsel < BYTES ? macro_dout[bsel*BYTE +: BYTE] : {BYTE{1'b0}};  // intended
    // verilator lint_on LATCH

    always @(posedge clk or negedge rst_q) begin
        if (!rst_q) begin
            state <= S_IDLE;
            count <= 0;
            refreshing <= 1'b0;
            writing <= 1'b0;
            masked <= 1'b0;
            open_q <= 1'b0;
            ref_row <= 0;

            dout_valid <= 1'b0;
            dout_open_q <= 1'b0;
            din_q <= 1'b0;
            m_re <= 1'b0;
            m_we <= 1'b0;
            pch_q <= 1'b0;
        end else begin
            dout_valid <= 1'b0;
            dout_open_q <= 1'b0;
            case (state)
            S_IDLE: begin
                if (pending) begin
                    // the refresh row onto the address a cycle ahead of re
                    refreshing <= 1'b1;
                    writing <= 1'b0;
                    state <= S_ARM;
                end else if (req) begin
                    refreshing <= 1'b0;
                    writing <= we;
                    if (we && !(&wmask)) begin
                        // a byte write: a refresh's read first, every read bit line held
                        masked <= 1'b1;
                        m_re <= 1'b1;
                        pch_q <= 1'b1;
                        din_q <= 1'b1;
                        count <= READ_CYCLES - 1;
                        state <= S_READ;
                    end else if (we) begin
                        m_we <= 1'b1;
                        din_q <= 1'b1;
                        count <= WRITE_CYCLES - 1;
                        state <= S_WRITE;
                    end else begin
                        m_re <= 1'b1;
                        pch_q <= 1'b1;
                        count <= READ_CYCLES - 1;
                        dout_open_q <= READ_CYCLES == 1;
                        state <= S_READ;
                    end
                end
            end
            S_READ: if (count != 0) begin
                count <= count - 1'b1;
                dout_open_q <= !refreshing && !masked && count == 1;
            end else begin
                // the read is over (the macro cut its word line off itself); precharge still off, so the bit lines hold
                m_re <= 1'b0;
                if (refreshing || masked) begin
                    state <= S_HOLD;
                    // a byte write: the written bytes' read bit lines precharged again first, from
                    // the next cycle (re must be off inside the macro before the replica's segment
                    // is precharged: rdy falling with re still up would turn the read back on)
                    if (masked) count <= PRECHARGE_CYCLES;
                end
                else begin
                    dout_valid <= 1'b1;
                    pch_q <= 1'b0;
                    count <= PRECHARGE_CYCLES - 1;
                    state <= S_PRE;
                end
            end
            S_ARM: begin
                m_re <= 1'b1;
                pch_q <= 1'b1;
                count <= READ_CYCLES - 1;
                state <= S_READ;
            end
            // one cycle between the read word line falling and the write's rising (a byte write:
            // one, then PRECHARGE_CYCLES of its written bytes' precharge)
            S_HOLD: if (masked && count != 0) begin
                open_q <= 1'b1;
                count <= count - 1'b1;
            end else begin
                m_we <= 1'b1;
                count <= WRITE_CYCLES - 1;
                state <= S_WRITE;
            end
            S_WRITE: if (count != 0) count <= count - 1'b1; else begin
                m_we <= 1'b0;
                count <= (refreshing || masked) ? PRECHARGE_CYCLES : PRECHARGE_CYCLES - 1;  // a refresh drops pch next cycle
                state <= S_PRE;
            end
            S_PRE: if (count != 0) begin
                count <= count - 1'b1;
                pch_q <= 1'b0;
            end else begin
                // (the next refresh row only now: re and we are down, so the address may move)
                if (refreshing) begin
            ref_row <= (ref_row == ROWS - 1) ? 0 : ref_row + 1'b1;
                end
                refreshing <= 1'b0;
                masked <= 1'b0;
                open_q <= 1'b0;
                din_q <= 1'b0;
                state <= S_IDLE;
            end
            default: state <= S_IDLE;
            endcase
        end
    end
endmodule
