// ============================================================================
// tb_custom_ram.v -- self-checking ModelSim testbench for rtl/custom_ram.v
// ----------------------------------------------------------------------------
// Verilog-2001 only (Quartus 9.0 / ModelSim-Altera 6.5x, no SystemVerilog).
// 25 MHz clock, hard watchdog, bounded waits.
// Needs altera_mf and quartus/mif/custom_ram.mif copied to ./mif/
// (see run_tb_storage.do).
//
// DUT (rtl/custom_ram.v):
//   altsyncram simple dual-port 256 x 3, init "mif/custom_ram.mif" (all 0)
//   + header registers with power-up defaults (len=1, hx=hy=0, off=0)
//   ports: clk, we, waddr[7:0], wdata[2:0], raddr[7:0], q[2:0],
//          hdr_we, hdr_len[2:0], hdr_hx[3:0], hdr_hy[3:0], hdr_off[39:0],
//          out_hdr_len/out_hdr_hx/out_hdr_hy/out_hdr_off
//   Cell read is SYNCHRONOUS: q valid one clock after raddr.
//   Read-during-write of the same address returns the OLD word.
//   Header outputs update at the clock edge when hdr_we=1.
//
// CASES
//   c0  power-up: cells 0, header defaults 1/0/0/0
//   c1  cell write/read (one clock latency), neighbours untouched
//   c2  header write/read, hold, registered behaviour
//   c3  header write does not disturb cells
//   c4  simultaneous cell + header write
//   c5  we=0 / hdr_we=0 do not write
//   c6  read-during-write returns old data, new data next clock
// ============================================================================
`timescale 1ns/1ps

module tb_custom_ram;

    reg         clk;
    initial clk = 1'b0;
    always #20 clk = ~clk;

    reg         we;
    reg  [7:0]  waddr;
    reg  [2:0]  wdata;
    reg  [7:0]  raddr;
    wire [2:0]  q;
    reg         hdr_we;
    reg  [2:0]  hdr_len;
    reg  [3:0]  hdr_hx, hdr_hy;
    reg  [39:0] hdr_off;
    wire [2:0]  out_hdr_len;
    wire [3:0]  out_hdr_hx, out_hdr_hy;
    wire [39:0] out_hdr_off;

    custom_ram dut(
        .clk         (clk),
        .we          (we),
        .waddr       (waddr),
        .wdata       (wdata),
        .raddr       (raddr),
        .q           (q),
        .hdr_we      (hdr_we),
        .hdr_len     (hdr_len),
        .hdr_hx      (hdr_hx),
        .hdr_hy      (hdr_hy),
        .hdr_off     (hdr_off),
        .out_hdr_len (out_hdr_len),
        .out_hdr_hx  (out_hdr_hx),
        .out_hdr_hy  (out_hdr_hy),
        .out_hdr_off (out_hdr_off)
    );

    integer pass, fail;

    task chk3;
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

    task rd;
        input [7:0] a;
        input [2:0] exp;
        input [8*40-1:0] name;
        begin
            @(negedge clk);
            raddr = a;
            @(posedge clk);
            #1;
            chk3(q, exp, name);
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
        we = 1'b1;      // deliberately X-free values; we will be forced 0 below
        we = 1'b0;
        waddr = 8'd0; wdata = 3'd0; raddr = 8'd0;
        hdr_we = 1'b0;
        hdr_len = 3'd0; hdr_hx = 4'd0; hdr_hy = 4'd0; hdr_off = 40'd0;

        repeat (2) @(posedge clk);
        #1;

        // c0 power-up
        rd(8'd0, 3'd0, "c0 cell 0 zero");
        rd(8'd255, 3'd0, "c0 cell 255 zero");
        if (out_hdr_len !== 3'd1 || out_hdr_hx !== 4'd0 ||
            out_hdr_hy !== 4'd0 || out_hdr_off !== 40'd0) begin
            fail = fail + 1;
            $display("[FAIL] %0t c0 header defaults got %0d/%0d/%0d/%h",
                     $time, out_hdr_len, out_hdr_hx, out_hdr_hy, out_hdr_off);
        end else begin
            pass = pass + 1;
            $display("[PASS] %0t c0 header defaults 1/0/0/0", $time);
        end

        // c1 cells
        wr(8'd0, 3'd1);
        wr(8'd100, 3'd3);
        wr(8'd224, 3'd2);
        rd(8'd0, 3'd1, "c1 cell 0");
        rd(8'd100, 3'd3, "c1 cell 100");
        rd(8'd224, 3'd2, "c1 cell 224");
        rd(8'd101, 3'd0, "c1 neighbour 101");

        // c2 header write
        @(negedge clk);
        hdr_we = 1'b1;
        hdr_len = 3'd3; hdr_hx = 4'd5; hdr_hy = 4'd7;
        hdr_off = 40'h12_3456_789A;
        @(negedge clk);
        hdr_we = 1'b0;
        #1;
        if (out_hdr_len !== 3'd3 || out_hdr_hx !== 4'd5 ||
            out_hdr_hy !== 4'd7 || out_hdr_off !== 40'h12_3456_789A) begin
            fail = fail + 1;
            $display("[FAIL] %0t c2 header write got %0d/%0d/%0d/%h",
                     $time, out_hdr_len, out_hdr_hx, out_hdr_hy, out_hdr_off);
        end else begin
            pass = pass + 1;
            $display("[PASS] %0t c2 header write/hold", $time);
        end

        // c3 header write did not disturb cells
        rd(8'd100, 3'd3, "c3 cell 100 intact after hdr write");

        // c4 simultaneous cell + header write
        @(negedge clk);
        we = 1'b1; waddr = 8'd200; wdata = 3'd4;
        hdr_we = 1'b1; hdr_len = 3'd2; hdr_hx = 4'd9; hdr_hy = 4'd10;
        hdr_off = 40'hFF_0000_0001;
        @(posedge clk);
        #1;
        we = 1'b0; hdr_we = 1'b0;
        if (out_hdr_len !== 3'd2 || out_hdr_hx !== 4'd9 ||
            out_hdr_hy !== 4'd10 || out_hdr_off !== 40'hFF_0000_0001) begin
            fail = fail + 1;
            $display("[FAIL] %0t c4 simultaneous header got %0d/%0d/%0d/%h",
                     $time, out_hdr_len, out_hdr_hx, out_hdr_hy, out_hdr_off);
        end else begin
            pass = pass + 1;
            $display("[PASS] %0t c4 simultaneous header", $time);
        end
        rd(8'd200, 3'd4, "c4 simultaneous cell");

        // c5 we=0 / hdr_we=0 do not write
        @(negedge clk);
        we = 1'b0; waddr = 8'd200; wdata = 3'd1;
        hdr_we = 1'b0; hdr_len = 3'd7;
        @(posedge clk);
        #1;
        rd(8'd200, 3'd4, "c5 cell not written when we=0");
        if (out_hdr_len !== 3'd2) begin
            fail = fail + 1;
            $display("[FAIL] %0t c5 header changed with hdr_we=0", $time);
        end else begin
            pass = pass + 1;
            $display("[PASS] %0t c5 header hold when hdr_we=0", $time);
        end

        // c6 read-during-write of the same address -> old data
        @(negedge clk);
        we = 1'b1; waddr = 8'd100; wdata = 3'd0; raddr = 8'd100;
        @(posedge clk);
        #1;
        chk3(q, 3'd3, "c6 old data on write edge");
        we = 1'b0;
        @(posedge clk);
        #1;
        chk3(q, 3'd0, "c6 new data next clock");

        $display("=== tb_custom_ram done: PASS=%0d FAIL=%0d ===", pass, fail);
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
