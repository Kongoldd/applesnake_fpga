// =====================================================================
// tb_game_fsm.v -- self-checking testbench for rtl/game_fsm.v
//
// DUT: game_fsm (MENU/PLAY/PAUSE/EDIT/DEATH/WIN + level-load sequencer
//      + knob arbitration).
//
// Self-checking, integer PASS/FAIL.  No external files.
//
// Hierarchy note: the two hold-counter checks use `force`/`release` on
// tb_game_fsm.u_dut.hold_cnt to skip the 37.5 M cycle (1.5 s) hold.
// This is desk-check-only (no simulator on this machine) and the path
// matches the DUT instance name below.
//
// RTL revision tested: rtl/game_fsm.v as of 2026-12-11 (includes the
// Q_RST ld_play guard, so a load started from PLAY and abandoned with
// F5 stays in MENU when it completes).
// =====================================================================
`timescale 1ns/1ps

module tb_game_fsm;

    reg        clk;
    reg        rst;

    reg  [9:0] kp;
    wire       kf1, kf2, kf3, kf4, kf5, kf6, kf7, kf8, kf9, kf10;

    reg  [7:0] sw;

    // loader model
    reg        loader_busy;
    reg        loader_done;

    reg        win_scroll_done;
    reg        core_win;
    reg        core_death;
    reg        ed_ok;
    reg        ed_fail;

    wire [2:0] state;
    wire       core_rst, core_start;
    wire [2:0] lvl;
    wire       src;
    wire       load_start;
    wire       load_src;
    wire [2:0] load_lvl;
    wire [2:0] lv_num;
    wire       level_active, custom_active, edit_mode;
    wire       invalid_sel, custom_saved;
    wire [2:0] state_o;
    wire       load_busy;

    // ------------------------------------------------------------------
    // DUT instance name is fixed: tests use u_dut.hold_cnt for force.
    // ------------------------------------------------------------------
    game_fsm u_dut (
        .clk             (clk),
        .rst             (rst),
        .kf1             (kf1),
        .kf2             (kf2),
        .kf3             (kf3),
        .kf4             (kf4),
        .kf5             (kf5),
        .kf6             (kf6),
        .kf7             (kf7),
        .kf8             (kf8),
        .kf9             (kf9),
        .kf10            (kf10),
        .sw              (sw),
        .loader_busy     (loader_busy),
        .loader_done     (loader_done),
        .win_scroll_done (win_scroll_done),
        .core_win        (core_win),
        .core_death      (core_death),
        .ed_ok           (ed_ok),
        .ed_fail         (ed_fail),
        .state           (state),
        .core_rst        (core_rst),
        .core_start      (core_start),
        .lvl             (lvl),
        .src             (src),
        .load_start      (load_start),
        .load_src        (load_src),
        .load_lvl        (load_lvl),
        .lv_num          (lv_num),
        .level_active    (level_active),
        .custom_active   (custom_active),
        .edit_mode       (edit_mode),
        .invalid_sel     (invalid_sel),
        .custom_saved    (custom_saved),
        .state_o         (state_o),
        .load_busy       (load_busy)
    );

    // ------------------------------------------------------------------
    // Clock 25 MHz -> 40 ns period
    // ------------------------------------------------------------------
    initial clk = 1'b0;
    always #20 clk = ~clk;

    // ------------------------------------------------------------------
    // Button model: kp is a one-hot-ish mask, press() drives exactly one
    // of kf1..kf10 for one full clock cycle.
    // ------------------------------------------------------------------
    localparam [9:0] K1  = 10'h001,
                     K2  = 10'h002,
                     K3  = 10'h004,
                     K4  = 10'h008,
                     K5  = 10'h010,
                     K6  = 10'h020,
                     K7  = 10'h040,
                     K8  = 10'h080,
                     K9  = 10'h100,
                     K10 = 10'h200;

    assign kf1  = kp[0];
    assign kf2  = kp[1];
    assign kf3  = kp[2];
    assign kf4  = kp[3];
    assign kf5  = kp[4];
    assign kf6  = kp[5];
    assign kf7  = kp[6];
    assign kf8  = kp[7];
    assign kf9  = kp[8];
    assign kf10 = kp[9];

    task press;
        input [9:0] mask;
        begin
            @(negedge clk);
            kp = mask;
            @(posedge clk);
            #1;
            kp = 10'd0;
        end
    endtask

    task wait_cycles;
        input integer n;
        begin
            repeat (n) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    // core_rst / core_start are 1-cycle pulses: capture them.
    integer core_rst_p;
    integer core_start_p;
    always @(posedge clk) begin
        if (rst) begin
            core_rst_p   <= 0;
            core_start_p <= 0;
        end else begin
            if (core_rst)   core_rst_p   <= core_rst_p + 1;
            if (core_start) core_start_p <= core_start_p + 1;
        end
    end

    // ------------------------------------------------------------------
    // loader model: busy 60 cycles after load_start, then done for 1 cycle
    // ------------------------------------------------------------------
    reg [7:0] ld_cnt;
    always @(posedge clk) begin
        if (rst) begin
            loader_busy <= 1'b0;
            loader_done <= 1'b0;
            ld_cnt      <= 8'd0;
        end else begin
            loader_done <= 1'b0;
            if (ld_cnt == 8'd0) begin
                if (load_start) begin
                    loader_busy <= 1'b1;
                    ld_cnt      <= 8'd60;
                end
            end else begin
                ld_cnt <= ld_cnt - 8'd1;
                if (ld_cnt == 8'd1) begin
                    loader_busy <= 1'b0;
                    loader_done <= 1'b1;
                end
            end
        end
    end

    // ------------------------------------------------------------------
    // scoreboard
    // ------------------------------------------------------------------
    integer checks;
    integer errors;
    integer tb_pass;

    task CHECK;
        input cond;
        input [8*100-1:0] msg;
        begin
            checks = checks + 1;
            if (cond) begin
                $display("[PASS] %0t ns : %0s", $time, msg);
            end else begin
                errors = errors + 1;
                $display("[FAIL] %0t ns : %0s", $time, msg);
            end
        end
    endtask

    task do_reset;
        begin
            sw              = 8'd0;
            kp              = 10'd0;
            core_win        = 1'b0;
            core_death      = 1'b0;
            ed_ok           = 1'b0;
            ed_fail         = 1'b0;
            win_scroll_done = 1'b0;
            rst             = 1'b1;
            repeat (3) @(posedge clk);
            #1;
            rst = 1'b0;
            @(negedge clk);
        end
    endtask

    task set_sw;
        input [7:0] v;
        begin
            sw = v;
            wait_cycles(3);
        end
    endtask

    // ==================================================================
    // Main sequence
    // ==================================================================
    initial begin
        checks  = 0;
        errors  = 0;
        tb_pass = 0;

        $display("=== tb_game_fsm start ===");

        // ------------------------------------------------------------------
        // (a) reset state: MENU, lv_num=0, level_active=0, invalid_sel=1
        // ------------------------------------------------------------------
        do_reset();
        wait_cycles(2);
        CHECK(state === 3'd0, "a reset: state=S_MENU");
        CHECK(lv_num === 3'd0, "a reset: lv_num=0");
        CHECK(level_active === 1'b0, "a reset: level_active=0");
        CHECK(invalid_sel === 1'b1, "a reset: sw=0 without custom -> invalid_sel=1");
        CHECK(edit_mode === 1'b0, "a reset: edit_mode=0");
        CHECK(load_busy === 1'b0, "a reset: no load in progress");

        // ------------------------------------------------------------------
        // (b) menu display with sw=3: active level 2, valid
        // ------------------------------------------------------------------
        set_sw(8'd3);
        CHECK(state === 3'd0, "b sw=3: still MENU");
        CHECK(level_active === 1'b1, "b sw=3: level_active=1");
        CHECK(lv_num === 3'd2, "b sw=3: lv_num=2");
        CHECK(invalid_sel === 1'b0, "b sw=3: invalid_sel=0");
        CHECK(custom_active === 1'b0, "b sw=3: custom_active=0");

        set_sw(8'd8);
        CHECK(level_active === 1'b1, "b sw=8: level_active=1");
        CHECK(lv_num === 3'd7, "b sw=8: lv_num=7");
        CHECK(invalid_sel === 1'b0, "b sw=8: invalid_sel=0");

        set_sw(8'd9);
        CHECK(level_active === 1'b0, "b sw=9: level_active=0");
        CHECK(invalid_sel === 1'b1, "b sw=9: invalid_sel=1");
        press(K1);
        wait_cycles(40);
        CHECK(load_busy === 1'b0, "b sw=9: F1 ignored, no load");
        CHECK(state === 3'd0, "b sw=9: still MENU after F1");

        // ------------------------------------------------------------------
        // (c) sw=3 + F1 -> load -> PLAY, lvl=2, src=0
        // ------------------------------------------------------------------
        set_sw(8'd3);
        press(K1);
        wait_cycles(1);
        CHECK(load_busy === 1'b1, "c F1: load_start issued, load_busy=1");
        CHECK(load_lvl === 3'd2, "c F1: load_lvl=2");
        CHECK(load_src === 1'b0, "c F1: load_src=0 (built-in)");
        wait_cycles(100);
        CHECK(state === 3'd1, "c F1: state=S_PLAY after load");
        CHECK(lvl === 3'd2, "c F1: lvl=2");
        CHECK(src === 1'b0, "c F1: src=0 built-in");
        CHECK(core_start_p >= 1, "c F1: core_start pulse");
        CHECK(core_rst_p >= 1, "c F1: core_rst pulse");

        // ------------------------------------------------------------------
        // (d) PLAY: kf2 -> PAUSE -> kf2 -> PLAY -> kf5 -> MENU
        // ------------------------------------------------------------------
        press(K2);
        wait_cycles(2);
        CHECK(state === 3'd2, "d kf2: state=S_PAUSE");
        press(K2);
        wait_cycles(2);
        CHECK(state === 3'd1, "d kf2 again: state=S_PLAY");
        press(K5);
        wait_cycles(2);
        CHECK(state === 3'd0, "d kf5: state=S_MENU");
        CHECK(edit_mode === 1'b0, "d kf5: edit_mode=0");

        // back to PLAY for the next cases
        press(K1);
        wait_cycles(120);
        CHECK(state === 3'd1, "d reload: state=S_PLAY");

        // ------------------------------------------------------------------
        // (e) PLAY: core_death -> DEATH; kf1 -> reload -> PLAY
        // ------------------------------------------------------------------
        @(posedge clk); #1;
        core_death = 1'b1;
        wait_cycles(1);
        core_death = 1'b0;
        CHECK(state === 3'd4, "e core_death: state=S_DEATH");
        press(K1);
        wait_cycles(120);
        CHECK(state === 3'd1, "e kf1: retry reload -> S_PLAY");
        CHECK(lvl === 3'd2, "e retry: same level lvl=2");

        // ------------------------------------------------------------------
        // (f) PLAY: core_win -> WIN; win_scroll_done -> holdwin
        // ------------------------------------------------------------------
        @(posedge clk); #1;
        core_win = 1'b1;
        wait_cycles(1);
        core_win = 1'b0;
        CHECK(state === 3'd5, "f core_win: state=S_WIN");
        @(posedge clk); #1;
        win_scroll_done = 1'b1;
        @(posedge clk); #1;
        win_scroll_done = 1'b0;
        wait_cycles(1);
        CHECK(u_dut.holdwin === 1'b1, "f win_scroll_done: holdwin=1");

        // ------------------------------------------------------------------
        // (g) WIN hold counter: shortcut 37.5M with force/release
        //     g7a: hold fires -> next built-in level auto load -> PLAY lvl=3
        //     g7b: hold fires at level 2 but F5 -> MENU
        // ------------------------------------------------------------------
        wait_cycles(20);
        CHECK(state === 3'd5, "g7a: still S_WIN while holding");

        force u_dut.hold_cnt = 26'd37_499_990;
        wait_cycles(1);
        release u_dut.hold_cnt;
        wait_cycles(15);
        CHECK(lvl === 3'd3, "g7a: hold fired -> lvl incremented to 3");
        CHECK(load_busy === 1'b1, "g7a: hold fired -> auto reload started");
        wait_cycles(1000);
        CHECK(state === 3'd1, "g7a: auto reload -> S_PLAY");
        CHECK(lvl === 3'd3, "g7a: playing level 3");

        // g7b: from PLAY level 3 win again, then F5 during the hold
        @(posedge clk); #1;
        core_win = 1'b1;
        wait_cycles(1);
        core_win = 1'b0;
        CHECK(state === 3'd5, "g7b: state=S_WIN");
        @(posedge clk); #1;
        win_scroll_done = 1'b1;
        @(posedge clk); #1;
        win_scroll_done = 1'b0;
        wait_cycles(1);
        CHECK(u_dut.holdwin === 1'b1, "g7b: holdwin=1");

        press(K5);
        wait_cycles(2);
        CHECK(state === 3'd0, "g7b: F5 during hold -> S_MENU");

        // re-enter PLAY at level 3 (sw=4 -> lvl 3) and let the hold fire
        set_sw(8'd4);
        press(K1);
        wait_cycles(150);
        CHECK(state === 3'd1 && lvl === 3'd3, "g7b: back in PLAY lvl=3");
        @(posedge clk); #1;
        core_win = 1'b1;
        wait_cycles(1);
        core_win = 1'b0;
        @(posedge clk); #1;
        win_scroll_done = 1'b1;
        @(posedge clk); #1;
        win_scroll_done = 1'b0;
        wait_cycles(1);
        CHECK(u_dut.holdwin === 1'b1, "g7b: holdwin=1");
        force u_dut.hold_cnt = 26'd37_499_990;
        wait_cycles(1);
        release u_dut.hold_cnt;
        wait_cycles(15);
        CHECK(lvl === 3'd4, "g7b: hold fired -> next level lvl=4");
        CHECK(load_busy === 1'b1, "g7b: auto reload started");
        wait_cycles(1000);
        CHECK(state === 3'd1 && lvl === 3'd4, "g7b: auto reload -> S_PLAY lvl=4");

        // ------------------------------------------------------------------
        // (h) PLAY mid-load F5 -> MENU, load completes but state stays MENU
        // ------------------------------------------------------------------
        press(K5);              // back to MENU first
        wait_cycles(2);
        CHECK(state === 3'd0, "h: F5 -> S_MENU");
        set_sw(8'd3);
        press(K1);
        wait_cycles(150);
        CHECK(state === 3'd1 && lvl === 3'd2, "h: back in PLAY lvl=2");
        press(K6);              // restart in PLAY -> load while state=PLAY
        wait_cycles(1);
        CHECK(load_busy === 1'b1, "h: restart load started");
        CHECK(state === 3'd1, "h: load started while still in PLAY");
        press(K5);
        wait_cycles(2);
        CHECK(state === 3'd0, "h: F5 during load -> S_MENU");
        wait_cycles(200);
        CHECK(state === 3'd0, "h: load done (ld_play=0) -> state stays MENU");
        CHECK(load_busy === 1'b0, "h: load finished");

        // ------------------------------------------------------------------
        // (i) MENU kf4 -> EDIT; ed_ok -> PLAY src=1 custom; back to MENU
        // ------------------------------------------------------------------
        set_sw(8'd0);
        press(K4);
        wait_cycles(2);
        CHECK(state === 3'd3, "i kf4: state=S_EDIT");
        CHECK(edit_mode === 1'b1, "i kf4: edit_mode=1");
        CHECK(level_active === 1'b0, "i EDIT: level_active=0");

        @(posedge clk); #1;
        ed_ok = 1'b1;
        wait_cycles(1);
        ed_ok = 1'b0;
        wait_cycles(200);
        CHECK(state === 3'd1, "i ed_ok: state=S_PLAY (custom try-play)");
        CHECK(src === 1'b1, "i ed_ok: src=1 custom");
        CHECK(custom_saved === 1'b1, "i ed_ok: custom_saved=1");
        CHECK(load_lvl === 3'd0, "i ed_ok: load_lvl=0");
        CHECK(edit_mode === 1'b0, "i ed_ok: edit_mode=0");

        press(K5);
        wait_cycles(2);
        CHECK(state === 3'd0, "i kf5: state=S_MENU");
        CHECK(lv_num === 3'd0, "i MENU: sw=0 custom saved -> lv_num=0");
        CHECK(invalid_sel === 1'b0, "i MENU: invalid_sel=0");
        CHECK(custom_active === 1'b1, "i MENU: custom_active=1");

        set_sw(8'd3);
        CHECK(lv_num === 3'd2 && level_active === 1'b1 && invalid_sel === 1'b0,
              "i MENU: sw=3 display restored");

        // custom level start from MENU: sw=0 F1 -> src=1 PLAY
        set_sw(8'd0);
        press(K1);
        wait_cycles(200);
        CHECK(state === 3'd1 && src === 1'b1, "i custom F1: PLAY src=1");

        // ------------------------------------------------------------------
        // (j) reset clears knob memory
        // ------------------------------------------------------------------
        do_reset();
        wait_cycles(2);
        CHECK(custom_saved === 1'b0, "j reset: custom_saved=0");
        CHECK(sw === 8'd0, "j reset: TB drove sw=0");

        $display("=== tb_game_fsm done: %0d checks, %0d errors ===",
                 checks, errors);
        if (errors == 0) begin
            tb_pass = 1;
            $display("RESULT: PASS");
        end else begin
            $display("RESULT: FAIL");
        end
        $finish;
    end

    // watchdog
    initial begin
        repeat (2000000) @(posedge clk);
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
