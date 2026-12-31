// =====================================================================
// led_ctrl.v -- 16 LED effects, active LOW.
//   MENU / PAUSE : all on, steady (16'h0000)
//   PLAY         : 32 Hz marquee, one lit LED moving (one dot @ 31.25 ms)
//   WIN / DEATH  : all 16 blink together at 8 Hz
//   EDIT         : 4 Hz ping-pong single dot
// =====================================================================
`ifndef LED_CTRL_V
`define LED_CTRL_V

module led_ctrl(
    input  wire        clk,
    input  wire        rst,
    input  wire [2:0]  state,
    output reg  [15:0] led
);
    reg [21:0] cnt8;
    reg [22:0] cnt4;
    reg [19:0] cnt32;
    reg        blink8;
    reg [3:0]  pos8;
    reg [3:0]  pos4;
    reg        dir4;

    wire tick8  = (cnt8  == 22'd3_124_999); // 125 ms @ 25 MHz
    wire tick4  = (cnt4  == 23'd6_249_999); // 250 ms @ 25 MHz
    wire tick32 = (cnt32 == 20'd781_249);   // 31.25 ms @ 25 MHz = 32 Hz

    always @(posedge clk) begin
        if (rst) begin
            cnt8 <= 22'd0;
            cnt4 <= 23'd0;
            cnt32 <= 20'd0;
            blink8 <= 1'b0;
            pos8 <= 4'd0;
            pos4 <= 4'd0;
            dir4 <= 1'b0;
        end else begin
            if (tick8) begin
                cnt8 <= 22'd0;
                blink8 <= ~blink8;
            end else begin
                cnt8 <= cnt8 + 22'd1;
            end
            if (tick32) begin
                cnt32 <= 20'd0;
                pos8 <= pos8 + 4'd1;
            end else begin
                cnt32 <= cnt32 + 20'd1;
            end
            if (tick4) begin
                cnt4 <= 23'd0;
                if (dir4 == 1'b0) begin
                    if (pos4 == 4'd15) begin
                        dir4 <= 1'b1;
                        pos4 <= pos4 - 4'd1;
                    end else begin
                        pos4 <= pos4 + 4'd1;
                    end
                end else begin
                    if (pos4 == 4'd0) begin
                        dir4 <= 1'b0;
                        pos4 <= pos4 + 4'd1;
                    end else begin
                        pos4 <= pos4 - 4'd1;
                    end
                end
            end else begin
                cnt4 <= cnt4 + 23'd1;
            end
        end
    end

    always @(*) begin
        case (state)
            3'd1:    led = ~(16'h0001 << pos8);       // PLAY: 32 Hz marquee
            3'd3:    led = ~(16'h0001 << pos4);       // EDIT: 4 Hz ping-pong dot
            3'd4:    led = blink8 ? 16'h0000 : 16'hFFFF; // DEATH: all blink 8 Hz
            3'd5:    led = blink8 ? 16'h0000 : 16'hFFFF; // WIN:   all blink 8 Hz
            default: led = 16'h0000;                  // MENU / PAUSE: steady
        endcase
    end
endmodule
`endif
