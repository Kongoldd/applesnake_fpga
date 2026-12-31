// =====================================================================
// debounce.v -- key synchronizer + debouncer
// Board F-keys/SW: pressed = '0', released = '1'.
// 2FF metastability sync -> stability counter to 374_999 cycles
// (15 ms @25 MHz), counting only while the synced input differs from
// the stable level -> stable level register; press_pulse = registered
// 1-cycle pulse on the stable level FALLING edge (a press, not release).
// The counter holds at 0 when the level is stable (no wrap).
// =====================================================================
module debounce(
    input  wire clk,
    input  wire rst,
    input  wire raw_in,        // board key, pressed = '0'
    output reg  press_pulse    // 1-cycle pulse on press
);

    // 2FF synchronizer
    reg sync0, sync1;
    always @(posedge clk) begin
        if (rst) begin
            sync0 <= 1'b1;     // released
            sync1 <= 1'b1;
        end else begin
            sync0 <= raw_in;
            sync1 <= sync0;
        end
    end

    // stability counter: level settles after 15 ms of agreement
    reg         stable;         // debounced level (1 = released)
    reg [20:0]  cnt;            // 1_499_999 needs 21 bits (2^20 = 1_048_576)
    wire        differs = (sync1 != stable);

    always @(posedge clk) begin
        if (rst) begin
            stable <= 1'b1;
            cnt    <= 21'd0;
        end else if (differs) begin
            if (cnt == 21'd374_999) begin
                stable <= sync1;      // level accepted
                cnt    <= 21'd0;
            end else begin
                cnt <= cnt + 21'd1;
            end
        end else begin
            cnt <= 21'd0;             // hold at 0 while stable (no wrap)
        end
    end

    // falling-edge detect on the stable level: 1->0 = press
    reg stable_d;
    always @(posedge clk) begin
        if (rst) begin
            stable_d    <= 1'b1;
            press_pulse <= 1'b0;
        end else begin
            stable_d    <= stable;
            press_pulse <= stable_d & ~stable;   // 1-cycle pulse
        end
    end

endmodule
