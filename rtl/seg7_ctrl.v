// =====================================================================
// seg7_ctrl.v -- 4-digit 7-seg display.
//   DP1 = dig[7] : level / info
//        edit ? (edit_bad ? 'E' : 'C') : invalid ? 'E' : (level_active||custom_active)
//        ? digit(lv_num) : blank
//        (edit_bad = 1 s after a failed F4 save in the editor)
//   DP2 = dig[6] : edit ? digit(tool 0..5) : blank
//   DP3 = dig[5] : apples tens  (only in PLAY/PAUSE/DEATH/WIN)
//   DP4 = dig[4] : apples ones
//   dig is one-hot active LOW; segment encoding {g,f,e,d,c,b,a,dp}
//   active high.  'E' is steady (no blink).
// =====================================================================
`ifndef SEG7_CTRL_V
`define SEG7_CTRL_V

module seg7_ctrl(
    input  wire       clk,
    input  wire       rst,
    input  wire [2:0] state,
    input  wire       level_active,
    input  wire       custom_active,
    input  wire [2:0] lv_num,
    input  wire       edit_mode,
    input  wire       edit_bad,
    input  wire [2:0] tool,
    input  wire       invalid_sel,
    input  wire [7:0] score,
    output reg  [7:0] seg,
    output reg  [7:0] dig
);
    // segment codes {g,f,e,d,c,b,a,dp} from 七段译码器b/seg.v
    localparam [7:0] D0 = 8'b01111110,
                     D1 = 8'b00001100,
                     D2 = 8'b10110110,
                     D3 = 8'b10011110,
                     D4 = 8'b11001100,
                     D5 = 8'b11011010,
                     D6 = 8'b11111010,
                     D7 = 8'b00001110,
                     D8 = 8'b11111110,
                     D9 = 8'b11011110,
                     DC_ = 8'b01110010,
                     DE_ = 8'b11110010,
                     DBL = 8'b00000000;

    reg [14:0] scan_cnt;
    reg [1:0]  phase;

    wire tick = (scan_cnt == 15'd24999);

    function [7:0] dchar;
        input [3:0] v;
        begin
            case (v)
                4'd0: dchar = D0;
                4'd1: dchar = D1;
                4'd2: dchar = D2;
                4'd3: dchar = D3;
                4'd4: dchar = D4;
                4'd5: dchar = D5;
                4'd6: dchar = D6;
                4'd7: dchar = D7;
                4'd8: dchar = D8;
                4'd9: dchar = D9;
                default: dchar = DBL;
            endcase
        end
    endfunction

    wire [7:0] sc = (score > 8'd99) ? 8'd99 : score;
    wire [3:0] tens = sc / 8'd10;
    wire [3:0] ones = sc % 8'd10;
    wire score_vis = (state == 3'd1) || (state == 3'd2) ||
                     (state == 3'd4) || (state == 3'd5);

    reg [7:0] ch;

    always @(posedge clk) begin
        if (rst) begin
            scan_cnt <= 15'd0;
            phase <= 2'd0;
        end else begin
            if (tick) begin
                scan_cnt <= 15'd0;
                phase <= phase + 2'd1;
            end else begin
                scan_cnt <= scan_cnt + 15'd1;
            end
        end
    end

    always @(*) begin
        case (phase)
            2'd0: begin
                dig = 8'b0111_1111;
                ch = edit_mode ? (edit_bad ? DE_ : DC_) :
                     invalid_sel ? DE_ :
                     (level_active || custom_active) ? dchar({1'b0, lv_num}) : DBL;
            end
            2'd1: begin
                dig = 8'b1011_1111;
                ch = edit_mode ? dchar({1'b0, tool}) : DBL;
            end
            2'd2: begin
                dig = 8'b1101_1111;
                ch = score_vis ? dchar(tens) : DBL;
            end
            default: begin
                dig = 8'b1110_1111;
                ch = score_vis ? dchar(ones) : DBL;
            end
        endcase
        seg = ch;
    end
endmodule
`endif
