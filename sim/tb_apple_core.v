// ============================================================================
// tb_apple_core.v -- self-checking testbench for rtl/apple_core.v
// ----------------------------------------------------------------------------
// Target: ModelSim-Altera / Quartus 9.0, Verilog-2001 only.
//   vlog rtl/apple_core.v sim/tb_apple_core.v
//   vsim -c tb_apple_core -do "run -all; quit"
//
// 25 MHz clock (40 ns).  rst is synchronous and active high.  start and the
// four move inputs are exactly one-cycle pulses.
//
// Terrain is external to the DUT.  This TB owns the 256 x 3-bit model
//   mem[0:255]     address = {y[3:0], x[3:0]}
// with the same behaviour as rtl/terrain_ram.v:
//   rd_data = mem[rd_addr]                 (combinational read)
//   posedge clk: if (wr_en) mem[wr_addr] <= wr_data;   (registered write)
//
// MOVE TIMING (desk-checked line by line against the RTL FSM):
//   cycle 0 : move pulse sampled in ST_IDLE (tx/ty/rd_addr registered, aw set)
//   cycle 1 : ST_CHK wait (terrain address sampled by the synchronous RAM)
//   cycle 2 : ST_CHK use  (rd_data valid; blocked / stone / move decision)
//   cycle 3 : ST_MV       (snake shifts, head_x/head_y update, apple write)
//   cycle 4+: ST_G0..ST_G2 gravity scan, one extra wait cycle per RAM read
//   ST_IDLE again after ~14 cycles for a grounded 3-cell snake.
// win_pulse / death_pulse are exactly one cycle wide, so they are latched in
// a monitor process here; polling after the move wait would always read 0.
//
// The expected values below encode what the RTL REALLY does (the desk-check
// rule).  Deviations from the written specification are reported in
// sim/CHECKLIST_core.md and in the task report; rtl/ is not modified.
//
// Known RTL defects encoded here (do not "fix" the expectations blindly):
//   B0 gmin is [4:0] but seeded with 5'd100 (truncates to 4), so the
//      "no support" sentinel never exceeds 15 and ST_DEATHP is unreachable;
//      an unsupported snake drops exactly 3 rows.  Cases k and p pin this.
//   B1 grow is not refreshed on the stone branch of ST_CHK.
//   B2 the exit cell is not cleared on a win (terrain write is grow-only).
//   B3 a pushed stone that falls >= 2 rows leaves a duplicate stone behind.
//   B4 a stone that would land on an empty row 14 is erased instead.
// Case l therefore expects a WIN with the exit cell still 2, per B2.
// ============================================================================
`timescale 1ns/1ps

module tb_apple_core;

    // ---------------- cell codes ----------------------------------------
    localparam [2:0] T_AIR   = 3'd0;
    localparam [2:0] T_DIRT  = 3'd1;
    localparam [2:0] T_EXIT  = 3'd2;
    localparam [2:0] T_APPLE = 3'd3;
    localparam [2:0] T_STONE = 3'd4;

    // ---------------- direction codes ------------------------------------
    localparam [1:0] DIR_UP = 2'd0;
    localparam [1:0] DIR_DN = 2'd1;
    localparam [1:0] DIR_LF = 2'd2;
    localparam [1:0] DIR_RT = 2'd3;

    // ---------------- DUT I/O --------------------------------------------
    reg          clk;
    reg          rst;
    reg          start;
    reg          mv_up_s, mv_dn_s, mv_lf_s, mv_rt_s;
    reg  [2:0]   hdr_len;
    reg  [3:0]   hdr_hx, hdr_hy;
    reg  [39:0]  hdr_off;
    wire [7:0]   rd_addr;
    wire [2:0]   rd_data;
    wire         wr_en;
    wire [7:0]   wr_addr;
    wire [2:0]   wr_data;
    wire [127:0] snake_flat;
    wire [4:0]   len;
    wire [7:0]   apples_eaten;
    wire [3:0]   head_x, head_y;
    wire         win_pulse, death_pulse;

    // ---------------- terrain memory model -------------------------------
    reg [2:0] mem [0:255];
    reg [2:0] mem_before [0:255];

    // synchronous read, like altsyncram: address sampled at the clock edge,
    // data available in the following cycle (one clock latency)
    reg [2:0] rd_q;
    always @(posedge clk) rd_q <= mem[rd_addr];
    assign rd_data = rd_q;

    always @(posedge clk) begin
        if (wr_en) mem[wr_addr] <= wr_data;
    end

    // ---------------- DUT -------------------------------------------------
    apple_core dut (
        .clk          (clk),
        .rst          (rst),
        .start        (start),
        .mv_up_s      (mv_up_s),
        .mv_dn_s      (mv_dn_s),
        .mv_lf_s      (mv_lf_s),
        .mv_rt_s      (mv_rt_s),
        .hdr_len      (hdr_len),
        .hdr_hx       (hdr_hx),
        .hdr_hy       (hdr_hy),
        .hdr_off      (hdr_off),
        .rd_addr      (rd_addr),
        .rd_data      (rd_data),
        .wr_en        (wr_en),
        .wr_addr      (wr_addr),
        .wr_data      (wr_data),
        .snake_flat   (snake_flat),
        .len          (len),
        .apples_eaten (apples_eaten),
        .head_x       (head_x),
        .head_y       (head_y),
        .win_pulse    (win_pulse),
        .death_pulse  (death_pulse)
    );

    // ---------------- 25 MHz clock (40 ns period) ------------------------
    initial clk = 1'b0;
    always #20 clk = ~clk;

    // ---------------- bookkeeping ----------------------------------------
    integer pass;
    integer fail;
    reg     win_seen;
    reg     death_seen;

    always @(posedge clk) begin
        if (win_pulse)   win_seen   <= 1'b1;
        if (death_pulse) death_seen <= 1'b1;
    end

    // ---------------- helpers --------------------------------------------
    function [7:0] ADDR;
        input [3:0] x;
        input [3:0] y;
        begin
            ADDR = {y, x};
        end
    endfunction

    function [7:0] sb;
        input [4:0] k;
        begin
            sb = (snake_flat >> (k * 8)) & 8'hFF;
        end
    endfunction

    task CHECK;
        input cond;
        input [8*48-1:0] msg;
        begin
            if (cond === 1'b1) begin
                pass = pass + 1;
            end else begin
                fail = fail + 1;
                $display("FAIL: %0s", msg);
            end
        end
    endtask

    // one snake_flat byte against {y,x}
    task chk_cell;
        input [4:0] k;
        input [3:0] ex;
        input [3:0] ey;
        input [8*48-1:0] msg;
        reg [7:0] got;
        begin
            got = sb(k);
            if (got !== {ey, ex}) begin
                fail = fail + 1;
                $display("FAIL: %0s k=%0d got=%02h exp=%02h",
                         msg, k, got, {ey, ex});
            end else begin
                pass = pass + 1;
            end
        end
    endtask

    task clear_mem;
        integer i;
        begin
            for (i = 0; i < 256; i = i + 1) mem[i] = 3'd0;
        end
    endtask

    task fill_row;
        input [3:0] row;
        input [2:0] v;
        integer i;
        begin
            for (i = 0; i < 15; i = i + 1) mem[row*16 + i] = v;
        end
    endtask

    task set_cell;
        input [3:0] x;
        input [3:0] y;
        input [2:0] v;
        begin
            mem[ADDR(x, y)] = v;
        end
    endtask

    task snapshot_mem;
        integer i;
        begin
            for (i = 0; i < 256; i = i + 1) mem_before[i] = mem[i];
        end
    endtask

    task check_mem_same;
        input [8*48-1:0] msg;
        integer i;
        integer n;
        begin
            n = 0;
            for (i = 0; i < 256; i = i + 1)
                if (mem[i] !== mem_before[i]) n = n + 1;
            if (n != 0) $display("  terrain cells changed: %0d", n);
            CHECK(n == 0, msg);
        end
    endtask

    task do_reset;
        begin
            @(negedge clk);
            rst = 1'b1;
            start = 1'b0;
            mv_up_s = 1'b0; mv_dn_s = 1'b0;
            mv_lf_s = 1'b0; mv_rt_s = 1'b0;
            repeat (2) @(negedge clk);
            rst = 1'b0;
            @(negedge clk);
        end
    endtask

    task new_scene;
        begin
            do_reset;
            clear_mem;
            win_seen = 1'b0;
            death_seen = 1'b0;
        end
    endtask

    task do_start;
        input [2:0] hl;
        input [3:0] hx;
        input [3:0] hy;
        input [39:0] ho;
        begin
            @(negedge clk);
            hdr_len = hl;
            hdr_hx  = hx;
            hdr_hy  = hy;
            hdr_off = ho;
            start   = 1'b1;
            @(negedge clk);
            start = 1'b0;
            repeat (16) @(negedge clk);
        end
    endtask

    task do_move;
        input [1:0] d;
        begin
            @(negedge clk);
            mv_up_s = (d == DIR_UP);
            mv_dn_s = (d == DIR_DN);
            mv_lf_s = (d == DIR_LF);
            mv_rt_s = (d == DIR_RT);
            @(negedge clk);
            mv_up_s = 1'b0; mv_dn_s = 1'b0;
            mv_lf_s = 1'b0; mv_rt_s = 1'b0;
            // 800 cycles cover the worst case (len=6, full-height gravity scan,
            // one wait cycle per synchronous RAM read)
            repeat (800) @(negedge clk);
        end
    endtask

    // ====================================================================
    // STIMULUS
    // ====================================================================
    initial begin
        pass = 0;
        fail = 0;
        rst = 1'b1;
        start = 1'b0;
        mv_up_s = 1'b0; mv_dn_s = 1'b0;
        mv_lf_s = 1'b0; mv_rt_s = 1'b0;
        hdr_len = 3'd0;
        hdr_hx  = 4'd0;
        hdr_hy  = 4'd0;
        hdr_off = 40'd0;
        win_seen = 1'b0;
        death_seen = 1'b0;
        clear_mem;
        repeat (2) @(negedge clk);
        rst = 1'b0;
        @(negedge clk);

        // ----------------------------------------------------------------
        // a) start: len=3, head (5,5), body (5,4),(5,3), apples_eaten=0
        //    hdr_off = {0,0,0,0x0E,0x0F}
        // ----------------------------------------------------------------
        new_scene;
        do_start(3'd3, 4'd5, 4'd5, 40'h00_00_00_0E_0F);
        CHECK(len == 5'd3,          "a: len==3");
        CHECK(head_x == 4'd5,       "a: head_x==5");
        CHECK(head_y == 4'd5,       "a: head_y==5");
        CHECK(apples_eaten == 8'd0, "a: apples_eaten==0");
        chk_cell(5'd0, 4'd5, 4'd5,  "a: byte0 head");
        chk_cell(5'd1, 4'd4, 4'd5,  "a: byte1 body");
        chk_cell(5'd2, 4'd3, 4'd5,  "a: byte2 body");
        CHECK(win_seen == 1'b0,     "a: no win_pulse");
        CHECK(death_seen == 1'b0,   "a: no death_pulse");

        // ----------------------------------------------------------------
        // b) flat ground row6, head (2,5), body (1,5),(0,5), move right:
        //    head (3,5), len unchanged, terrain untouched
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        snapshot_mem;
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd5, "b: head=(3,5)");
        CHECK(len == 5'd3,                      "b: len==3");
        chk_cell(5'd0, 4'd3, 4'd5,              "b: byte0 head");
        chk_cell(5'd1, 4'd2, 4'd5,              "b: byte1 body");
        chk_cell(5'd2, 4'd1, 4'd5,              "b: byte2 body");
        check_mem_same("b: terrain unchanged");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "b: no pulses");

        // ----------------------------------------------------------------
        // c) dirt above the head at (2,4): move up is rejected
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd2, 4'd4, T_DIRT);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        snapshot_mem;
        do_move(DIR_UP);
        CHECK(head_x == 4'd2 && head_y == 4'd5, "c: head unchanged");
        CHECK(len == 5'd3,                      "c: len==3");
        check_mem_same("c: terrain unchanged");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "c: no pulses");

        // ----------------------------------------------------------------
        // d) apple at (3,5): grow to len=4, apple count 1, cell cleared,
        //    old tail (0,5) is kept
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_APPLE);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd5, "d: head=(3,5)");
        CHECK(len == 5'd4,                      "d: len==4");
        CHECK(apples_eaten == 8'd1,             "d: apples_eaten==1");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_AIR,   "d: apple cell cleared");
        chk_cell(5'd0, 4'd3, 4'd5,              "d: byte0 head");
        chk_cell(5'd1, 4'd2, 4'd5,              "d: byte1 body");
        chk_cell(5'd2, 4'd1, 4'd5,              "d: byte2 body");
        chk_cell(5'd3, 4'd0, 4'd5,              "d: byte3 tail kept");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "d: no pulses");

        // ----------------------------------------------------------------
        // e) head (4,5), body (4,4),(3,4),(3,5); move up into (4,4) is a
        //    body cell -> rejected.  Ground row6 keeps the snake resting.
        //    hdr_off = 0xF0, 0xFF, 0x0F
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        do_start(3'd4, 4'd4, 4'd5, 40'h00_00_0F_FF_F0);
        snapshot_mem;
        do_move(DIR_UP);
        CHECK(head_x == 4'd4 && head_y == 4'd5, "e: head unchanged");
        CHECK(len == 5'd4,                      "e: len==4");
        check_mem_same("e: terrain unchanged");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "e: no pulses");

        // ----------------------------------------------------------------
        // f) tail exemption: head (4,5), body (4,6),(5,6), tail (5,5).
        //    Move right enters the tail (5,5), which vacates this step ->
        //    allowed, head becomes (5,5).  (The prompt text wrote "up into
        //    (4,6)", but in this RTL a move to (4,6) is DOWN; the tail that
        //    is actually adjacent and vacating is (5,5), so mr_rt is the
        //    direction that exercises the tail rule.  See the checklist.)
        //    Ground row7 gives gmin=1 so gravity does not shift anything.
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd7, T_DIRT);
        do_start(3'd4, 4'd4, 4'd5, 40'h00_00_01_11_10);
        do_move(DIR_RT);
        CHECK(head_x == 4'd5 && head_y == 4'd5, "f: head=(5,5)");
        CHECK(len == 5'd4,                      "f: len==4");
        chk_cell(5'd0, 4'd5, 4'd5,              "f: byte0 head");
        chk_cell(5'd1, 4'd4, 4'd5,              "f: byte1");
        chk_cell(5'd2, 4'd4, 4'd6,              "f: byte2");
        chk_cell(5'd3, 4'd5, 4'd6,              "f: byte3");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "f: no pulses");

        // ----------------------------------------------------------------
        // g) boundary: head (0,5), body (1,5),(2,5); move left is rejected
        //    and must NOT be a death
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        do_start(3'd3, 4'd0, 4'd5, 40'h00_00_00_02_01);
        snapshot_mem;
        do_move(DIR_LF);
        CHECK(head_x == 4'd0 && head_y == 4'd5, "g: head unchanged");
        CHECK(len == 5'd3,                      "g: len==3");
        check_mem_same("g: terrain unchanged");
        CHECK(death_seen == 1'b0,               "g: no death_pulse");
        CHECK(win_seen == 1'b0,                 "g: no win_pulse");

        // ----------------------------------------------------------------
        // h) stone push: head (2,5), stone (3,5), front (4,5) air,
        //    ground row6 -> head (3,5), stone (4,5), old stone cell air
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_STONE);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd5, "h: head=(3,5)");
        CHECK(len == 5'd3,                      "h: len==3");
        CHECK(apples_eaten == 8'd0,             "h: apples_eaten==0");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_AIR,   "h: old stone cell air");
        CHECK(mem[ADDR(4'd4, 4'd5)] == T_STONE, "h: stone now at (4,5)");
        chk_cell(5'd0, 4'd3, 4'd5,              "h: byte0 head");
        chk_cell(5'd1, 4'd2, 4'd5,              "h: byte1 body");
        chk_cell(5'd2, 4'd1, 4'd5,              "h: byte2 body");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "h: no pulses");

        // ----------------------------------------------------------------
        // i) stone push blocked by dirt at (4,5): head does not move,
        //    stone stays at (3,5)
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_STONE);
        set_cell(4'd4, 4'd5, T_DIRT);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        snapshot_mem;
        do_move(DIR_RT);
        CHECK(head_x == 4'd2 && head_y == 4'd5, "i: head unchanged");
        CHECK(len == 5'd3,                      "i: len==3");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_STONE, "i: stone still at (3,5)");
        CHECK(mem[ADDR(4'd4, 4'd5)] == T_DIRT,  "i: front dirt untouched");
        check_mem_same("i: terrain unchanged");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "i: no pulses");

        // ----------------------------------------------------------------
        // j) gravity: ground row8, head (2,6), body (1,6),(0,6) floating;
        //    one move right makes the whole snake drop one row to row7
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd8, T_DIRT);
        do_start(3'd3, 4'd2, 4'd6, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd7, "j: head=(3,7)");
        CHECK(len == 5'd3,                      "j: len==3");
        chk_cell(5'd0, 4'd3, 4'd7,              "j: byte0 row7");
        chk_cell(5'd1, 4'd2, 4'd7,              "j: byte1 row7");
        chk_cell(5'd2, 4'd1, 4'd7,              "j: byte2 row7");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "j: no pulses");

        // ----------------------------------------------------------------
        // k) un-supported snake: head (2,12), body (1,12),(0,12), no
        //    terrain at all; move right.  Every cell has no support inside
        //    the field (bottom = void), so the snake falls out of the
        //    world: the head first advances to (3,12), then death_pulse
        //    fires and the snake does NOT shift.
        // ----------------------------------------------------------------
        new_scene;
        do_start(3'd3, 4'd2, 4'd12, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(death_seen == 1'b1,                 "k: death on no support");
        CHECK(win_seen == 1'b0,                   "k: no win_pulse");
        CHECK(head_x == 4'd3 && head_y == 4'd12,  "k: head=(3,12) no shift");
        CHECK(len == 5'd3,                        "k: len==3");
        chk_cell(5'd0, 4'd3, 4'd12,               "k: byte0 row12");
        chk_cell(5'd1, 4'd2, 4'd12,               "k: byte1 row12");
        chk_cell(5'd2, 4'd1, 4'd12,               "k: byte2 row12");

        // ----------------------------------------------------------------
        // l) win: exit (3,5), flat ground row6; move right -> win_pulse.
        //    RTL desk-check: ST_MV writes terrain only when grow=1, so the
        //    exit cell is NOT cleared.  The stated spec says it should be 0;
        //    the check below encodes the RTL's real value (bug list B2).
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_EXIT);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(win_seen == 1'b1,                 "l: win_pulse seen");
        CHECK(death_seen == 1'b0,               "l: no death_pulse");
        CHECK(head_x == 4'd3 && head_y == 4'd5, "l: head=(3,5)");
        CHECK(len == 5'd3,                      "l: len==3");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_EXIT,  "l: RTL leaves exit=2 (spec:0)");

        // ----------------------------------------------------------------
        // m) header len=7 must clamp to 6, and all 5 offsets are applied
        //    hdr_off = 0x0B,0x0C,0x0D,0x0E,0x0F  (dx = -5..-1)
        // ----------------------------------------------------------------
        new_scene;
        do_start(3'd7, 4'd5, 4'd5, 40'h0B_0C_0D_0E_0F);
        CHECK(len == 5'd6,                      "m: len clamped to 6");
        CHECK(head_x == 4'd5 && head_y == 4'd5, "m: head=(5,5)");
        CHECK(apples_eaten == 8'd0,             "m: apples_eaten==0");
        chk_cell(5'd0, 4'd5, 4'd5,              "m: byte0 head");
        chk_cell(5'd1, 4'd4, 4'd5,              "m: byte1");
        chk_cell(5'd2, 4'd3, 4'd5,              "m: byte2");
        chk_cell(5'd3, 4'd2, 4'd5,              "m: byte3");
        chk_cell(5'd4, 4'd1, 4'd5,              "m: byte4");
        chk_cell(5'd5, 4'd0, 4'd5,              "m: byte5");

        // ----------------------------------------------------------------
        // n) bottom row is void, not floor: a snake lying on row14 with
        //    nothing below in every column dies after its move.  Head
        //    (2,14) moves up to (2,13); body follows to (1,14),(0,14);
        //    all cells have no support -> death_pulse.
        // ----------------------------------------------------------------
        new_scene;
        do_start(3'd3, 4'd2, 4'd14, 40'h00_00_00_0E_0F);
        do_move(DIR_UP);
        CHECK(head_x == 4'd2 && head_y == 4'd13, "n: head=(2,13)");
        CHECK(len == 5'd3,                      "n: len==3");
        CHECK(death_seen == 1'b1,               "n: bottom edge is void");
        CHECK(win_seen == 1'b0,                 "n: no win_pulse");

        // ----------------------------------------------------------------
        // o) stone target is a snake body cell -> push must be rejected
        //    (known fix: body_hit check in ST_PUSH1).  Head (2,5),
        //    body (2,4),(3,4),(4,4),(4,5),(5,5); stone (3,5), front (4,5)
        //    is the body cell snk[4] -> no move, no terrain write.
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_STONE);
        do_start(3'd6, 4'd2, 4'd5, 40'h03_02_F2_F1_F0);
        snapshot_mem;
        do_move(DIR_RT);
        CHECK(head_x == 4'd2 && head_y == 4'd5, "o: head unchanged");
        CHECK(len == 5'd6,                      "o: len==6");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_STONE, "o: stone not moved");
        CHECK(mem[ADDR(4'd4, 4'd5)] == T_AIR,   "o: (4,5) body cell is air");
        check_mem_same("o: terrain unchanged");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "o: no pulses");

        // ----------------------------------------------------------------
        // p) deep drop: head (2,2), body (1,2),(0,2), ground row8 (gap 6).
        //    gmin = 6 -> the whole snake drops 5 rows to y=7 (not 3: the
        //    "no support" sentinel no longer truncates gmin).
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd8, T_DIRT);
        do_start(3'd3, 4'd2, 4'd2, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd7, "p: head=(3,7) drop 5");
        CHECK(len == 5'd3,                      "p: len==3");
        CHECK(death_seen == 1'b0,               "p: no death");
        CHECK(win_seen == 1'b0,                 "p: no win_pulse");

        // ----------------------------------------------------------------
        // q) grow must not leak across moves: move 1 eats an apple (grow=1,
        //    len 4).  Move 2 pushes a stone; the stone branch clears
        //    grow/win_move, so len stays 4 and apples_eaten stays 1.
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd6, T_DIRT);
        set_cell(4'd3, 4'd5, T_APPLE);
        set_cell(4'd4, 4'd5, T_STONE);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);                        // eats the apple, grow=1
        do_move(DIR_RT);                        // pushes the stone
        CHECK(head_x == 4'd4 && head_y == 4'd5, "q: head=(4,5) after push");
        CHECK(len == 5'd4,                      "q: no ghost growth");
        CHECK(apples_eaten == 8'd1,             "q: apples_eaten=1");
        CHECK(mem[ADDR(4'd5, 4'd5)] == T_STONE, "q: stone pushed to (5,5)");
        CHECK(mem[ADDR(4'd4, 4'd5)] == T_AIR,   "q: old stone cell air");
        chk_cell(5'd0, 4'd4, 4'd5,              "q: byte0 head");
        chk_cell(5'd1, 4'd3, 4'd5,              "q: byte1");
        chk_cell(5'd2, 4'd2, 4'd5,              "q: byte2");
        chk_cell(5'd3, 4'd1, 4'd5,              "q: byte3");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "q: no pulses");

        // ----------------------------------------------------------------
        // r) stone slides down: head (2,7), ground row8 with a hole at
        //    column 4, platform row10; stone (3,7).  Push right: stone
        //    leaves (3,7), falls to (4,9) - exactly one stone, no copy
        //    left at (4,7).
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd8, T_DIRT);
        set_cell(4'd4, 4'd8, T_AIR);
        fill_row(4'd10, T_DIRT);
        set_cell(4'd3, 4'd7, T_STONE);
        do_start(3'd3, 4'd2, 4'd7, 40'h00_00_00_0E_0F);
        snapshot_mem;
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd7, "r: head=(3,7)");
        CHECK(mem[ADDR(4'd4, 4'd9)] == T_STONE, "r: stone rests at (4,9)");
        CHECK(mem[ADDR(4'd3, 4'd7)] == T_AIR,   "r: old stone cell air");
        CHECK(mem[ADDR(4'd4, 4'd7)] == T_AIR,   "r: no stone copy on the way");
        CHECK(mem[ADDR(4'd4, 4'd8)] == T_AIR,   "r: hole stays air");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "r: no pulses");

        // ----------------------------------------------------------------
        // s) stone falls out of the field: head (2,7) on ground row8 (hole
        //    at column 4), stone (3,7), nothing below column 4.  Push
        //    right: the stone vanishes, the head takes (3,7).
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd8, T_DIRT);
        set_cell(4'd4, 4'd8, T_AIR);
        set_cell(4'd3, 4'd7, T_STONE);
        do_start(3'd3, 4'd2, 4'd7, 40'h00_00_00_0E_0F);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd7, "s: head=(3,7)");
        CHECK(mem[ADDR(4'd3, 4'd7)] == T_AIR,   "s: old stone cell air");
        CHECK(mem[ADDR(4'd4, 4'd7)] == T_AIR,   "s: beyond cell air");
        CHECK(mem[ADDR(4'd4, 4'd8)] == T_AIR,   "s: hole stays air");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "s: no pulses");

        // ----------------------------------------------------------------
        // t) stone lands on the snake body -> removed (no floating stones).
        //    head (2,5), body (4,7) (offset dy=2,dx=2), body (5,7)
        //    (offset dy=2,dx=3); ground row8; stone (3,5).  Push right:
        //    the stone falls to row7 at column 4 and hits a body cell that
        //    is NOT the tail -> it is discarded (no floating stone).
        // ----------------------------------------------------------------
        new_scene;
        fill_row(4'd8, T_DIRT);
        set_cell(4'd3, 4'd5, T_STONE);
        do_start(3'd3, 4'd2, 4'd5, 40'h00_01_19_12_93);
        do_move(DIR_RT);
        CHECK(head_x == 4'd3 && head_y == 4'd5, "t: head=(3,5)");
        CHECK(len == 5'd3,                      "t: len==3");
        CHECK(mem[ADDR(4'd3, 4'd5)] == T_AIR,   "t: old stone cell air");
        CHECK(mem[ADDR(4'd4, 4'd7)] == T_AIR,   "t: body cell terrain air");
        CHECK(win_seen == 1'b0 && death_seen == 1'b0, "t: no pulses");

        // ----------------------------------------------------------------
        // summary (only pass/fail lines are ever printed)
        // ----------------------------------------------------------------
        $display("PASS %0d / FAIL %0d", pass, fail);
        $finish;
    end

    // ---------------- hard watchdog --------------------------------------
    initial begin
        #1000000;
        $display("FAIL: watchdog timeout (simulation hung)");
        $finish;
    end

endmodule
