// ============================================================================
// terrain_model.v -- behavioral 256 x 3 terrain memory (reference model)
// ----------------------------------------------------------------------------
// Stand-in for rtl/terrain_ram.v: one synchronous write port and a
// SYNCHRONOUS read port that behaves like the altsyncram used in the RTL
// (address is sampled at the clock edge, data is valid in the following
// cycle; a read of the address being written shows the OLD word).
//
//   task     preload(addr, val) : write one cell from the testbench (zero time)
//   function cell(addr)         : read one cell from the testbench
//
// NOTE: tb_apple_core.v and tb_editor_ctrl.v inline their own copies of this
// model; this file is kept as a readable reference for other testbenches.
//
// Cell codes (rtl/terrain_ram.v): 0 air, 1 dirt, 2 exit, 3 apple, 4 stone.
// Address = {y[3:0], x[3:0]}; rows 0..14 used, row 15 is padding.
// ============================================================================
`timescale 1ns/1ps

module terrain_model(
    input  wire       clk,
    input  wire       we,
    input  wire [7:0] waddr,
    input  wire [2:0] wdata,
    input  wire [7:0] rd_addr,
    output reg  [2:0] rd_data
);

    reg [2:0] mem [0:255];
    integer i;

    initial begin
        for (i = 0; i < 256; i = i + 1)
            mem[i] = 3'd0;
    end

    always @(posedge clk) begin
        if (we === 1'b1)
            mem[waddr] <= wdata;
        rd_data <= mem[rd_addr];   // same-cycle write of rd_addr -> OLD word
    end

    // ---- testbench write (zero time, use while the core is in reset/idle) --
    task preload;
        input [7:0] addr;
        input [2:0] val;
        begin
            mem[addr] = val;
        end
    endtask

    // ---- testbench read ----------------------------------------------------
    function [2:0] cell;
        input [7:0] addr;
        begin
            cell = mem[addr];
        end
    endfunction

endmodule
