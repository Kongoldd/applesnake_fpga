// =====================================================================
// vga_ctrl.v -- 640x480@60 VGA renderer for the 21x16 apple-snake board.
//   Geometry:
//     * 21 x 16 cells, 30 x 30 px each, cell (gx,gy) at x=30*gx,
//       y=30*gy.  The leftover strip x 630..639 is forced black.
//     * cell index = gy*21 + gx (0..335), row-major left->right, top->down.
//   Sprite index (sprite_rom, addr={variant,row}):
//     0 floor, 1 stone, 2 apple, 3 hole,
//     4..7 head r0..r3, 8..11 body r0..r3, 12..15 bend A r0..r3,
//     16..19 bend B r0..r3, 20..23 tail r0..r3.
//   Sprite pixel = palette index (0 trans, 1 black, 2 red, 3 green,
//   4 yellow, 5 blue, 6 magenta, 7 white); pal3() maps to RGB
//   (black 000, blue 001, green 010, cyan 011, red 100,
//   magenta 101, yellow 110, white 111).  Background is cyan 011.
//   Pipeline: stage0 xcnt/ycnt -> rb (terrain address); stage1 sprite
//   variant / text address (terrain data & sprite/text ROM all 1-cycle
//   synchronous); stage2 composition + registered RGB/sync out.
//   Static centered text (no marquee):
//     MENU : title "苹果蛇" 8x at x 64..575, y 176..303 (msg 0)
//     WIN  : "挑战成功" 4x at x 160..479, y 208..271 (msg 1)
//     DEATH: "菜就多练" 4x at x 128..511, y 208..271 (msg 2)
//   MENU cover: 30x30 apple ring around the border (40 px pitch),
//   title, and an 8-cell horizontal snake at y 405..434, x 95..334.
// =====================================================================
`ifndef VGA_CTRL_V
`define VGA_CTRL_V

