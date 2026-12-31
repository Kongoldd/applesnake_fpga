// =====================================================================
// apple_core.v -- Apple Snake game rules.
//   * 21x16 board, cell index = y*21 + x, cell = {y[3:0], x[4:0]}
//   * snake list: snk[0]=head .. snk[len-1]=tail, max 16 cells
//   * start: head=(hdr_hx,hdr_hy), body=(hx-1,hy), tail=(hx-2,hy)
//   * move: target blocked by dirt(1)/head(5)/any snake cell (including
//     the tail); out of board = blocked; stone(4): push if the cell beyond
//     is empty and not a snake cell, then the stone falls down cell by cell
//     (stops on any non-empty terrain or any snake cell, falls out -> gone)
//   * apple(3) grows the snake; exit(2) wins immediately after the move
//   * gravity: after every move, if NO snake cell has a support below
//     (terrain code != 0 directly under it) the whole snake drops one
//     row and the check repeats; any cell crossing row 15 -> death
//   * synchronous terrain read: address issued, one wait cycle (aw),
//     then the data is used.
// =====================================================================
`ifndef APPLE_CORE_V
`define APPLE_CORE_V

module apple_core(
    input  wire         clk,
    input  wire         rst,
    input  wire         start,
    input  wire         mv_up_s,
    input  wire         mv_dn_s,
    input  wire         mv_lf_s,
    input  wire         mv_rt_s,
    input  wire [4:0]   hdr_hx,
    input  wire [3:0]   hdr_hy,
    output reg  [8:0]   rd_addr,
    input  wire [2:0]   rd_data,
    output reg          wr_en,
    output reg  [8:0]   wr_addr,
    output reg  [2:0]   wr_data,
    output reg  [143:0] snake_flat,
    output reg  [4:0]   len,
    output reg  [7:0]   apples,
    output reg  [4:0]   head_x,
    output reg  [3:0]   head_y,
    output reg          win_pulse,
    output reg          death_pulse
);
    localparam ST_IDLE  = 4'd0,
               ST_CHK   = 4'd1,
               ST_PUSH  = 4'd2,
               ST_MV    = 4'd3,
               ST_SF1   = 4'd4,
               ST_SF2   = 4'd5,
               ST_G0    = 4'd6,
               ST_G1    = 4'd7,
               ST_G2    = 4'd8,
               ST_WINP  = 4'd9,
               ST_DEATHP= 4'd10;

    reg [3:0] st;
    reg [8:0] snk [0:15];
    reg [1:0] dir;        // 0 up, 1 down, 2 left, 3 right
    reg [4:0] tx;
    reg [3:0] ty;
    reg [4:0] bx;
    reg [3:0] by;
    reg       grow, win_move, pushed, bnd_out;
    reg       aw;
    reg [4:0] sf_x;       // stone fall column
    reg [4:0] sf_r;       // stone fall scan row (0..16)
    reg [4:0] gi;
    reg       sup;
    integer   k;

    // ---- helpers -------------------------------------------------------
    function [8:0] addr9;
        input [4:0] x;
        input [3:0] y;
        begin
            addr9 = ({5'd0, y} * 5'd21) + {4'd0, x};
        end
    endfunction

    // body hit excluding the tail (index len-1)
    function body_hit;
        input [4:0] xx;
        input [4:0] yy;
        integer i;
        begin
            body_hit = 1'b0;
            for (i = 0; i < 15; i = i + 1)
                if ((i < (len - 1)) && (snk[i] == {yy[3:0], xx}))
                    body_hit = 1'b1;
        end
    endfunction

    // any snake cell (head, body or tail)
    function snake_hit;
        input [4:0] xx;
        input [4:0] yy;
        integer i;
        begin
            snake_hit = 1'b0;
            for (i = 0; i < 16; i = i + 1)
                if ((i < len) && (snk[i] == {yy[3:0], xx}))
                    snake_hit = 1'b1;
        end
    endfunction

    // is any snake cell on the bottom row (15)?
    function bottom_hit;
        input dummy;
        integer i;
        begin
            bottom_hit = 1'b0;
            for (i = 0; i < 16; i = i + 1)
                if ((i < len) && (snk[i][8:5] == 4'd15))
                    bottom_hit = 1'b1;
        end
    endfunction

    always @(posedge clk) begin
        if (rst) begin
            st <= ST_IDLE;
            len <= 5'd0;
            apples <= 8'd0;
            head_x <= 5'd0;
            head_y <= 4'd0;
            rd_addr <= 9'd0;
            wr_en <= 1'b0;
            wr_addr <= 9'd0;
            wr_data <= 3'd0;
            win_pulse <= 1'b0;
            death_pulse <= 1'b0;
            aw <= 1'b0;
            grow <= 1'b0;
            win_move <= 1'b0;
            pushed <= 1'b0;
            bnd_out <= 1'b0;
            dir <= 2'd0;
            tx <= 5'd0;
            ty <= 4'd0;
            bx <= 5'd0;
            by <= 4'd0;
            sf_x <= 5'd0;
            sf_r <= 5'd0;
            gi <= 5'd0;
            sup <= 1'b0;
            for (k = 0; k < 16; k = k + 1) snk[k] <= 9'd0;
        end else begin
            wr_en <= 1'b0;
            win_pulse <= 1'b0;
            death_pulse <= 1'b0;

            case (st)
                ST_IDLE: begin
                    if (start) begin
                        snk[0] <= {hdr_hy, hdr_hx};
                        snk[1] <= {hdr_hy, hdr_hx - 5'd1};
                        snk[2] <= {hdr_hy, hdr_hx - 5'd2};
                        len <= 5'd3;
                        apples <= 8'd0;
                        head_x <= hdr_hx;
                        head_y <= hdr_hy;
                    end else if (mv_up_s || mv_dn_s || mv_lf_s || mv_rt_s) begin
                        // target = head + one step
                        if (mv_up_s) begin
                            dir <= 2'd0; tx <= head_x; ty <= head_y - 4'd1;
                            if (head_y != 4'd0) begin
                                rd_addr <= addr9(head_x, head_y - 4'd1);
                                aw <= 1'b1; st <= ST_CHK;
                            end
                        end else if (mv_dn_s) begin
                            dir <= 2'd1; tx <= head_x; ty <= head_y + 4'd1;
                            if (head_y != 4'd15) begin
                                rd_addr <= addr9(head_x, head_y + 4'd1);
                                aw <= 1'b1; st <= ST_CHK;
                            end
                        end else if (mv_lf_s) begin
                            dir <= 2'd2; tx <= head_x - 5'd1; ty <= head_y;
                            if (head_x != 5'd0) begin
                                rd_addr <= addr9(head_x - 5'd1, head_y);
                                aw <= 1'b1; st <= ST_CHK;
                            end
                        end else begin
                            dir <= 2'd3; tx <= head_x + 5'd1; ty <= head_y;
                            if (head_x != 5'd20) begin
                                rd_addr <= addr9(head_x + 5'd1, head_y);
                                aw <= 1'b1; st <= ST_CHK;
                            end
                        end
                    end
                end

                ST_CHK: begin
                    if (aw) begin
                        aw <= 1'b0;
                    end else if ((rd_data == 3'd1) || (rd_data == 3'd5)) begin
                        // dirt or stray head marker: blocked, gravity still runs
                        grow <= 1'b0; win_move <= 1'b0; pushed <= 1'b0;
                        st <= ST_G0;
                    end else if (rd_data == 3'd4) begin
                        // stone: compute the cell beyond and try to push
                        if (dir == 2'd0)      begin bx <= tx; by <= ty - 4'd1; end
                        else if (dir == 2'd1) begin bx <= tx; by <= ty + 4'd1; end
                        else if (dir == 2'd2) begin bx <= tx - 5'd1; by <= ty; end
                        else                  begin bx <= tx + 5'd1; by <= ty; end
                        if ((dir == 2'd0 && ty == 4'd0) ||
                            (dir == 2'd1 && ty == 4'd15) ||
                            (dir == 2'd2 && tx == 5'd0) ||
                            (dir == 2'd3 && tx == 5'd20)) begin
                            bnd_out <= 1'b1;
                            grow <= 1'b0; win_move <= 1'b0; pushed <= 1'b0;
                            st <= ST_G0;
                        end else begin
                            bnd_out <= 1'b0;
                            rd_addr <= (dir == 2'd0) ? addr9(tx, ty - 4'd1) :
                                       (dir == 2'd1) ? addr9(tx, ty + 4'd1) :
                                       (dir == 2'd2) ? addr9(tx - 5'd1, ty) :
                                                       addr9(tx + 5'd1, ty);
                            aw <= 1'b1; st <= ST_PUSH;
                        end
                    end else if (snake_hit(tx, ty)) begin
                        // hits any own cell including the tail: blocked
                        grow <= 1'b0; win_move <= 1'b0; pushed <= 1'b0;
                        st <= ST_G0;
                    end else begin
                        grow <= (rd_data == 3'd3);
                        win_move <= (rd_data == 3'd2);
                        pushed <= 1'b0;
                        st <= ST_MV;
                    end
                end

                ST_PUSH: begin
                    if (aw) begin
                        aw <= 1'b0;
                    end else if ((rd_data != 3'd0) || snake_hit(bx, by)) begin
                        // beyond cell is occupied: push impossible
                        grow <= 1'b0; win_move <= 1'b0; pushed <= 1'b0;
                        st <= ST_G0;
                    end else begin
                        grow <= 1'b0; win_move <= 1'b0; pushed <= 1'b1;
                        st <= ST_MV;
                    end
                end

                ST_MV: begin
                    for (k = 15; k > 0; k = k - 1) snk[k] <= snk[k-1];
                    snk[0] <= {ty, tx};
                    head_x <= tx;
                    head_y <= ty;
                    // the target terrain cell becomes empty (apple eaten /
                    // stone pushed / exit cleared)
                    wr_en <= 1'b1;
                    wr_addr <= addr9(tx, ty);
                    wr_data <= 3'd0;
                    if (grow) begin
                        apples <= apples + 8'd1;
                        if (len < 5'd16) len <= len + 5'd1;
                    end
                    if (win_move) begin
                        st <= ST_WINP;
                    end else if (pushed) begin
                        sf_x <= bx;
                        sf_r <= {1'b0, by} + 5'd1;
                        st <= ST_SF1;
                    end else begin
                        st <= ST_G0;
                    end
                end

                ST_SF1: begin
                    if (sf_r > 5'd15) begin
                        st <= ST_G0;                 // stone fell out
                    end else begin
                        rd_addr <= addr9(sf_x, sf_r[3:0]);
                        aw <= 1'b1;
                        st <= ST_SF2;
                    end
                end

                ST_SF2: begin
                    if (aw) begin
                        aw <= 1'b0;
                    end else if ((rd_data != 3'd0) || snake_hit(sf_x, sf_r[3:0])) begin
                        // rest on top of that cell
                        wr_en <= 1'b1;
                        wr_addr <= addr9(sf_x, sf_r[3:0] - 4'd1);
                        wr_data <= 3'd4;
                        st <= ST_G0;
                    end else begin
                        sf_r <= sf_r + 5'd1;
                        st <= ST_SF1;
                    end
                end

                ST_G0: begin
                    gi <= 5'd0;
                    sup <= 1'b0;
                    st <= ST_G1;
                end

                ST_G1: begin
                    if (gi >= len) begin
                        if (sup) begin
                            st <= ST_IDLE;
                        end else if (bottom_hit(1'b0)) begin
                            st <= ST_DEATHP;
                        end else begin
                            for (k = 0; k < 16; k = k + 1)
                                if (k < len) snk[k] <= snk[k] + 9'h020;
                            head_y <= head_y + 4'd1;
                            st <= ST_G0;
                        end
                    end else if (snk[gi][8:5] == 4'd15) begin
                        gi <= gi + 5'd1;             // no cell below -> no support
                    end else begin
                        rd_addr <= addr9(snk[gi][4:0], snk[gi][8:5] + 4'd1);
                        aw <= 1'b1;
                        st <= ST_G2;
                    end
                end

                ST_G2: begin
                    if (aw) begin
                        aw <= 1'b0;
                    end else begin
                        if (rd_data != 3'd0) sup <= 1'b1;
                        gi <= gi + 5'd1;
                        st <= ST_G1;
                    end
                end

                ST_WINP: begin
                    win_pulse <= 1'b1;
                    st <= ST_IDLE;
                end

                ST_DEATHP: begin
                    death_pulse <= 1'b1;
                    st <= ST_IDLE;
                end

                default: st <= ST_IDLE;
            endcase

            for (k = 0; k < 16; k = k + 1)
                snake_flat[9*k +: 9] <= snk[k];
        end
    end
endmodule
`endif
