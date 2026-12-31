// =====================================================================
// editor_ctrl.v -- custom level editor (21x16, cell code 0..5).
//   tools (F2 cycles): 0 air, 1 dirt, 2 exit, 3 apple, 4 stone, 5 head
//   F1 applies the tool at the cursor; tool 5 re-locates the single head
//      (the old head cell is cleared first; the head needs cx >= 2)
//   F3 double press within 2s clears the board
//   F4 validates, then saves all 336 cells into custom_ram
//      (ok_pulse / fail_pulse, game_fsm takes the result)
//   entering edit_mode always clears the board (all air, no snake); the
//      saved custom level is NOT copied into the editor
//   cursor: one step per debounced key press (no auto-repeat)
//   custom_ram & terrain_ram are synchronous: addresses are pipelined
// =====================================================================
`ifndef EDITOR_CTRL_V
`define EDITOR_CTRL_V

module editor_ctrl(
    input  wire       clk,
    input  wire       rst,
    input  wire       edit_mode,
    input  wire       kf1,
    input  wire       kf2,
    input  wire       kf3,
    input  wire       kf4,
    input  wire       dir_up,
    input  wire       dir_dn,
    input  wire       dir_lf,
    input  wire       dir_rt,
    input  wire       custom_saved,
    input  wire [2:0] c_data,
    input  wire [2:0] rd_data,
    output reg  [4:0] cx,
    output reg  [3:0] cy,
    output reg  [2:0] tool,
    output reg  [8:0] ed_raddr,
    output reg        ed_we,
    output reg  [8:0] ed_waddr,
    output reg  [2:0] ed_wdata,
    output reg        c_we,
    output reg  [8:0] c_waddr,
    output reg  [2:0] c_wdata,
    output reg  [8:0] c_raddr,
    output reg  [4:0] spawn_x,
    output reg  [3:0] spawn_y,
    output reg        spawn_valid,
    output reg        ok_pulse,
    output reg        fail_pulse
);
    localparam E_IDLE   = 4'd0,
               E_APP    = 4'd1,
               E_APP2   = 4'd2,
               E_VAL_W  = 4'd3,
               E_VAL    = 4'd4,
               E_SAVE_W = 4'd5,
               E_SAVE   = 4'd6,
               E_CLEAR  = 4'd7,
               E_RES    = 4'd8,
               E_INIT_C = 4'd9;

    reg [3:0]  st;
    reg [8:0]  cnt;
    reg [4:0]  x;
    reg [3:0]  y;
    reg [7:0]  apples, exits, heads, soil;
    reg        body_bad, found, res_ok;
    reg [4:0]  hx;
    reg [3:0]  hy;
    reg        clr_armed;
    reg [25:0] clr_cnt;
    reg        prev_edit;

    function [8:0] addr9;
        input [4:0] xx;
        input [3:0] yy;
        begin
            addr9 = ({5'd0, yy} * 5'd21) + {4'd0, xx};
        end
    endfunction

    wire [7:0] apples_now = apples + ((rd_data == 3'd3) ? 8'd1 : 8'd0);
    wire [7:0] exits_now  = exits  + ((rd_data == 3'd2) ? 8'd1 : 8'd0);
    wire [7:0] heads_now  = heads  + ((rd_data == 3'd5) ? 8'd1 : 8'd0);
    wire [7:0] soil_now   = soil   + ((rd_data == 3'd1) ? 8'd1 : 8'd0);
    wire body_cells = ((cnt == addr9(spawn_x - 5'd1, spawn_y)) ||
                       (cnt == addr9(spawn_x - 5'd2, spawn_y)));
    wire body_bad_now = body_bad || (spawn_valid && body_cells && (rd_data != 3'd0));
    // F4 validation: only needs dirt(1), head(5), exit(2) to exist
    // (apples are optional; the snake needs 2 free cells on its left).
    wire res_now = spawn_valid && (spawn_x >= 5'd2) &&
                   (soil_now != 8'd0) && (exits_now != 8'd0) &&
                   (heads_now == 8'd1) && !body_bad_now;

    always @(posedge clk) begin
        if (rst) begin
            st <= E_IDLE;
            cx <= 5'd10; cy <= 4'd8;
            tool <= 3'd0;
            ed_raddr <= 9'd0; ed_we <= 1'b0; ed_waddr <= 9'd0; ed_wdata <= 3'd0;
            c_we <= 1'b0; c_waddr <= 9'd0; c_wdata <= 3'd0; c_raddr <= 9'd0;
            spawn_x <= 5'd10; spawn_y <= 4'd8; spawn_valid <= 1'b0;
            ok_pulse <= 1'b0; fail_pulse <= 1'b0;
            cnt <= 9'd0; x <= 5'd0; y <= 4'd0;
            apples <= 8'd0; exits <= 8'd0; heads <= 8'd0; soil <= 8'd0;
            body_bad <= 1'b0; found <= 1'b0; res_ok <= 1'b0;
            hx <= 5'd10; hy <= 4'd8;
            clr_armed <= 1'b0; clr_cnt <= 26'd0;
            prev_edit <= 1'b0;
        end else begin
            ed_we <= 1'b0;
            c_we <= 1'b0;
            ok_pulse <= 1'b0;
            fail_pulse <= 1'b0;
            prev_edit <= edit_mode;

            if (!edit_mode) begin
                st <= E_IDLE;
                clr_armed <= 1'b0;
                clr_cnt <= 26'd0;
            end else if (!prev_edit) begin
                // entering the editor: init board
                cnt <= 9'd0;
                x <= 5'd0;
                y <= 4'd0;
                found <= 1'b0;
                hx <= 5'd10; hy <= 4'd8;
                spawn_x <= 5'd10; spawn_y <= 4'd8;
                spawn_valid <= 1'b0;
                cx <= 5'd10; cy <= 4'd8;
                tool <= 3'd0;
                clr_armed <= 1'b0;
                clr_cnt <= 26'd0;
                c_raddr <= 9'd0;
                st <= E_INIT_C;
            end else begin
                // clear-double-press timer
                if (clr_armed) begin
                    if (clr_cnt != 26'd0) clr_cnt <= clr_cnt - 26'd1;
                    else clr_armed <= 1'b0;
                end

                case (st)
                    E_IDLE: begin
                        if (dir_up || dir_dn || dir_lf || dir_rt) begin
                            if (dir_up && cy != 4'd0)  cy <= cy - 4'd1;
                            if (dir_dn && cy != 4'd15) cy <= cy + 4'd1;
                            if (dir_lf && cx != 5'd0)  cx <= cx - 5'd1;
                            if (dir_rt && cx != 5'd20) cx <= cx + 5'd1;
                        end
                        if (kf2) tool <= (tool == 3'd5) ? 3'd0 : (tool + 3'd1);
                        if (kf1) st <= E_APP;
                        if (kf3) begin
                            if (clr_armed) begin
                                clr_armed <= 1'b0;
                                cnt <= 9'd0;
                                st <= E_CLEAR;
                            end else begin
                                clr_armed <= 1'b1;
                                clr_cnt <= 26'd49_999_999;
                            end
                        end
                        if (kf4) begin
                            cnt <= 9'd0;
                            apples <= 8'd0; exits <= 8'd0; heads <= 8'd0; soil <= 8'd0;
                            body_bad <= 1'b0;
                            ed_raddr <= 9'd0;
                            st <= E_VAL_W;
                        end
                    end

                    E_APP: begin
                        if (tool == 3'd5) begin
                            if (cx >= 5'd2) begin
                                if (spawn_valid && ((spawn_x != cx) || (spawn_y != cy))) begin
                                    ed_we <= 1'b1;
                                    ed_waddr <= addr9(spawn_x, spawn_y);
                                    ed_wdata <= 3'd0;
                                end
                                st <= E_APP2;
                            end else begin
                                st <= E_IDLE;        // head needs 2 cells to its left
                            end
                        end else begin
                            ed_we <= 1'b1;
                            ed_waddr <= addr9(cx, cy);
                            ed_wdata <= tool;
                            if (spawn_valid && (spawn_x == cx) && (spawn_y == cy))
                                spawn_valid <= 1'b0;
                            st <= E_IDLE;
                        end
                    end

                    E_APP2: begin
                        ed_we <= 1'b1;
                        ed_waddr <= addr9(cx, cy);
                        ed_wdata <= 3'd5;
                        spawn_x <= cx;
                        spawn_y <= cy;
                        spawn_valid <= 1'b1;
                        st <= E_IDLE;
                    end

                    E_CLEAR: begin
                        ed_we <= 1'b1;
                        ed_waddr <= cnt;
                        ed_wdata <= 3'd0;
                        if (cnt == 9'd335) begin
                            spawn_valid <= 1'b0;
                            st <= E_IDLE;
                        end else begin
                            cnt <= cnt + 9'd1;
                        end
                    end

                    E_INIT_C: begin
                        ed_we <= 1'b1;
                        ed_waddr <= cnt;
                        ed_wdata <= 3'd0;
                        if (cnt == 9'd335) begin
                            spawn_valid <= 1'b0;
                            st <= E_IDLE;
                        end else begin
                            cnt <= cnt + 9'd1;
                        end
                    end

                    E_VAL_W: begin
                        ed_raddr <= 9'd1;
                        st <= E_VAL;
                    end

                    E_VAL: begin
                        apples <= apples_now;
                        exits  <= exits_now;
                        heads  <= heads_now;
                        soil   <= soil_now;
                        body_bad <= body_bad_now;
                        if (cnt == 9'd335) begin
                            res_ok <= res_now;
                            cnt <= 9'd0;
                            ed_raddr <= 9'd0;
                            if (res_now) begin
                                st <= E_SAVE_W;
                            end else begin
                                st <= E_RES;
                            end
                        end else begin
                            cnt <= cnt + 9'd1;
                            ed_raddr <= cnt + 9'd2;
                        end
                    end

                    E_SAVE_W: begin
                        ed_raddr <= 9'd1;
                        st <= E_SAVE;
                    end

                    E_SAVE: begin
                        c_we <= 1'b1;
                        c_waddr <= cnt;
                        c_wdata <= rd_data;
                        if (cnt == 9'd335) begin
                            st <= E_RES;
                        end else begin
                            cnt <= cnt + 9'd1;
                            ed_raddr <= cnt + 9'd2;
                        end
                    end

                    E_RES: begin
                        ok_pulse <= res_ok;
                        fail_pulse <= !res_ok;
                        st <= E_IDLE;
                    end

                    default: st <= E_IDLE;
                endcase
            end
        end
    end
endmodule
`endif
