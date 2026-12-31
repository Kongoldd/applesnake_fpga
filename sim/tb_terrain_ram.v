// ============================================================================
// tb_terrain_ram.v -- self-checking ModelSim testbench for rtl/terrain_ram.v
// ----------------------------------------------------------------------------
// Verilog-2001 only (Quartus 9.0 / ModelSim-Altera 6.5x, no SystemVerilog).
// Clock: 25 MHz (40 ns period).  Bounded waits, hard watchdog.
// Needs ModelSim-Altera's altera_mf library and quartus/mif/terrain_ram.mif
// copied to ./mif/ (see run_tb_storage.do).
//
// DUT (rtl/terrain_ram.v): MegaWizard altsyncram, simple dual-port:
//   clk, we, waddr[7:0], wdata[2:0]   -- write port, data registered
//   ra[7:0] -> qa[2:0], rb[7:0] -> qb[2:0]  -- two SYNCHRONOUS read ports
//   Read data is valid one clock after the address is presented.
//   Read-during-write of the same address returns the OLD word.
//   addr = {y[3:0], x[3:0]}; valid cells 0..238, x=15 slots are padding.
//
// CASES
//   c0  power-up contents read as 0
//   c1  write + read back (one clock latency), neighbour untouched
//   c2  address 0, 224 and 238 write + read
//   c3  the two read ports are independent
//   c4  write A while reading A: old data on the write edge, new data after
//   c5  we=0 does not write
//   c6  address is sampled at the clock edge (changing ra between edges)
// ============================================================================
`timescale 1ns/1ps

module tb_terrain_ram;

    // ---------------- DUT I/O -------------------------------------------
    reg         clk;
    reg         we;
    reg  [7:0]  waddr;
    reg  [2:0]  wdata;
    reg  [7:0]  ra, rb;
    wire [2:0]  qa, qb;

    terrain_ram dut(
        .clk   (clk),
        .we    (we),
        .waddr (waddr),
        .wdata (wdata),
        .ra    (ra),
        .rb    (rb),
        .qa    (qa),
        .qb    (qb)
    );

    // ---------------- 25 MHz clock --------------------------------------
    initial clk = 1'b0;
    always #20 clk = ~clk;

    integer pass, fail;

    task chk;
        input [2:0] got;
        input [2:0] exp;
        input [8*40-1:0] name;
        begin
            if (got !== exp) begin
                fail = fail + 1;
                $display("[FAIL] %0t %0s: got %0d expected %0d",
                         $time, name, got, exp);
            end else begin
                pass = pass + 1;
                $display("[PASS] %0t %0s", $time, name);
            end
        end
    endtask

    // present ra, sample after the clock edge that registers the address
    task rd;
        input [7:0] a;
        input [2:0] exp;
        input [8*40-1:0] name;
        begin
            @(negedge clk);
            ra = a;
            @(posedge clk);
            #1;
            chk(qa, exp, name);
        end
    endtask

    task wr;
        input [7:0] a;
        input [2:0] d;
        begin
            @(negedge clk);
            we = 1'b1; waddr = a; wdata = d;
            @(posedge clk);
            #1;
            we = 1'b0;
        end
    endtask

    initial begin
        pass = 0; fail = 0;
        we = 1'b0; waddr = 8'd0; wdata = 3'd0;
        ra = 8'd0; rb = 8'd0;

        repeat (2) @(posedge clk);
        #1;

        // c0 power-up zero
        rd(8'd100, 3'd0, "c0 powerup 100");
        rd(8'd238, 3'd0, "c0 powerup 238");

        // c1 write + read back, neighbour untouched
        wr(8'd100, 3'd5);
        rd(8'd100, 3'd5, "c1 write/read 100");
        rd(8'd101, 3'd0, "c1 neighbour 101");

        // c2 corner addresses
        wr(8'd0,   3'd1); rd(8'd0,   3'd1, "c2 addr 0");
        wr(8'd224, 3'd2); rd(8'd224, 3'd2, "c2 addr 224");
        wr(8'd238, 3'd4); rd(8'd238, 3'd4, "c2 addr 238");

        // c3 both read ports independent
        @(negedge clk);
        ra = 8'd0; rb = 8'd100;
        @(posedge clk);
        #1;
        chk(qa, 3'd1, "c3 qa independent");
        chk(qb, 3'd5, "c3 qb independent");

        // c4 read-during-write of the same address -> OLD data
        @(negedge clk);
        we = 1'b1; waddr = 8'd0; wdata = 3'd3; ra = 8'd0;
        @(posedge clk);
        #1;
        chk(qa, 3'd1, "c4 old data on write edge");
        we = 1'b0;
        @(posedge clk);
        #1;
        chk(qa, 3'd3, "c4 new data next clock");

        // c5 we=0 must not write
        @(negedge clk);
        we = 1'b0; waddr = 8'd0; wdata = 3'd7;
        @(posedge clk);
        #1;
        rd(8'd0, 3'd3, "c5 no write when we=0");

        // c6 address sampled at the clock edge
        @(negedge clk);
        ra = 8'd100;
        @(posedge clk);
        #1;
        @(negedge clk);
        ra = 8'd0;
        #1;
        chk(qa, 3'd5, "c6 address latched at edge");
        @(posedge clk);
        #1;
        chk(qa, 3'd3, "c6 new address after next edge");

        $display("=== tb_terrain_ram done: PASS=%0d FAIL=%0d ===", pass, fail);
        if (fail == 0) $display("RESULT: PASS");
        else           $display("RESULT: FAIL");
        $finish;
    end

    // watchdog
    initial begin
        #2000000;
        $display("RESULT: FAIL (watchdog timeout)");
        $finish;
    end

endmodule