module vga_ctrl(
    input  wire         clk,
    input  wire         rst,
    input  wire [2:0]   state,
    input  wire         edit_mode,
    input  wire [4:0]   cx,
    input  wire [3:0]   cy,
    input  wire [2:0]   tool,
    input  wire [143:0] snake_flat,
    input  wire [4:0]   len,
    input  wire [4:0]   spawn_x,
    input  wire [3:0]   spawn_y,
    input  wire         spawn_valid,
    output wire [8:0]   rb,
    input  wire [2:0]   terr,
    output reg          r,
    output reg          g,
    output reg          b,
    output reg          hsyncb,
    output reg          vsyncb
);
    localparam [2:0] S_MENU = 3'd0;

    localparam [2:0] SKY    = 3'b011;
    localparam [2:0] BLACK  = 3'b000;
    localparam [2:0] RED    = 3'b100;
    localparam [2:0] YELLOW = 3'b110;
    localparam [2:0] WHITE  = 3'b111;

    function [2:0] pal3;
        input [2:0] p;
        begin
            case (p)
                3'd1: pal3 = 3'b000;
                3'd2: pal3 = 3'b100;
                3'd3: pal3 = 3'b010;
                3'd4: pal3 = 3'b110;
                3'd5: pal3 = 3'b001;
                3'd6: pal3 = 3'b101;
                3'd7: pal3 = 3'b111;
                default: pal3 = SKY;
            endcase
        end
    endfunction

    function [1:0] dir2;
        input [8:0] a, c;
        begin
            if ((c[4:0] == a[4:0] + 5'd1) && (c[8:5] == a[8:5]))
                dir2 = 2'd0;   // E
            else if ((c[8:5] == a[8:5] + 4'd1) && (c[4:0] == a[4:0]))
                dir2 = 2'd1;   // S
            else if ((c[4:0] + 5'd1 == a[4:0]) && (c[8:5] == a[8:5]))
                dir2 = 2'd2;   // W
            else
                dir2 = 2'd3;   // N
        end
    endfunction

    // ---------------- stage 0: pixel counters -> terrain address ----------------
    reg  [9:0] xcnt, ycnt;

    wire [9:0] dx0  = xcnt;
    wire [4:0] gx0  = dx0 / 10'd30;
    wire [3:0] gy0  = ycnt / 10'd30;
    wire [9:0] gx30 = ({5'd0, gx0} << 5) - ({5'd0, gx0} << 1);
    wire [9:0] gy30 = ({6'd0, gy0} << 5) - ({6'd0, gy0} << 1);
    wire [9:0] lx0  = dx0 - gx30;
    wire [9:0] ly0  = ycnt - gy30;
    wire       in_area0 = (xcnt < 10'd630) && (ycnt < 10'd480);
    wire [8:0] cell0 = gy0 * 21 + gx0;

    assign rb = in_area0 ? cell0 : 9'd0;

    // ---------------- pipeline registers ----------------
    reg  [9:0] x1, y1, x2, y2;
    reg  [4:0] gx1, gx2;
    reg  [3:0] gy1, gy2;
    reg  [9:0] lx1, ly1, lx2, ly2;
    reg        in_area1, in_area2;
    reg  [8:0] cell1;
    reg  [2:0] state1, state2;
    reg        edit1, edit2;
    reg  [4:0] spawn_x1, cx1, cx2, len1;
    reg  [3:0] spawn_y1, cy1, cy2;
    reg        spawn_valid1;
    reg  [4:0] ux2;
    reg        sdraw2;
    reg        tdraw2;
    reg  [1:0] tmsg2;

    reg  [23:0] blink_cnt;
    wire        blink = blink_cnt[23];

    // ---------------- stage 1 combinational: sprite / text address -----------
    wire [8:0] cell1_as = {gy1, gx1};
    wire [8:0] sp_c1 = {spawn_y1, spawn_x1 - 5'd1};
    wire [8:0] sp_c2 = {spawn_y1, spawn_x1 - 5'd2};

    reg        hit_head, hit_body;
    reg  [3:0] hit_i;
    integer    ii;

    always @(*) begin
        hit_head = 1'b0;
        hit_body = 1'b0;
        hit_i = 4'd0;
        for (ii = 0; ii < 16; ii = ii + 1) begin
            if (ii < len1) begin
                if (snake_flat[9*ii +: 9] == cell1_as) begin
                    if (ii == 0) hit_head = 1'b1;
                    else begin
                        hit_body = 1'b1;
                        hit_i = ii;
                    end
                end
            end
        end
    end

    wire [3:0] hidxm1 = (hit_i > 4'd0) ? (hit_i - 4'd1) : 4'd0;
    wire [3:0] hidxp1 = (hit_i < 4'd15) ? (hit_i + 4'd1) : 4'd15;
    wire [8:0] sc_prev = snake_flat[9*hidxm1 +: 9];
    wire [8:0] sc_next = snake_flat[9*hidxp1 +: 9];
    wire [1:0] d_face  = dir2(snake_flat[9 +: 9], snake_flat[0 +: 9]);
    wire [1:0] d_prev  = dir2(cell1_as, sc_prev);
    wire [1:0] d_next  = dir2(cell1_as, sc_next);

    // menu cover geometry
    wire [5:0] xq1 = x1 / 10'd40;
    wire [9:0] rmx1 = x1 - ({4'd0, xq1} << 5) - ({4'd0, xq1} << 3);
    wire [9:0] ty1 = y1 - 10'd30;
    wire [5:0] tq1 = ty1 / 10'd40;
    wire [9:0] rmy_side = ty1 - ({4'd0, tq1} << 5) - ({4'd0, tq1} << 3);
    wire       side_y_ok = (y1 >= 10'd30) && (y1 < 10'd450);
    wire       ring_top = (y1 < 10'd30) && (rmx1 < 10'd30);
    wire       ring_bot = (y1 >= 10'd450) && (rmx1 < 10'd30);
    wire       ring_lft = (x1 < 10'd30) && side_y_ok && (rmy_side < 10'd30);
    wire       ring_rgt = (x1 >= 10'd610) && side_y_ok && (rmy_side < 10'd30);

    wire       cov_snk1 = (y1 >= 10'd405) && (y1 < 10'd435) &&
                          (x1 >= 10'd95) && (x1 < 10'd335);
    wire [9:0] csx1 = x1 - 10'd95;
    wire [3:0] csk1 = csx1 / 10'd30;
    wire [9:0] csux1 = csx1 - ({6'd0, csk1} << 5) + ({6'd0, csk1} << 1);
    wire [4:0] csuy1 = y1 - 10'd405;

    wire title_win = (x1 >= 10'd64) && (x1 < 10'd576) &&
                     (y1 >= 10'd176) && (y1 < 10'd304);
    wire win_win   = (x1 >= 10'd160) && (x1 < 10'd480) &&
                     (y1 >= 10'd208) && (y1 < 10'd272);
    wire death_win = (x1 >= 10'd128) && (x1 < 10'd512) &&
                     (y1 >= 10'd208) && (y1 < 10'd272);

    reg  [4:0] uvar1_n, ux1_n, uy1_n;
    reg        sdraw1_n, tdraw1_n;
    reg  [1:0] tmsg1_n;
    reg  [3:0] trow1_n;

    always @(*) begin
        uvar1_n = 5'd0;
        ux1_n = 5'd0;
        uy1_n = 5'd0;
        sdraw1_n = 1'b0;
        tdraw1_n = 1'b0;
        tmsg1_n = 2'd0;
        trow1_n = 4'd0;

        if (state1 == S_MENU) begin
            if (ring_top) begin
                sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = rmx1[4:0]; uy1_n = y1[4:0];
            end else if (ring_bot) begin
                sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = rmx1[4:0];
                uy1_n = y1 - 10'd450;
            end else if (ring_lft) begin
                sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = x1[4:0];
                uy1_n = rmy_side[4:0];
            end else if (ring_rgt) begin
                sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = x1 - 10'd610;
                uy1_n = rmy_side[4:0];
            end else if (cov_snk1) begin
                sdraw1_n = 1'b1;
                if (csk1 == 4'd0) uvar1_n = 5'd20;
                else if (csk1 == 4'd7) uvar1_n = 5'd4;
                else uvar1_n = 5'd8;
                ux1_n = csux1[4:0];
                uy1_n = csuy1;
            end
            if (title_win) begin
                tdraw1_n = 1'b1;
                tmsg1_n = 2'd0;
                trow1_n = (y1 - 10'd176) >> 3;
            end
        end else begin
            if (in_area1) begin
                if (edit1) begin
                    if (terr == 3'd5) begin
                        sdraw1_n = 1'b1; uvar1_n = 5'd4; ux1_n = lx1[4:0]; uy1_n = ly1[4:0];
                    end else if (spawn_valid1 && (cell1_as == sp_c1)) begin
                        sdraw1_n = 1'b1; uvar1_n = 5'd8; ux1_n = lx1[4:0]; uy1_n = ly1[4:0];
                    end else if (spawn_valid1 && (cell1_as == sp_c2)) begin
                        sdraw1_n = 1'b1; uvar1_n = 5'd20; ux1_n = lx1[4:0]; uy1_n = ly1[4:0];
                    end else begin
                        case (terr)
                            3'd1: begin sdraw1_n = 1'b1; uvar1_n = 5'd0; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd2: begin sdraw1_n = 1'b1; uvar1_n = 5'd3; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd3: begin sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd4: begin sdraw1_n = 1'b1; uvar1_n = 5'd1; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            default: ;
                        endcase
                    end
                end else begin
                    if (hit_head) begin
                        sdraw1_n = 1'b1; uvar1_n = 5'd4 + {3'd0, d_face};
                        ux1_n = lx1[4:0]; uy1_n = ly1[4:0];
                    end else if (hit_body) begin
                        sdraw1_n = 1'b1; ux1_n = lx1[4:0]; uy1_n = ly1[4:0];
                        if (hit_i == (len1 - 5'd1))
                            uvar1_n = 5'd20 + {3'd0, d_prev};
                        else if (d_next == (d_prev + 2'd1))
                            uvar1_n = 5'd12 + {3'd0, d_prev};
                        else if (d_next == (d_prev - 2'd1))
                            uvar1_n = 5'd16 + {3'd0, ((d_prev + 2'd2) & 2'd3)};
                        else
                            uvar1_n = 5'd8 + {3'd0, d_prev};
                    end else begin
                        case (terr)
                            3'd1: begin sdraw1_n = 1'b1; uvar1_n = 5'd0; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd2: begin sdraw1_n = 1'b1; uvar1_n = 5'd3; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd3: begin sdraw1_n = 1'b1; uvar1_n = 5'd2; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            3'd4: begin sdraw1_n = 1'b1; uvar1_n = 5'd1; ux1_n = lx1[4:0]; uy1_n = ly1[4:0]; end
                            default: ;
                        endcase
                    end
                end
            end
            if (state1 == 3'd5) begin
                if (win_win) begin
                    tdraw1_n = 1'b1; tmsg1_n = 2'd1;
                    trow1_n = (y1 - 10'd208) >> 2;
                end
            end else if (state1 == 3'd4) begin
                if (death_win) begin
                    tdraw1_n = 1'b1; tmsg1_n = 2'd2;
                    trow1_n = (y1 - 10'd208) >> 2;
                end
            end
        end
    end

    wire [9:0] saddr = {uvar1_n, uy1_n};
    wire [5:0] taddr = {tmsg1_n, trow1_n};
    wire [89:0] sword;
    wire [95:0] tword;

    sprite_rom u_srom(.clock(clk), .addr(saddr), .word(sword));
    text_rom   u_trom(.clock(clk), .addr(taddr), .word(tword));

    // ---------------- stage 2: composition --------------------------------
    wire [6:0] shamt2 = {1'b0, ux2, 1'b0} + {2'b0, ux2};   // 3 * ux2 (0..87)
    wire [2:0] spix2 = sdraw2 ? sword[shamt2 +: 3] : 3'd0;
    wire [2:0] scol2 = (spix2 != 3'd0) ? pal3(spix2) : SKY;

    wire [5:0] tcol_m = (x2 - 10'd64) >> 3;
    wire [6:0] tcol_w = (x2 - 10'd160) >> 2;
    wire [6:0] tcol_d = (x2 - 10'd128) >> 2;
    reg        tbit;
    always @(*) begin
        case (tmsg2)
            2'd0: tbit = tword[63 - tcol_m];
            2'd1: tbit = tword[79 - tcol_w];
            default: tbit = tword[95 - tcol_d];
        endcase
    end

    wire cur_rc = (lx2 < 10'd2) || (lx2 > 10'd27) ||
                  (ly2 < 10'd2) || (ly2 > 10'd27);
    wire cursor2 = edit2 && in_area2 && (gx2 == cx2) && (gy2 == cy2) && cur_rc;
    wire en2 = (x2 < 10'd640) && (y2 < 10'd480);

    reg [2:0] col2;
    always @(*) begin
        if (state2 == S_MENU) begin
            col2 = SKY;
            if (sdraw2 && (spix2 != 3'd0)) col2 = scol2;
        end else begin
            col2 = BLACK;
            if (in_area2) begin
                col2 = SKY;
                if (sdraw2 && (spix2 != 3'd0)) col2 = scol2;
            end
        end
        if (cursor2 && blink) col2 = WHITE;
        if (tdraw2 && tbit)
            col2 = (tmsg2 == 2'd1) ? YELLOW :
                   (tmsg2 == 2'd2) ? RED : WHITE;
    end

    // ---------------- sequential ----------------
    always @(posedge clk) begin
        if (rst) begin
            xcnt <= 10'd0;
            ycnt <= 10'd0;
            x1 <= 10'd0; y1 <= 10'd0; x2 <= 10'd0; y2 <= 10'd0;
            gx1 <= 5'd0; gy1 <= 4'd0; gx2 <= 5'd0; gy2 <= 4'd0;
            lx1 <= 10'd0; ly1 <= 10'd0; lx2 <= 10'd0; ly2 <= 10'd0;
            in_area1 <= 1'b0; in_area2 <= 1'b0;
            cell1 <= 9'd0;
            state1 <= 3'd0; state2 <= 3'd0;
            edit1 <= 1'b0; edit2 <= 1'b0;
            spawn_x1 <= 5'd0; spawn_y1 <= 4'd0; spawn_valid1 <= 1'b0;
            cx1 <= 5'd0; cy1 <= 4'd0; cx2 <= 5'd0; cy2 <= 4'd0;
            len1 <= 5'd0;
            ux2 <= 5'd0;
            sdraw2 <= 1'b0;
            tdraw2 <= 1'b0; tmsg2 <= 2'd0;
            blink_cnt <= 24'd0;
            r <= 1'b0; g <= 1'b0; b <= 1'b0;
            hsyncb <= 1'b1; vsyncb <= 1'b1;
        end else begin
            if (xcnt == 10'd799) begin
                xcnt <= 10'd0;
                ycnt <= (ycnt == 10'd524) ? 10'd0 : (ycnt + 10'd1);
            end else begin
                xcnt <= xcnt + 10'd1;
            end
            blink_cnt <= blink_cnt + 24'd1;

            x1 <= xcnt; y1 <= ycnt;
            gx1 <= gx0; gy1 <= gy0;
            lx1 <= lx0; ly1 <= ly0;
            in_area1 <= in_area0;
            cell1 <= cell0;
            state1 <= state;
            edit1 <= edit_mode;
            spawn_x1 <= spawn_x; spawn_y1 <= spawn_y;
            spawn_valid1 <= spawn_valid;
            cx1 <= cx; cy1 <= cy;
            len1 <= len;

            x2 <= x1; y2 <= y1;
            gx2 <= gx1; gy2 <= gy1;
            lx2 <= lx1; ly2 <= ly1;
            in_area2 <= in_area1;
            state2 <= state1;
            edit2 <= edit1;
            cx2 <= cx1; cy2 <= cy1;
            sdraw2 <= sdraw1_n;
            ux2 <= ux1_n;
            tdraw2 <= tdraw1_n;
            tmsg2 <= tmsg1_n;

            r <= en2 ? col2[2] : 1'b0;
            g <= en2 ? col2[1] : 1'b0;
            b <= en2 ? col2[0] : 1'b0;
            hsyncb <= ~((x2 >= 10'd656) && (x2 <= 10'd751));
            vsyncb <= ~((y2 >= 10'd491) && (y2 <= 10'd492));
        end
    end
endmodule
`endif
