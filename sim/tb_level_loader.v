// ============================================================================
// tb_level_loader.v -- self-checking ModelSim testbench for rtl/level_loader.v
// ----------------------------------------------------------------------------
// Verilog-2001 only (Quartus 9.0 / ModelSim-Altera 6.5x, no SystemVerilog).
// 25 MHz clock, hard watchdog, bounded polls.
//
// The DUT is rtl/level_loader.v alone.  The synchronous ROM and custom RAM
// are modelled behaviourally in this file (1-clock read latency, exactly
// like the altsyncram wrappers):
//   mrom[0:255] 64-bit words, rom_data <= mrom[rom_addr]
//   mca [0:255] 3-bit cells,  c_data  <= mca[c_raddr]
//
// level_loader sequence (rtl/level_loader.v):
//   L_IDLE: start -> busy=1, rom_addr={0,level,0}, c_raddr=0
//   per cell: L_W (address sampled) -> L_U (write cell, issue next address)
//   225 cells = 450 clocks, header L_HW -> L_HDR (2 clocks), L_DONE (1 clock)
//   -> busy high 453 clocks, 225 one-clock we pulses, done_pulse 1 clock.
//   waddr sequence: ((k/15)<<4) + (k%15), k = 0..224.
//
// Level slot map (quartus/mif/level_rom.mif): slots 1..7 hold built-in
// levels 1..7; slot 0 is reserved/zero.  game_fsm drives load_lvl = sw.
//
// CASES
//   c1  builtin level=1: 225 cells vs golden map, header 3/4/6/0xE0F
//   c2  builtin level=0 (reserved): 225 zero cells, zero header
//   c3  custom level: 225 cells from mca, padding x=15 never written,
//       header = c_hdr_* (len=2,hx=5,hy=7,off=0x12_3456_789A)
//   c4  accounting: 3 done pulses, each 1 clock, busy 453 each time
// ============================================================================
`timescale 1ns/1ps

module tb_level_loader;

    reg clk, rst;
    initial clk = 1'b0;
    always #20 clk = ~clk;

    reg         start;
    reg         src;
    reg  [2:0]  level;
    reg  [63:0] rom_data;
    reg  [2:0]  c_data;
    reg  [2:0]  c_hdr_len;
    reg  [3:0]  c_hdr_hx, c_hdr_hy;
    reg  [39:0] c_hdr_off;
    wire [7:0]  rom_addr, c_raddr;
    wire        busy, we, done_pulse;
    wire [7:0]  waddr;
    wire [2:0]  wdata, hdr_len;
    wire [3:0]  hdr_hx, hdr_hy;
    wire [39:0] hdr_off;

    level_loader dut(
        .clk        (clk),
        .rst        (rst),
        .start      (start),
        .src        (src),
        .level      (level),
        .rom_data   (rom_data),
        .c_data     (c_data),
        .c_hdr_len  (c_hdr_len),
        .c_hdr_hx   (c_hdr_hx),
        .c_hdr_hy   (c_hdr_hy),
        .c_hdr_off  (c_hdr_off),
        .rom_addr   (rom_addr),
        .c_raddr    (c_raddr),
        .busy       (busy),
        .we         (we),
        .waddr      (waddr),
        .wdata      (wdata),
        .hdr_len    (hdr_len),
        .hdr_hx     (hdr_hx),
        .hdr_hy     (hdr_hy),
        .hdr_off    (hdr_off),
        .done_pulse (done_pulse)
    );

    // ---------------- synchronous memory models -------------------------
    reg [63:0] mrom [0:255];
    reg [2:0]  mca  [0:255];
    reg [2:0]  gmap [0:255];      // expected terrain for the current load
    integer    i;

    always @(posedge clk) rom_data <= mrom[rom_addr];
    always @(posedge clk) c_data   <= mca[c_raddr];

    // ---------------- bookkeeping ---------------------------------------
    integer pass, fail;
    integer we_cnt, busy_cyc, done_cnt, done_seen;
    integer addr_err, data_err;
    reg     done_d;
    integer k;

    always @(posedge clk) begin
        if (we === 1'b1) begin
            if (waddr !== (((we_cnt / 15) << 4) + (we_cnt % 15)))
                addr_err = addr_err + 1;
            if (wdata !== gmap[waddr])
                data_err = data_err + 1;
            we_cnt = we_cnt + 1;
        end
        if (busy === 1'b1)
            busy_cyc = busy_cyc + 1;
        if (done_pulse === 1'b1) begin
            done_cnt  = done_cnt + 1;
            done_seen = 1;
            if (done_d === 1'b1)
                begin fail = fail + 1; $display("[FAIL] done_pulse >1 clock"); end
        end
        done_d = done_pulse;
    end

    task CHECK;
        input cond;
        input [8*80-1:0] msg;
        begin
            if (cond) begin
                pass = pass + 1;
                $display("[PASS] %0t %0s", $time, msg);
            end else begin
                fail = fail + 1;
                $display("[FAIL] %0t %0s", $time, msg);
            end
        end
    endtask

    // reset the per-load counters and start a load
    task load;
        input        s;
        input [2:0]  lv;
        begin
            @(negedge clk);
            we_cnt = 0; busy_cyc = 0; done_seen = 0;
            addr_err = 0; data_err = 0;
            src = s; level = lv; start = 1'b1;
            @(negedge clk);
            start = 1'b0;
            k = 0;
            while (done_seen == 0 && k < 2000) begin
                @(posedge clk);
                k = k + 1;
            end
            if (done_seen == 0) begin
                fail = fail + 1;
                $display("[FAIL] load timeout (%0d clocks)", k);
                $finish;
            end
            repeat (2) @(posedge clk);
            #1;
        end
    endtask

    initial begin
        pass = 0; fail = 0; done_cnt = 0; done_d = 1'b0;
        start = 1'b0; src = 1'b0; level = 3'd0;
        c_hdr_len = 3'd0; c_hdr_hx = 4'd0; c_hdr_hy = 4'd0; c_hdr_off = 40'd0;
        rom_data = 64'd0; c_data = 3'd0;
        for (i = 0; i < 256; i = i + 1) begin
            mrom[i] = 64'd0;
            mca[i]  = 3'd5;         // padding sentinel: must never be copied
            gmap[i] = 3'd0;
        end
        for (i = 0; i < 225; i = i + 1)
            mca[(i / 15) * 16 + (i % 15)] = (i * 7 + 3) % 5;

        rst = 1'b1;
        repeat (3) @(posedge clk);
        #1;
        rst = 1'b0;
        @(negedge clk);

        // ---------------- c1: builtin level 1 (slot 1) -------------------
        // level 1 words copied from quartus/mif/level_rom.mif (addr 16..31)
        mrom[16+0]  = 64'h0000000000000000;
        mrom[16+1]  = 64'h0000000000000000;
        mrom[16+2]  = 64'h0000000000000000;
        mrom[16+3]  = 64'h0000000000000000;
        mrom[16+4]  = 64'h0000000400000000;
        mrom[16+5]  = 64'h0000000000000000;
        mrom[16+6]  = 64'h0000000000000000;
        mrom[16+7]  = 64'h0000000041241240;
        mrom[16+8]  = 64'h0000000040601000;
        mrom[16+9]  = 64'h0000000041241000;
        mrom[16+10] = 64'h0000000041049000;
        mrom[16+11] = 64'h0000000049000000;
        mrom[16+12] = 64'h0000000000000000;
        mrom[16+13] = 64'h0000000000000000;
        mrom[16+14] = 64'h0000000000000000;
        mrom[16+15] = 64'h0000000000707B23;
        for (i = 0; i < 225; i = i + 1) begin
            k = i / 15;
            gmap[(k * 16) + (i % 15)] = (mrom[16 + k] >> (3 * (i % 15))) & 7;
        end

        load(1'b0, 3'd1);

        CHECK(we_cnt == 225,       "c1 225 write pulses");
        CHECK(addr_err == 0,       "c1 write address sequence");
        CHECK(data_err == 0,       "c1 cell data matches golden map");
        CHECK(busy_cyc == 453,     "c1 busy high 453 clocks");
        CHECK(hdr_len === 3'd3 && hdr_hx === 4'd4 &&
              hdr_hy === 4'd6 && hdr_off === 40'h0000000E0F,
              "c1 header len=3 hx=4 hy=6 off=0xE0F");

        // ---------------- c2: builtin level 0 (reserved, all zero) -------
        for (i = 0; i < 256; i = i + 1)
            gmap[i] = 3'd0;

        load(1'b0, 3'd0);

        CHECK(we_cnt == 225,       "c2 225 write pulses");
        CHECK(addr_err == 0,       "c2 write address sequence");
        CHECK(data_err == 0,       "c2 all cells zero");
        CHECK(busy_cyc == 453,     "c2 busy high 453 clocks");
        CHECK(hdr_len === 3'd0 && hdr_hx === 4'd0 &&
              hdr_hy === 4'd0 && hdr_off === 40'd0,
              "c2 zero header");

        // ---------------- c3: custom level (src=1) -----------------------
        c_hdr_len = 3'd2;
        c_hdr_hx  = 4'd5;
        c_hdr_hy  = 4'd7;
        c_hdr_off = 40'h12_3456_789A;
        for (i = 0; i < 256; i = i + 1)
            gmap[i] = ((i % 16) == 15 || (i / 16) > 14) ? 3'd0 : mca[i];

        load(1'b1, 3'd0);

        CHECK(we_cnt == 225,       "c3 225 write pulses");
        CHECK(addr_err == 0,       "c3 write address sequence");
        CHECK(data_err == 0,       "c3 cells match custom map (padding skipped)");
        CHECK(busy_cyc == 453,     "c3 busy high 453 clocks");
        CHECK(hdr_len === 3'd2 && hdr_hx === 4'd5 &&
              hdr_hy === 4'd7 && hdr_off === 40'h12_3456_789A,
              "c3 custom header");

        // ---------------- c4: accounting ---------------------------------
        CHECK(done_cnt == 3, "c4 three done pulses total");

        $display("=== tb_level_loader done: PASS=%0d FAIL=%0d ===", pass, fail);
        if (fail == 0) $display("RESULT: PASS");
        else           $display("RESULT: FAIL");
        $finish;
    end

    // watchdog
    initial begin
        #3000000;
        $display("RESULT: FAIL (watchdog timeout)");
        $finish;
    end

endmodule
