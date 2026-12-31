// ============================================================================
// tb_editor_ctrl.v -- self-checking testbench for rtl/editor_ctrl.v
//
// Target : ModelSim-Altera / Quartus 9.0 (Verilog-2001, no SystemVerilog)
// Clock  : 25 MHz, period 40 ns.  rst is synchronous and active high.
// Keys   : one-cycle pulses, driven from a 10-bit mask at the negedge.
//
// The TB models the external terrain RAM (256 x 3 bit) and the custom level
// RAM (256 x 3 bit) so that the editor can read back what it writes.  The
// monitor samples the DUT outputs at the posedge *before* the DUT non-blocking
// updates, which is exactly the cycle in which the RAM sees we=1.
//
// Known RTL deviations asserted by this TB (see CHECKLIST_ui.md):
//   [RTL-1] a head placement with cx<2 is rejected for spawn but still emits
//           ed_we=1 / ed_wdata=0 (the task spec says "no write").
//   [RTL-2] a failed validation (F4 on an illegal map) still issues all 225
//           c_we writes, so the saved custom level is overwritten although the
//           old header is kept.  The spec says "fail_pulse=1, no c_we".
// Those two checks are labelled [RTL] in the messages: they assert what the
// current RTL really does.  The header/status of the failed save is checked
// separately (fail_pulse=1, no c_hdr_we, ok_pulse=0).
// ============================================================================
`timescale 1ns/1ps

module tb_editor_ctrl;

    // ------------------------------------------------------------------
    // clock
    // ------------------------------------------------------------------
    reg clk;
    initial clk = 1'b0;
    always #20 clk = ~clk;                       // 25 MHz

    // ------------------------------------------------------------------
    // DUT pins
    // ------------------------------------------------------------------
    reg         rst;
    reg         edit_mode;
    reg  [9:0]  kp;                              // key press mask (1 cycle)
    wire        kf1, kf2, kf3, kf4, kf7, kf8, kf9, kf10;

    assign kf1  = kp[0];
    assign kf2  = kp[1];
    assign kf3  = kp[2];
    assign kf4  = kp[3];
    assign kf7  = kp[6];
    assign kf8  = kp[7];
    assign kf9  = kp[8];
    assign kf10 = kp[9];

    wire [3:0]  cx, cy;
    wire [2:0]  tool;
    wire [7:0]  ed_raddr;
    wire        ed_we;
    wire [7:0]  ed_waddr;
    wire [2:0]  ed_wdata;
    wire        c_we;
    wire [7:0]  c_waddr;
    wire [2:0]  c_wdata;
    wire        c_hdr_we;
    wire [2:0]  hdr_len;
    wire [3:0]  hdr_hx, hdr_hy;
    wire [39:0] hdr_off;
    wire        spawn_valid;
    wire [3:0]  spawn_x, spawn_y;
    wire        ok_pulse, fail_pulse;

    wire [2:0]  rd_data;                         // terrain read data to DUT

    // local key masks
    localparam [9:0] K1  = 10'h001, K2  = 10'h002, K3  = 10'h004,
                     K4  = 10'h008, K7  = 10'h040, K8  = 10'h080,
                     K9  = 10'h100, K10 = 10'h200;

    // ------------------------------------------------------------------
    // DUT
    // ------------------------------------------------------------------
    editor_ctrl u_dut (
        .clk        (clk),
        .rst        (rst),
        .edit_mode  (edit_mode),
        .kf1        (kf1),
        .kf2        (kf2),
        .kf3        (kf3),
        .kf4        (kf4),
        .kf7        (kf7),
        .kf8        (kf8),
        .kf9        (kf9),
        .kf10       (kf10),
        .rd_data    (rd_data),
        .cx         (cx),
        .cy         (cy),
        .tool       (tool),
        .ed_raddr   (ed_raddr),
        .ed_we      (ed_we),
        .ed_waddr   (ed_waddr),
        .ed_wdata   (ed_wdata),
        .c_we       (c_we),
        .c_waddr    (c_waddr),
        .c_wdata    (c_wdata),
        .c_hdr_we   (c_hdr_we),
        .hdr_len    (hdr_len),
        .hdr_hx     (hdr_hx),
        .hdr_hy     (hdr_hy),
        .hdr_off    (hdr_off),
        .spawn_valid(spawn_valid),
        .spawn_x    (spawn_x),
        .spawn_y    (spawn_y),
        .ok_pulse   (ok_pulse),
        .fail_pulse (fail_pulse)
    );

    // ------------------------------------------------------------------
    // memory models
    // ------------------------------------------------------------------
    reg [2:0] terr_mem [0:255];
    reg [2:0] cram_mem [0:255];

    // the DUT sees a synchronous terrain read port (altsyncram: address
    // sampled at the clock edge, data one clock later)
    reg [2:0] ed_rd_q;
    always @(posedge clk) ed_rd_q <= terr_mem[ed_raddr];
    assign rd_data = ed_rd_q;

    integer i;
    initial begin
        for (i = 0; i < 256; i = i + 1) begin
            terr_mem[i] = 3'd0;
            cram_mem[i] = 3'd0;
        end
    end

    // ------------------------------------------------------------------
    // monitors / scoreboards
    // ------------------------------------------------------------------
    integer edwe_cnt;          // number of ed_we pulses (all cases)
    integer cwe_cnt;           // number of c_we pulses
    integer chdr_cnt;          // number of c_hdr_we pulses
    integer ok_cnt, fail_cnt;  // pulses seen

    reg [7:0] last_waddr;
    reg [2:0] last_wdata;

    integer clr_exp;           // expected clear address while >=0
    integer clr_seq_err;
    integer cw_exp;            // expected custom write address while >=0
    integer cw_seq_err;

    reg [2:0]  cap_hdr_len;
    reg [3:0]  cap_hdr_hx, cap_hdr_hy;
    reg [39:0] cap_hdr_off;

    always @(posedge clk) begin
        if (ed_we === 1'b1) begin
            terr_mem[ed_waddr] <= ed_wdata;
            edwe_cnt = edwe_cnt + 1;
            last_waddr = ed_waddr;
            last_wdata = ed_wdata;
            if (clr_exp >= 0) begin
                if (ed_waddr !== clr_exp[7:0])
                    clr_seq_err = clr_seq_err + 1;
                clr_exp = clr_exp + 1;
                if (clr_exp == 225)
                    clr_exp = -1;
            end
        end
        if (c_we === 1'b1) begin
            cram_mem[c_waddr] <= c_wdata;
            cwe_cnt = cwe_cnt + 1;
            if (cw_exp >= 0) begin
                if (c_waddr !== cw_exp[7:0])
                    cw_seq_err = cw_seq_err + 1;
                cw_exp = cw_exp + 1;
                if (cw_exp == 225)
                    cw_exp = -1;
            end
        end
        if (c_hdr_we === 1'b1) begin
            chdr_cnt = chdr_cnt + 1;
            cap_hdr_len = hdr_len;
            cap_hdr_hx  = hdr_hx;
            cap_hdr_hy  = hdr_hy;
            cap_hdr_off = hdr_off;
        end
        if (ok_pulse === 1'b1)
            ok_cnt = ok_cnt + 1;
        if (fail_pulse === 1'b1)
            fail_cnt = fail_cnt + 1;
    end

    // ------------------------------------------------------------------
    // scoreboard helpers
    // ------------------------------------------------------------------
    integer checks;
    integer errors;
    reg     tb_pass;

    task CHECK;
        input cond;
        input [8*100-1:0] msg;
        begin
            checks = checks + 1;
            if (!cond) begin
                errors = errors + 1;
                $display("[FAIL] %0t ns : %0s", $time, msg);
            end
        end
    endtask

    task press;
        input [9:0] mask;
        begin
            @(negedge clk);
            kp = kp | mask;
            @(posedge clk);
            #1;
            kp = kp & ~mask;
        end
    endtask

    task wait_cycles;
        input integer n;
        integer w;
        begin
            for (w = 0; w < n; w = w + 1) begin
                @(posedge clk);
                #1;
            end
        end
    endtask

    task do_reset;
        begin
            @(negedge clk);
            rst       = 1'b1;
            edit_mode = 1'b0;
            kp        = 10'd0;
            repeat (3) @(posedge clk);
            @(negedge clk);
            rst = 1'b0;
            @(negedge clk);          // first post-reset pixel of the FSM
        end
    endtask

    function [2:0] tget;
        input [7:0] a;
        begin
            tget = terr_mem[a];
        end
    endfunction

    // ------------------------------------------------------------------
    // main sequence
    // ------------------------------------------------------------------
    integer j;
    integer zero_err;
    integer cram_err;

    initial begin
        checks  = 0;
        errors  = 0;
        tb_pass = 1'b0;

        rst       = 1'b1;
        edit_mode = 1'b0;
        kp        = 10'd0;

        edwe_cnt    = 0;
        cwe_cnt     = 0;
        chdr_cnt    = 0;
        ok_cnt      = 0;
        fail_cnt    = 0;
        last_waddr  = 8'd0;
        last_wdata  = 3'd0;
        clr_exp     = -1;
        cw_exp      = -1;
        clr_seq_err = 0;
        cw_seq_err  = 0;
        cap_hdr_len = 3'd0;
        cap_hdr_hx  = 4'd0;
        cap_hdr_hy  = 4'd0;
        cap_hdr_off = 40'd0;

        do_reset;

        // ---------------- c0 : reset defaults -------------------------
        CHECK(cx === 4'd0,       "c0: cx=0 after reset");
        CHECK(cy === 4'd0,       "c0: cy=0 after reset");
        CHECK(tool === 3'd0,     "c0: tool=0 after reset");
        CHECK(ed_we === 1'b0,    "c0: ed_we=0 after reset");
        CHECK(c_we === 1'b0,     "c0: c_we=0 after reset");
        CHECK(c_hdr_we === 1'b0, "c0: c_hdr_we=0 after reset");
        CHECK(spawn_valid === 1'b0, "c0: spawn_valid=0 after reset");
        CHECK(hdr_len === 3'd3,  "c0: hdr_len=3 after reset");
        CHECK(hdr_off === 40'd0, "c0: hdr_off=0 after reset");
        CHECK(ed_raddr === 8'd0, "c0: ed_raddr=0 after reset");
        CHECK(ok_pulse === 1'b0 && fail_pulse === 1'b0,
              "c0: no result pulse after reset");

        // ---------------- c1 : edit_mode=0 disables the editor --------
        edit_mode   = 1'b0;
        edwe_cnt    = 0;
        cwe_cnt     = 0;
        ok_cnt      = 0;
        fail_cnt    = 0;

        press(K1);  wait_cycles(2);
        press(K2);  wait_cycles(2);
        press(K3);  wait_cycles(2);
        press(K4);  wait_cycles(2);
        press(K7);  wait_cycles(2);
        press(K8);  wait_cycles(2);
        press(K9);  wait_cycles(2);
        press(K10); wait_cycles(2);
        wait_cycles(10);

        CHECK(edwe_cnt === 0, "c1: no ed_we while edit_mode=0");
        CHECK(cwe_cnt === 0,  "c1: no c_we while edit_mode=0");
        CHECK(ok_cnt === 0 && fail_cnt === 0,
              "c1: no ok/fail while edit_mode=0");
        CHECK(cx === 4'd0 && cy === 4'd0,
              "c1: cursor frozen while edit_mode=0");
        CHECK(tool === 3'd0, "c1: tool frozen while edit_mode=0");
        CHECK(spawn_valid === 1'b0, "c1: spawn_valid stays 0");

        // ---------------- c2 : cursor move and clamping ---------------
        edit_mode = 1'b1;
        wait_cycles(3);
        CHECK(cx === 4'd0 && cy === 4'd0, "c2: cursor starts at 0,0");

        // kf7 up, already at row 0 -> stays 0
        press(K7); wait_cycles(2);
        CHECK(cy === 4'd0, "c2: kf7 clamps at cy=0");
        // kf9 left, already at column 0 -> stays 0
        press(K9); wait_cycles(2);
        CHECK(cx === 4'd0, "c2: kf9 clamps at cx=0");

        // kf8 down 14 times -> cy=14, one more -> stays 14
        for (j = 0; j < 14; j = j + 1) begin
            press(K8); wait_cycles(2);
        end
        CHECK(cy === 4'd14, "c2: kf8 reaches cy=14");
        press(K8); wait_cycles(2);
        CHECK(cy === 4'd14, "c2: kf8 clamps at cy=14");
        CHECK(ed_raddr === 8'hE0, "c2: ed_raddr follows cy=14");

        // back to cy=0
        for (j = 0; j < 14; j = j + 1) begin
            press(K7); wait_cycles(2);
        end
        CHECK(cy === 4'd0, "c2: kf7 returns to cy=0");
        press(K7); wait_cycles(2);
        CHECK(cy === 4'd0, "c2: kf7 clamps at cy=0 again");

        // kf10 right 14 times -> cx=14, one more -> stays 14
        for (j = 0; j < 14; j = j + 1) begin
            press(K10); wait_cycles(2);
        end
        CHECK(cx === 4'd14, "c2: kf10 reaches cx=14");
        press(K10); wait_cycles(2);
        CHECK(cx === 4'd14, "c2: kf10 clamps at cx=14");

        // back to cx=0
        for (j = 0; j < 14; j = j + 1) begin
            press(K9); wait_cycles(2);
        end
        CHECK(cx === 4'd0, "c2: kf9 returns to cx=0");
        press(K9); wait_cycles(2);
        CHECK(cx === 4'd0, "c2: kf9 clamps at cx=0");
        CHECK(ed_raddr === 8'h00, "c2: ed_raddr follows cx=0");

        // ---------------- c3 : tool cycles 0..5 -> 0 ------------------
        for (j = 0; j < 6; j = j + 1) begin
            press(K2); wait_cycles(2);
            case (j)
                0: CHECK(tool === 3'd1, "c3: tool 0->1");
                1: CHECK(tool === 3'd2, "c3: tool 1->2");
                2: CHECK(tool === 3'd3, "c3: tool 2->3");
                3: CHECK(tool === 3'd4, "c3: tool 3->4");
                4: CHECK(tool === 3'd5, "c3: tool 4->5");
                default: CHECK(tool === 3'd0, "c3: tool 5->0");
            endcase
        end

        // ---------------- c4 : place dirt/stone/apple/exit at (3,4) ----
        repeat (3) begin press(K10); wait_cycles(2); end
        repeat (4) begin press(K8);  wait_cycles(2); end
        CHECK(cx === 4'd3 && cy === 4'd4, "c4: cursor at (3,4)");

        // tool 1 (dirt) -> cell 1
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd1, "c4: tool=dirt");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,       "c4: dirt = one write pulse");
        CHECK(last_waddr === 8'h43, "c4: dirt address {cy,cx}=0x43");
        CHECK(last_wdata === 3'd1,  "c4: dirt data = 1");
        CHECK(tget(8'h43) === 3'd1, "c4: dirt stored in terrain RAM");

        // tool 2 (stone) -> cell 4
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd2, "c4: tool=stone");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,       "c4: stone = one write pulse");
        CHECK(last_waddr === 8'h43, "c4: stone address 0x43");
        CHECK(last_wdata === 3'd4,  "c4: stone data = 4");
        CHECK(tget(8'h43) === 3'd4, "c4: stone stored");

        // tool 3 (apple) -> cell 3
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd3, "c4: tool=apple");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,       "c4: apple = one write pulse");
        CHECK(last_waddr === 8'h43, "c4: apple address 0x43");
        CHECK(last_wdata === 3'd3,  "c4: apple data = 3");
        CHECK(tget(8'h43) === 3'd3, "c4: apple stored");

        // tool 4 (exit) -> cell 2
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd4, "c4: tool=exit");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,       "c4: exit = one write pulse");
        CHECK(last_waddr === 8'h43, "c4: exit address 0x43");
        CHECK(last_wdata === 3'd2,  "c4: exit data = 2");
        CHECK(tget(8'h43) === 3'd2, "c4: exit stored");

        // ---------------- c5 : spawn head at (5,6) --------------------
        press(K10); wait_cycles(2);
        press(K10); wait_cycles(2);
        press(K8);  wait_cycles(2);
        press(K8);  wait_cycles(2);
        CHECK(cx === 4'd5 && cy === 4'd6, "c5: cursor at (5,6)");

        press(K2); wait_cycles(2);                   // tool 4 -> 5
        CHECK(tool === 3'd5, "c5: tool=head");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,       "c5: head writes terrain once");
        CHECK(last_waddr === 8'h65, "c5: head address {6,5}=0x65");
        CHECK(last_wdata === 3'd0,  "c5: head stores air (0)");
        CHECK(tget(8'h65) === 3'd0, "c5: head cell is air");
        CHECK(spawn_valid === 1'b1, "c5: spawn_valid set by head");
        CHECK(spawn_x === 4'd5,     "c5: spawn_x=5");
        CHECK(spawn_y === 4'd6,     "c5: spawn_y=6");

        // overwrite the same cell with tool 0: spawn must clear
        press(K2); wait_cycles(2);                   // tool 5 -> 0
        CHECK(tool === 3'd0, "c5: tool=erase");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(edwe_cnt === 1,      "c5: erase writes terrain once");
        CHECK(last_wdata === 3'd0, "c5: erase writes 0");
        CHECK(spawn_valid === 1'b0,
              "c5: spawn_valid cleared by write at head cell");

        // head again
        for (j = 0; j < 5; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd5, "c5: tool back to head");
        press(K1); wait_cycles(3);
        CHECK(spawn_valid === 1'b1 && spawn_x === 4'd5 && spawn_y === 4'd6,
              "c5: head placed again at (5,6)");

        // other-cell write must not clear the spawn
        press(K10); wait_cycles(2);                  // (6,6)
        press(K10); wait_cycles(2);                  // (7,6)
        press(K2);  wait_cycles(2);                  // 5 -> 0
        press(K2);  wait_cycles(2);                  // 0 -> 1
        CHECK(tool === 3'd1, "c5: tool=dirt at (7,6)");
        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        CHECK(last_waddr === 8'h67, "c5: dirt address 0x67");
        CHECK(last_wdata === 3'd1,  "c5: dirt data 1");
        CHECK(spawn_valid === 1'b1,
              "c5: spawn survives other-cell edit");

        // ---------------- c6 : head at cx<2 is rejected for spawn -----
        for (j = 0; j < 6; j = j + 1) begin
            press(K9); wait_cycles(2);
        end
        CHECK(cx === 4'd1 && cy === 4'd6, "c6: cursor at (1,6)");
        for (j = 0; j < 4; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd5, "c6: tool=head at cx=1");

        edwe_cnt = 0;
        press(K1); wait_cycles(3);
        // [RTL-1 fixed] rejected head writes nothing at all
        CHECK(edwe_cnt === 0, "c6: rejected head emits no ed_we");
        CHECK(spawn_valid === 1'b1,
              "c6: existing spawn_valid must not change");
        CHECK(spawn_x === 4'd5 && spawn_y === 4'd6,
              "c6: existing spawn coords must not change");

        // ---------------- c7 : F3 single/double -----------------------
        // non-zero cells exist: 0x43=exit, 0x67=dirt
        CHECK(tget(8'h43) === 3'd2, "c7: exit still at 0x43");
        CHECK(tget(8'h67) === 3'd1, "c7: dirt still at 0x67");

        edwe_cnt = 0;
        press(K3); wait_cycles(100);                 // single F3
        CHECK(edwe_cnt === 0, "c7: single F3 arms only, no write");
        CHECK(tget(8'h67) === 3'd1, "c7: terrain intact after single F3");
        CHECK(tget(8'h43) === 3'd2, "c7: exit intact after single F3");
        CHECK(spawn_valid === 1'b1,
              "c7: single F3 does not clear spawn");

        // second F3 within 2 s -> clear sequence
        edwe_cnt    = 0;
        clr_seq_err = 0;
        clr_exp     = 0;
        press(K3); wait_cycles(420);
        CHECK(clr_exp === -1,
              "c7: clear wrote all 225 cells (0..224)");
        CHECK(clr_seq_err === 0, "c7: clear address order 0..224");
        CHECK(edwe_cnt === 225,  "c7: exactly 225 ed_we pulses");
        CHECK(spawn_valid === 1'b0, "c7: clear resets spawn_valid");

        zero_err = 0;
        for (j = 0; j < 225; j = j + 1)
            if (terr_mem[j] !== 3'd0)
                zero_err = zero_err + 1;
        CHECK(zero_err === 0, "c7: all 225 terrain cells cleared");

        // ---------------- c8 : valid map, then F4 save ----------------
        // exit at (1,1), apple at (2,1), head at (5,6), body (4,6),(3,6) air
        for (j = 0; j < 5; j = j + 1) begin
            press(K7); wait_cycles(2);
        end
        CHECK(cx === 4'd1 && cy === 4'd1, "c8: cursor at (1,1)");

        // tool 5 -> 4 (exit): 5 presses
        for (j = 0; j < 5; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd4, "c8: tool=exit");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h11) === 3'd2, "c8: exit placed at (1,1)");

        // (2,1) apple
        press(K10); wait_cycles(2);
        for (j = 0; j < 5; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(cx === 4'd2 && cy === 4'd1, "c8: cursor at (2,1)");
        CHECK(tool === 3'd3, "c8: tool=apple");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h21) === 3'd3, "c8: apple placed at (2,1)");

        // (5,6) head
        repeat (3) begin press(K10); wait_cycles(2); end
        repeat (5) begin press(K8);  wait_cycles(2); end
        CHECK(cx === 4'd5 && cy === 4'd6, "c8: cursor at (5,6)");
        for (j = 0; j < 2; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd5, "c8: tool=head");
        press(K1); wait_cycles(3);
        CHECK(spawn_valid === 1'b1 && spawn_x === 4'd5 && spawn_y === 4'd6,
              "c8: head placed at (5,6)");
        CHECK(tget(8'h64) === 3'd0 && tget(8'h63) === 3'd0,
              "c8: body cells (4,6),(3,6) are air");

        // F4: validate + save
        cwe_cnt     = 0;
        chdr_cnt    = 0;
        ok_cnt      = 0;
        fail_cnt    = 0;
        cw_exp      = 0;
        cw_seq_err  = 0;
        press(K4); wait_cycles(700);

        CHECK(ok_cnt === 1,    "c8: exactly one ok_pulse");
        CHECK(fail_cnt === 0,  "c8: no fail_pulse on valid map");
        CHECK(cwe_cnt === 225, "c8: 225 custom_ram writes");
        CHECK(chdr_cnt === 1,  "c8: exactly one header write");
        CHECK(cw_exp === -1,   "c8: custom write addresses 0..224");
        CHECK(cw_seq_err === 0, "c8: custom write address order");
        CHECK(cap_hdr_len === 3'd3, "c8: captured hdr_len=3");
        CHECK(cap_hdr_hx === 4'd5,  "c8: captured hdr_hx=5");
        CHECK(cap_hdr_hy === 4'd6,  "c8: captured hdr_hy=6");
        CHECK(cap_hdr_off === {8'd0, 8'd0, 8'd0, 8'h0E, 8'h0F},
              "c8: captured hdr_off=0x00_00_00_0E_0F");
        CHECK(hdr_len === 3'd3 && hdr_hx === 4'd5 && hdr_hy === 4'd6,
              "c8: header outputs after save");

        cram_err = 0;
        for (j = 0; j < 225; j = j + 1)
            if (cram_mem[j] !== terr_mem[j])
                cram_err = cram_err + 1;
        CHECK(cram_err === 0, "c8: custom_ram mirrors terrain 0..224");

        // ---------------- c9 : illegal maps must fail ----------------
        // Baseline is the valid map.  For each case: fail_pulse=1,
        // no header write, no ok_pulse.
        //
        // c9a: body cell (4,6) not air -> dirt
        press(K9); wait_cycles(2);                   // (4,6)
        for (j = 0; j < 2; j = j + 1) begin          // 5 -> 1
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd1, "c9a: tool=dirt");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h64) === 3'd1, "c9a: dirt on body cell 0x64");

        cwe_cnt = 0; chdr_cnt = 0; ok_cnt = 0; fail_cnt = 0;
        cw_exp = 0; cw_seq_err = 0;
        press(K4); wait_cycles(700);
        CHECK(fail_cnt === 1, "c9a: body cell -> fail_pulse");
        CHECK(ok_cnt === 0,   "c9a: body cell -> no ok_pulse");
        CHECK(chdr_cnt === 0, "c9a: no header write on fail");
        // [RTL-2 fixed] failed validation writes nothing to custom_ram
        CHECK(cwe_cnt === 0, "c9a: failed save writes nothing");
        CHECK(cram_mem[8'h64] === 3'd0,
              "c9a: saved custom cell 0x64 untouched");
        CHECK(cap_hdr_len === 3'd3 && cap_hdr_hx === 4'd5,
              "c9a: old header registers kept after fail");

        // remove the dirt again: tool 1 -> 0 (5 presses)
        for (j = 0; j < 5; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd0, "c9a: tool=erase");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h64) === 3'd0, "c9a: body cell cleaned");

        // c9b: no exit -> erase (1,1)
        for (j = 0; j < 3; j = j + 1) begin
            press(K9); wait_cycles(2);
        end
        for (j = 0; j < 5; j = j + 1) begin
            press(K7); wait_cycles(2);
        end
        CHECK(cx === 4'd1 && cy === 4'd1, "c9b: cursor at (1,1)");
        // tool 0 -> 4 (exit): 4 presses
        for (j = 0; j < 4; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd4, "c9b: tool=exit");

        press(K1); wait_cycles(3);
        CHECK(tget(8'h11) === 3'd2, "c9b: exit rewritten");
        // erase the exit with tool 0 (4 -> 5 -> 0)
        press(K2); wait_cycles(2);
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd0, "c9b: tool=erase");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h11) === 3'd0, "c9b: exit removed");

        cwe_cnt = 0; chdr_cnt = 0; ok_cnt = 0; fail_cnt = 0;
        cw_exp = 0; cw_seq_err = 0;
        press(K4); wait_cycles(700);
        CHECK(fail_cnt === 1 && ok_cnt === 0,
              "c9b: no exit -> fail");
        CHECK(chdr_cnt === 0, "c9b: no header write");
        CHECK(cwe_cnt === 0, "c9b: failed save writes nothing");

        // restore exit: tool 0 -> 4
        for (j = 0; j < 4; j = j + 1) begin
            press(K2); wait_cycles(2);
        end
        CHECK(tool === 3'd4, "c9b: tool=exit again");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h11) === 3'd2, "c9b: exit restored");

        // c9c: no apple -> erase (2,1)
        press(K10); wait_cycles(2);
        CHECK(cx === 4'd2 && cy === 4'd1, "c9c: cursor at (2,1)");
        // 4 -> 0 (2 presses)
        press(K2); wait_cycles(2);
        press(K2); wait_cycles(2);
        CHECK(tool === 3'd0, "c9c: tool=erase");
        press(K1); wait_cycles(3);
        CHECK(tget(8'h21) === 3'd0, "c9c: apple removed");

        cwe_cnt = 0; chdr_cnt = 0; ok_cnt = 0; fail_cnt = 0;
        cw_exp = 0; cw_seq_err = 0;
        press(K4); wait_cycles(700);
        CHECK(fail_cnt === 1 && ok_cnt === 0,
              "c9c: no apple -> fail");
        CHECK(chdr_cnt === 0, "c9c: no header write");
        CHECK(cwe_cnt === 0, "c9c: failed save writes nothing");

        // c9d: no head -> double F3 clear, then F4
        press(K3); wait_cycles(5);
        press(K3); wait_cycles(420);
        CHECK(spawn_valid === 1'b0, "c9d: clear removed the head");
        CHECK(tget(8'h11) === 3'd0, "c9d: clear removed the exit");

        cwe_cnt = 0; chdr_cnt = 0; ok_cnt = 0; fail_cnt = 0;
        cw_exp = 0; cw_seq_err = 0;
        press(K4); wait_cycles(700);
        CHECK(fail_cnt === 1 && ok_cnt === 0,
              "c9d: no head -> fail");
        CHECK(chdr_cnt === 0, "c9d: no header write");
        CHECK(cwe_cnt === 0, "c9d: failed save writes nothing");

        // ---------------- summary -------------------------------------
        $display("");
        $display("==============================================================");
        if (errors == 0) begin
            tb_pass = 1'b1;
            $display("RESULT: PASS   checks=%0d  errors=0", checks);
        end else begin
            tb_pass = 1'b0;
            $display("RESULT: FAIL   checks=%0d  errors=%0d", checks, errors);
        end
        $display("==============================================================");
        $finish;
    end

    // ------------------------------------------------------------------
    // watchdog
    // ------------------------------------------------------------------
    initial begin
        #5_000_000;                              // 5 ms of simulated time
        $display("[FAIL] tb_editor_ctrl : global timeout");
        $finish;
    end

endmodule
