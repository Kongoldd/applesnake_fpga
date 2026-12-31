// =====================================================================
// tb_vga_ctrl.v -- self-checking testbench for rtl/vga_ctrl.v
//
// DUT: vga_ctrl (640x480 @ 25 MHz, 800x525 total, 1-cycle RGB/sync
//      pipeline, 30x30 sprites from rtl/sprite_rom.v, 30-px cells).
//
// Geometry: cell (gx,gy) origin = (95 + 30*gx, 15 + 30*gy), 0..29 px local.
// Sprite variants: 0 floor 1 stone 2 apple 3 hole, 4..7 head,
//                  8..11 body, 12..19 bend, 20..23 tail.
//
// Tests:
//   a) hsyncb low 96 of 800 pixels, vsyncb low 2 of 525 lines;
//   b) active area sky, blanking black (whole frame, state=PLAY len=0);
//   c) xcnt/ycnt wrap at 800 / 525;
//   d) snake head r2 + tail r2 (head (0,0), body (1,0));
//   d2) bend: head (2,0), body (1,0), tail (1,1) -> head r0,
//       bendA r0, tail r3;
//   e) editor spawn preview (head r0 + two body r0 cells);
//   f) terrain sprites: floor / stone / apple / hole / air;
//   g) MENU cover: 8x title "苹果蛇" white on cyan (probe 100,180 white,
//      68,180 sky).
// =====================================================================
`timescale 1ns/1ps

module tb_vga_ctrl;

    reg         clk;
    reg         rst;

    reg  [2:0]  state;
    reg         edit_mode;
    reg  [3:0]  cx, cy;
    reg  [127:0] snake_flat;
    reg  [4:0]  len;
    reg  [3:0]  spawn_x, spawn_y;
    reg         spawn_valid;

    wire [7:0]  rb;
    wire        r, g, b;
    wire        hsyncb, vsyncb;

    reg  [2:0]  tmap [0:255];
    integer ti;
    initial begin
        for (ti = 0; ti < 256; ti = ti + 1) tmap[ti] = 3'd0;   // air
    end

    // ------------------------------------------------------------------
    vga_ctrl u_dut (
        .clk        (clk),
        .rst        (rst),
        .state      (state),
        .edit_mode  (edit_mode),
        .cx         (cx),
        .cy         (cy),
        .snake_flat (snake_flat),
        .len        (len),
        .spawn_x    (spawn_x),
        .spawn_y    (spawn_y),
        .spawn_valid(spawn_valid),
        .rb         (rb),
        .terr       (terr),
        .r          (r),
        .g          (g),
        .b          (b),
        .hsyncb     (hsyncb),
        .vsyncb     (vsyncb)
    );

    // DUT scan counters (reference for the 3-cycle output pipeline)
    wire [9:0]  xcnt = u_dut.xcnt;
    wire [9:0]  ycnt = u_dut.ycnt;

    // synchronous terrain read model (altsyncram: address sampled at the
    // clock edge, data valid in the following cycle)
    reg  [2:0]  terr_q;
    always @(posedge clk) terr_q <= tmap[rb];
    wire [2:0]  terr = terr_q;

    // ------------------------------------------------------------------
    initial clk = 1'b0;
    always #20 clk = ~clk;

    integer checks;
    integer errors;
    integer tb_pass;

    task CHECK;
        input cond;
        input [8*110-1:0] msg;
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
            state       = 3'd1;      // PLAY: no MENU title, snake hidden (len=0)
            edit_mode   = 1'b0;
            cx          = 4'd0;
            cy          = 4'd0;
            snake_flat  = 128'd0;
            len         = 5'd0;
            spawn_x     = 4'd0;
            spawn_y     = 4'd0;
            spawn_valid = 1'b0;
            rst         = 1'b1;
            repeat (3) @(posedge clk);
            #1;
            rst = 1'b0;
            @(negedge clk);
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

    // wait until the DUT is about to render pixel (x,y), then sample
    // the registered outputs that correspond to that pixel
    task check_px;
        input integer x, y;
        input er, eg, eb;
        input [8*60-1:0] msg;
        integer grd;
        begin
            grd = 0;
            while (!(xcnt == x && ycnt == y)) begin
                @(posedge clk);
                grd = grd + 1;
                if (grd > 600000) begin
                    $display("[FAIL] pixel wait timeout (%0d,%0d)", x, y);
                    errors = errors + 1;
                    $finish;
                end
            end
            // the registered outputs lag the counters by 3 clocks:
            // 2 more edges after the detection edge reach pixel (x,y)
            repeat (2) @(posedge clk);
            #1;
            CHECK(r === er && g === eg && b === eb, msg);
            if (r !== er || g !== eg || b !== eb)
                $display("       got r=%b g=%b b=%b, expected r=%b g=%b b=%b",
                         r, g, b, er, eg, eb);
        end
    endtask

    // ==================================================================
    // main sequence
    // ==================================================================
    integer k;
    integer px, py;
    integer hs_err, vs_err, rgb_err, cnt_err, run_err, per_err;
    integer hs_low, vs_low;
    integer hs_falls, vs_falls;
    integer hs_last, vs_last;
    reg     hs_d, vs_d;
    integer ox, oy;

    initial begin
        checks  = 0;
        errors  = 0;
        tb_pass = 0;

        // all terrain cells = air by default
        for (k = 0; k < 256; k = k + 1) tmap[k] = 3'd0;

        $display("=== tb_vga_ctrl start ===");

        // ------------------------------------------------------------------
        // (a)(b)(c) one full frame at 25 MHz: timing + rgb + wrap
        // ------------------------------------------------------------------
        do_reset();

        px = 0; py = 0;
        hs_err = 0; vs_err = 0; rgb_err = 0; cnt_err = 0;
        run_err = 0; per_err = 0;
        hs_low = 0; vs_low = 0;
        hs_falls = 0; vs_falls = 0;
        hs_last = -1; vs_last = -1;
        hs_d = 1'b1; vs_d = 1'b1;

        for (k = 0; k < 420000; k = k + 1) begin
            @(posedge clk);
            #1;

            // registered outputs lag the counters by 3 clocks (pipeline);
            // at this point px,py are the counters of the current edge, so
            // the outputs belong to pixel (px-2, py-(px<2)).
            if (px < 2) begin
                ox = px + 798;
                oy = (py == 0) ? 524 : py - 1;
            end else begin
                ox = px - 2;
                oy = py;
            end
            if (k > 2) begin
                if (hsyncb !== !(ox >= 656 && ox < 752))  hs_err = hs_err + 1;
                if (vsyncb !== !(oy >= 491 && oy < 493))  vs_err = vs_err + 1;
            end

            // hsync low run must be exactly 96 pixels
            if (hsyncb === 1'b0) begin
                hs_low = hs_low + 1;
            end else begin
                if (hs_low != 0 && hs_low != 96) run_err = run_err + 1;
                hs_low = 0;
            end
            if (hs_d === 1'b1 && hsyncb === 1'b0) begin
                hs_falls = hs_falls + 1;
                if (hs_last >= 0 && (k - hs_last) != 800) per_err = per_err + 1;
                hs_last = k;
            end
            hs_d = hsyncb;

            // vsync low run must be exactly 2 lines (1600 pixels)
            if (vsyncb === 1'b0) begin
                vs_low = vs_low + 1;
            end else begin
                if (vs_low != 0 && vs_low != 1600) run_err = run_err + 1;
                vs_low = 0;
            end
            if (vs_d === 1'b1 && vsyncb === 1'b0) begin
                vs_falls = vs_falls + 1;
                if (vs_last >= 0 && (k - vs_last) != 420000) per_err = per_err + 1;
                vs_last = k;
            end
            vs_d = vsyncb;

            // rgb: sky in the visible area, black in blanking
            if (k > 2) begin
                if (ox < 640 && oy < 480) begin
                    if (r !== 1'b0 || g !== 1'b1 || b !== 1'b1) rgb_err = rgb_err + 1;
                end else begin
                    if (r !== 1'b0 || g !== 1'b0 || b !== 1'b0) rgb_err = rgb_err + 1;
                end
            end

            // advance the reference pixel
            if (px == 799) begin
                px = 0;
                py = (py == 524) ? 0 : py + 1;
            end else begin
                px = px + 1;
            end

            // counters wrap exactly at 800 / 525
            if (xcnt !== px || ycnt !== py) cnt_err = cnt_err + 1;
        end

        CHECK(hs_err == 0, "a hsyncb low in 656..751 of every line");
        CHECK(vs_err == 0, "a vsyncb low in 491..492 of every frame");
        CHECK(run_err == 0, "a hsyncb low run 96, vsyncb low run 2");
        CHECK(per_err == 0, "a hsync period 800, vsync period 420000");
        CHECK(hs_falls == 525, "a 525 hsync pulses per frame");
        CHECK(vs_falls == 1, "a one vsync pulse per frame");
        CHECK(rgb_err == 0, "b rgb=sky in active area, 0 in blanking (whole frame)");
        CHECK(cnt_err == 0, "c xcnt wraps at 800, ycnt wraps at 525");
        CHECK(xcnt === 10'd0 && ycnt === 10'd0, "c frame ends at (0,0)");

        // ------------------------------------------------------------------
        // (d) snake: head at cell (0,0), body/tail at cell (1,0).
        //     head -> body is to the +x side, so the head faces -x:
        //     head r180 (variant 6), tail r180 (variant 22).
        //     cell (0,0) origin (95,15); cell (1,0) origin (125,15).
        // ------------------------------------------------------------------
        state      = 3'd1;          // PLAY -> snake visible
        len        = 5'd2;
        snake_flat = 128'd0;
        snake_flat[7:0]  = 8'h00;   // head at cell (0,0)
        snake_flat[15:8] = 8'h01;   // tail at cell (1,0)
        wait_cycles(2);

        check_px(125, 15, 1'b0, 1'b1, 1'b1, "d tail r2 transparent corner is sky");
        check_px( 96, 18, 1'b0, 1'b0, 1'b0, "d head r2 black edge is black");
        check_px(125, 19, 1'b0, 1'b1, 1'b0, "d tail r2 green is green");
        check_px(115, 20, 1'b0, 1'b1, 1'b0, "d head r2 green is green");
        check_px( 99, 31, 1'b1, 1'b1, 1'b1, "d head r2 eye is white");

        // ------------------------------------------------------------------
        // (d2) bend: head (2,0), body (1,0), tail (1,1).
        //      body: d_prev=E (to head), d_next=S (to tail) -> bendA r0 (12).
        //      head: faces +x -> head r0 (4); tail: opens +x -> r0? prev is
        //      (1,0) which is north of (1,1): dir(cur->prev)=N=3 -> tail r3.
        // ------------------------------------------------------------------
        len = 5'd3;
        snake_flat = 128'd0;
        snake_flat[7:0]   = 8'h02;  // head (2,0)
        snake_flat[15:8]  = 8'h01;  // body (1,0)
        snake_flat[23:16] = 8'h11;  // tail (1,1)
        wait_cycles(2);

        check_px(125, 15, 1'b0, 1'b1, 1'b1, "d2 bend transparent corner is sky");
        check_px(134, 17, 1'b0, 1'b0, 1'b0, "d2 bend r0 black edge is black");
        check_px(134, 18, 1'b0, 1'b1, 1'b0, "d2 bend r0 green is green");
        check_px(156, 18, 1'b0, 1'b1, 1'b0, "d2 head r0 green is green");
        check_px(169, 19, 1'b1, 1'b1, 1'b1, "d2 head r0 eye is white");

        // len=0 -> no snake at all
        len = 5'd0;
        wait_cycles(2);
        check_px(115, 20, 1'b0, 1'b1, 1'b1, "d len=0: no snake, sky");
        check_px( 95, 15, 1'b0, 1'b1, 1'b1, "d air cell is sky");

        // ------------------------------------------------------------------
        // (e) editor spawn preview: head (5,5), body (4,5),(3,5)
        //     cell (5,5) origin (245,165); (4,5) (215,165); (3,5) (185,165)
        // ------------------------------------------------------------------
        state       = 3'd3;         // EDIT
        edit_mode   = 1'b1;
        spawn_valid = 1'b1;
        spawn_x     = 4'd5;
        spawn_y     = 4'd5;
        cx          = 4'd0;
        cy          = 4'd0;
        wait_cycles(2);

        check_px(245, 165, 1'b0, 1'b1, 1'b1, "e spawn head r0 transparent corner is sky");
        check_px(186, 168, 1'b0, 1'b1, 1'b0, "e spawn body (3,5) is green");
        check_px(216, 168, 1'b0, 1'b1, 1'b0, "e spawn body (4,5) is green");
        check_px(246, 168, 1'b0, 1'b1, 1'b0, "e spawn head r0 green is green");
        check_px(259, 169, 1'b1, 1'b1, 1'b1, "e spawn head r0 eye is white");

        // spawn_valid low: the same head cell must show plain background
        spawn_valid = 1'b0;
        wait_cycles(2);
        check_px(246, 168, 1'b0, 1'b1, 1'b1, "e spawn_valid=0: no green");

        // ------------------------------------------------------------------
        // (f) terrain sprites, editor off:
        //     cell (8,5)  index {5,8}=0x58  dirt  -> floor
        //     cell (9,5)  0x59  stone
        //     cell (10,5) 0x5A  apple
        //     cell (11,5) 0x5B  hole
        //     cell (12,5) 0x5C  air
        // ------------------------------------------------------------------
        state       = 3'd1;         // PLAY, not MENU (no title)
        edit_mode   = 1'b0;
        tmap[8'h58] = 3'd1;         // dirt
        tmap[8'h59] = 3'd4;         // stone
        tmap[8'h5A] = 3'd3;         // apple
        tmap[8'h5B] = 3'd2;         // exit -> hole
        wait_cycles(2);

        check_px(365, 165, 1'b0, 1'b1, 1'b1, "f stone transparent corner is sky");
        check_px(336, 166, 1'b1, 1'b1, 1'b0, "f floor yellow (brick)");
        check_px(337, 166, 1'b1, 1'b1, 1'b0, "f floor yellow (brick 2)");
        check_px(438, 166, 1'b0, 1'b0, 1'b0, "f hole black disc");
        check_px(456, 166, 1'b0, 1'b1, 1'b1, "f air cell is sky");
        check_px(379, 167, 1'b0, 1'b0, 1'b0, "f stone black outline");
        check_px(379, 168, 1'b1, 1'b1, 1'b1, "f stone white face");
        check_px(438, 168, 1'b1, 1'b1, 1'b1, "f hole white ring");
        check_px(406, 170, 1'b1, 1'b0, 1'b0, "f apple red body");
        check_px(414, 170, 1'b0, 1'b1, 1'b0, "f apple green leaf");
        check_px(404, 175, 1'b1, 1'b1, 1'b1, "f apple white highlight");

        // ------------------------------------------------------------------
        // (g) MENU cover: cyan + apple ring + bottom-left snake (8 cells) +
        //     8x title "苹果蛇" (x 64..575, y 176..303)
        // ------------------------------------------------------------------
        state     = 3'd0;
        edit_mode = 1'b0;
        wait_cycles(2);
        check_px( 68, 180, 1'b0, 1'b1, 1'b1, "g menu cover left margin is sky");
        check_px(100, 180, 1'b1, 1'b1, 1'b1, "g menu title 苹果蛇 is white");
        // apple ring (top-left apple sprite at (0,0))
        check_px( 15,  15, 1'b1, 1'b0, 1'b0, "g cover apple ring center is red");
        check_px( 10,  12, 1'b1, 1'b1, 1'b1, "g cover apple highlight is white");
        check_px( 15,   5, 1'b0, 1'b0, 1'b0, "g cover apple stem is black");
        // bottom-left snake: cells 0..7 at y=405, x=95+30*i
        // tail r0 at cell 0 (95..124), body r0, head r0 at cell 7 (305..334)
        check_px(105, 420, 1'b0, 1'b1, 1'b0, "g cover snake tail center is green");
        check_px(135, 420, 1'b0, 1'b1, 1'b0, "g cover snake body center is green");
        check_px(315, 420, 1'b0, 1'b1, 1'b0, "g cover snake head center is green");
        check_px(320, 413, 1'b1, 1'b1, 1'b1, "g cover snake head eye is white");

        $display("=== tb_vga_ctrl done: %0d checks, %0d errors ===",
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
        repeat (1200000) @(posedge clk);
        $display("RESULT: FAIL (timeout)");
        $finish;
    end

endmodule
