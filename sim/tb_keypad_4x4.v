// =====================================================================
// tb_keypad_4x4.v -- self-checking testbench for rtl/keypad_4x4.v
//   Models a 4x4 key matrix (pull-up columns, row driven low one at a
//   time) and checks: debounce, single 1-clock kp_edge, no repeat on
//   hold, independent keys, glitch rejection.
// Run with ModelSim-Altera: vlog keypad_4x4.v tb_keypad_4x4.v
// =====================================================================
`timescale 1ns/1ps
module tb_keypad_4x4;

    reg clk;
    reg rst;
    reg  [15:0] keys;          // keys[r*4+c] = 1: key at (row r, col c) pressed
    wire [3:0]  row;
    reg  [3:0]  col_in;
    wire [15:0] pressed;
    wire [15:0] kp_edge;
    integer     pulses [0:15];
    integer     i, fails;
    integer     t;

    // 25 MHz clock
    initial clk = 1'b0;
    always #20 clk = ~clk;

    keypad_4x4 dut(
        .clk     (clk),
        .rst     (rst),
        .col_in  (col_in),
        .row     (row),
        .pressed (pressed),
        .kp_edge (kp_edge)
    );

    // key matrix: column c is pulled low when the driven row has a key
    integer r, c;
    always @(*) begin
        col_in = 4'b1111;
        for (r = 0; r < 4; r = r + 1)
            if (!row[r])
                for (c = 0; c < 4; c = c + 1)
                    if (keys[r*4 + c]) col_in[c] = 1'b0;
    end

    // count every kp_edge pulse per index
    always @(posedge clk) begin
        for (i = 0; i < 16; i = i + 1)
            if (kp_edge[i]) pulses[i] = pulses[i] + 1;
    end

    task wait_ms(input integer ms);
        integer k;
        begin
            for (k = 0; k < ms; k = k + 1) begin
                t = t + 1;
                #1000000;
            end
        end
    endtask

    task expect_pulses(input integer idx, input integer n, input [8*40-1:0] msg);
        begin
            if (pulses[idx] == n) begin
                $display("PASS  %0s (idx %0d pulses=%0d)", msg, idx, pulses[idx]);
            end else begin
                $display("FAIL  %0s (idx %0d expected %0d got %0d)",
                         msg, idx, n, pulses[idx]);
                fails = fails + 1;
            end
        end
    endtask

    initial begin
        keys = 16'h0000;
        rst  = 1'b1;
        t    = 0;
        fails = 0;
        for (i = 0; i < 16; i = i + 1) pulses[i] = 0;
        wait_ms(1);
        rst = 1'b0;
        wait_ms(5);

        // T1: no key pressed -> no pulses
        for (i = 0; i < 16; i = i + 1) expect_pulses(i, 0, "T1 idle");

        // T2: press (row0,col1) = idx 1 for 20 ms -> one pulse
        keys[1] = 1'b1;
        wait_ms(20);
        expect_pulses(1, 1, "T2 press idx1 -> one pulse");
        if (pressed[1] !== 1'b1) begin
            $display("FAIL  T2 pressed[1] not set"); fails = fails + 1;
        end
        // T3: hold 50 ms -> still one pulse (no repeat)
        wait_ms(50);
        expect_pulses(1, 1, "T3 hold -> no repeat");
        keys[1] = 1'b0;
        wait_ms(20);
        if (pressed[1] !== 1'b0) begin
            $display("FAIL  T3 pressed[1] not cleared"); fails = fails + 1;
        end
        expect_pulses(1, 1, "T3 release -> no extra pulse");

        // T5: two keys pressed together, idx 1 and idx 14
        keys[1] = 1'b1;
        keys[14] = 1'b1;
        wait_ms(25);
        expect_pulses(1, 2, "T5 multi idx1");
        expect_pulses(14, 1, "T5 multi idx14");
        keys = 16'h0000;
        wait_ms(20);

        // T6: 2 ms glitch -> rejected
        keys[0] = 1'b1;
        wait_ms(2);
        keys[0] = 1'b0;
        wait_ms(20);
        expect_pulses(0, 0, "T6 2ms glitch rejected");

        if (fails == 0) $display("TB_KEYPAD_4X4: ALL PASS");
        else            $display("TB_KEYPAD_4X4: %0d FAILED", fails);
        $finish;
    end
endmodule
