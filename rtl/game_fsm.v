// =====================================================================
// game_fsm.v -- top level game flow.
//   MENU  : SW1-3 (sw = {SW1,SW2,SW3}, SW1 is the high bit)
//           1..7 = built-in level, 0 = custom (needs custom_saved)
//           F1 start, F4 enter editor
//   PLAY  : F2 pause, F5 menu, F6 reload; core win/death -> WIN/DEATH
//   PAUSE : F2 resume, F5 menu
//   DEATH : F1 or F6 retry, F5 menu
//   WIN   : after 1.5 s auto next built-in level (1..7); after the
//           last level or a custom level -> MENU
//   EDIT  : ed_ok -> custom_saved=1, load the custom level and go PLAY
//           (F4 = save and try play); F5 -> MENU
//           ed_fail -> edit_bad=1 for 1 s (DP1 shows 'E' during that)
//   The loader is a 2-state sequencer: Q_REQ pulses load_start,
//   Q_WAIT waits for ld_done then pulses core_start and enters PLAY.
// =====================================================================
`ifndef GAME_FSM_V
`define GAME_FSM_V

module game_fsm(
    input  wire        clk,
    input  wire        rst,
    input  wire [2:0]  sw,
    input  wire        kf1,
    input  wire        kf2,
    input  wire        kf3,
    input  wire        kf4,
    input  wire        kf5,
    input  wire        kf6,
    input  wire        ld_done,
    input  wire        ed_ok,
    input  wire        ed_fail,
    input  wire        core_death,
    input  wire        core_win,
    input  wire        win_scroll_done,
    output reg  [2:0]  state,
    output reg  [2:0]  lv_num,
    output reg         level_active,
    output reg         custom_active,
    output reg         edit_mode,
    output reg         invalid_sel,
    output reg         custom_saved,
    output reg         core_rst,
    output reg         core_start,
    output reg         load_start,
    output reg         load_src,
    output reg  [2:0]  load_level,
    output reg         loading,
    output reg         edit_bad
);
    localparam S_MENU  = 3'd0,
               S_PLAY  = 3'd1,
               S_PAUSE = 3'd2,
               S_EDIT  = 3'd3,
               S_DEATH = 3'd4,
               S_WIN   = 3'd5;
    localparam Q_IDLE = 2'd0, Q_REQ = 2'd1, Q_WAIT = 2'd2;

    reg [1:0]  q;
    reg        holdwin;
    reg [25:0] hold_cnt;
    reg [24:0] edit_bad_cnt;

    always @(posedge clk) begin
        if (rst) begin
            state <= S_MENU;
            q <= Q_IDLE;
            lv_num <= 3'd0;
            level_active <= 1'b0;
            custom_active <= 1'b0;
            edit_mode <= 1'b0;
            invalid_sel <= 1'b0;
            custom_saved <= 1'b0;
            core_rst <= 1'b1;
            core_start <= 1'b0;
            load_start <= 1'b0;
            load_src <= 1'b0;
            load_level <= 3'd0;
            loading <= 1'b0;
            holdwin <= 1'b0;
            hold_cnt <= 26'd0;
            edit_bad <= 1'b0;
            edit_bad_cnt <= 25'd0;
        end else begin
            load_start <= 1'b0;
            core_start <= 1'b0;

            // editor validation-failure indication: DP1 shows 'E' for 1 s
            if (ed_fail) begin
                edit_bad <= 1'b1;
                edit_bad_cnt <= 25'd24_999_999;
            end else if (edit_bad_cnt != 25'd0) begin
                edit_bad_cnt <= edit_bad_cnt - 25'd1;
            end else begin
                edit_bad <= 1'b0;
            end

            case (q)
                Q_IDLE: begin
                    core_rst <= (state == S_MENU) || (state == S_EDIT);
                end
                Q_REQ: begin
                    load_start <= 1'b1;
                    core_rst <= 1'b1;
                    loading <= 1'b1;
                    q <= Q_WAIT;
                end
                Q_WAIT: begin
                    core_rst <= 1'b1;
                    if (ld_done) begin
                        core_rst <= 1'b0;
                        core_start <= 1'b1;
                        loading <= 1'b0;
                        q <= Q_IDLE;
                        state <= S_PLAY;
                    end
                end
                default: q <= Q_IDLE;
            endcase

            if (q == Q_IDLE) begin
                case (state)
                    S_MENU: begin
                        edit_mode <= 1'b0;
                        level_active <= (sw != 3'd0);
                        custom_active <= (sw == 3'd0) && custom_saved;
                        invalid_sel <= (sw == 3'd0) && !custom_saved;
                        lv_num <= (sw != 3'd0) ? sw : 3'd0;
                        holdwin <= 1'b0;
                        hold_cnt <= 26'd0;
                        if (kf4) begin
                            state <= S_EDIT;
                            edit_mode <= 1'b1;
                            edit_bad <= 1'b0;
                        end else if (kf1 && ((sw != 3'd0) || custom_saved)) begin
                            load_src <= (sw == 3'd0);
                            load_level <= sw;
                            q <= Q_REQ;
                            loading <= 1'b1;
                        end
                    end

                    S_PLAY: begin
                        edit_mode <= 1'b0;
                        invalid_sel <= 1'b0;
                        level_active <= !load_src;
                        custom_active <= load_src;
                        lv_num <= load_src ? 3'd0 : load_level;
                        if (kf2) begin
                            state <= S_PAUSE;
                        end else if (kf5) begin
                            state <= S_MENU;
                        end else if (kf6) begin
                            q <= Q_REQ;
                            loading <= 1'b1;
                        end else if (core_death) begin
                            state <= S_DEATH;
                        end else if (core_win) begin
                            state <= S_WIN;
                            holdwin <= 1'b0;
                            hold_cnt <= 26'd0;
                        end
                    end

                    S_PAUSE: begin
                        level_active <= !load_src;
                        custom_active <= load_src;
                        lv_num <= load_src ? 3'd0 : load_level;
                        if (kf2) state <= S_PLAY;
                        else if (kf5) state <= S_MENU;
                    end

                    S_DEATH: begin
                        level_active <= !load_src;
                        custom_active <= load_src;
                        lv_num <= load_src ? 3'd0 : load_level;
                        if (kf1 || kf6) begin
                            q <= Q_REQ;
                            loading <= 1'b1;
                        end else if (kf5) begin
                            state <= S_MENU;
                        end
                    end

                    S_WIN: begin
                        level_active <= !load_src;
                        custom_active <= load_src;
                        lv_num <= load_src ? 3'd0 : load_level;
                        if (win_scroll_done) holdwin <= 1'b1;
                        if (holdwin) begin
                            if (hold_cnt == 26'd37_499_999) begin
                                hold_cnt <= 26'd0;
                                if (!load_src && (load_level < 3'd7)) begin
                                    load_level <= load_level + 3'd1;
                                    load_src <= 1'b0;
                                    q <= Q_REQ;
                                    loading <= 1'b1;
                                end else begin
                                    state <= S_MENU;
                                end
                            end else begin
                                hold_cnt <= hold_cnt + 26'd1;
                            end
                        end
                    end

                    S_EDIT: begin
                        level_active <= 1'b0;
                        custom_active <= 1'b0;
                        lv_num <= 3'd0;
                        invalid_sel <= 1'b0;
                        edit_mode <= 1'b1;
                        if (ed_ok) begin
                            // F4 saved the custom level: start playing it
                            custom_saved <= 1'b1;
                            edit_mode <= 1'b0;
                            edit_bad <= 1'b0;
                            level_active <= 1'b0;
                            custom_active <= 1'b1;
                            lv_num <= 3'd0;
                            load_src <= 1'b1;
                            load_level <= 3'd0;
                            q <= Q_REQ;
                            loading <= 1'b1;
                        end else if (kf5) begin
                            edit_mode <= 1'b0;
                            state <= S_MENU;
                        end
                    end

                    default: state <= S_MENU;
                endcase
            end
        end
    end
endmodule
`endif
