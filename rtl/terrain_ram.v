// =====================================================================
// terrain_ram.v -- live terrain memory: 512 x 3 bit (cell index
// 0..335 used, idx = y*21 + x; rest zero).  Built from MegaWizard
// altsyncram blocks (simple dual-port, DUAL_PORT):
//   write port A (shared, arbitrated in apple_top)
//   read port B (logic: core / editor share the address)
//   read port C (VGA renderer)
// Initial contents from quartus/mif/terrain_ram.mif (all zero).
// Read data is valid one clock after the read address is presented.
// Cell codes: 0 air, 1 dirt, 2 exit, 3 apple, 4 stone, 5 snake head.
// =====================================================================
`ifndef TERRAIN_RAM_V
`define TERRAIN_RAM_V

module terrain_ram(
    input  wire       clk,
    input  wire       we,
    input  wire [8:0] waddr,
    input  wire [2:0] wdata,
    input  wire [8:0] ra,        // logic read (core / editor muxed outside)
    input  wire [8:0] rb,        // renderer read
    output wire [2:0] qa,
    output wire [2:0] qb
);
    // ---- read port for the game logic (core / editor) ------------------
    altsyncram u_port_a (
        .clock0 (clk),
        .clock1 (1'b1),
        .aclr0 (1'b0),
        .clocken0 (1'b1),
        .clocken1 (1'b1),
        .clocken2 (1'b1),
        .clocken3 (1'b1),
        .rden_a (1'b1),
        .rden_b (1'b1),
        .address_a (waddr),
        .address_b (ra),
        .addressstall_a (1'b0),
        .addressstall_b (1'b0),
        .byteena_a (1'b1),
        .byteena_b (1'b1),
        .data_a (wdata),
        .data_b (3'b0),
        .wren_a (we),
        .wren_b (1'b0),
        .q_a (),
        .q_b (qa),
        .eccstatus ()
    );
    defparam
        u_port_a.address_reg_b = "CLOCK0",
        u_port_a.clock_enable_input_a = "NORMAL",
        u_port_a.clock_enable_input_b = "NORMAL",
        u_port_a.clock_enable_output_b = "NORMAL",
        u_port_a.init_file = "mif/terrain_ram.mif",
        u_port_a.intended_device_family = "Cyclone III",
        u_port_a.lpm_type = "altsyncram",
        u_port_a.numwords_a = 512,
        u_port_a.numwords_b = 512,
        u_port_a.operation_mode = "DUAL_PORT",
        u_port_a.outdata_aclr_b = "NONE",
        u_port_a.outdata_reg_b = "UNREGISTERED",
        u_port_a.read_during_write_mode_mixed_ports = "OLD_DATA",
        u_port_a.width_a = 3,
        u_port_a.widthad_a = 9,
        u_port_a.width_b = 3,
        u_port_a.widthad_b = 9;

    // ---- read port for the VGA renderer (read-only view) ----------------
    altsyncram u_port_b (
        .clock0 (clk),
        .clock1 (1'b1),
        .aclr0 (1'b0),
        .clocken0 (1'b1),
        .clocken1 (1'b1),
        .clocken2 (1'b1),
        .clocken3 (1'b1),
        .rden_a (1'b1),
        .rden_b (1'b1),
        .address_a (waddr),
        .address_b (rb),
        .addressstall_a (1'b0),
        .addressstall_b (1'b0),
        .byteena_a (1'b1),
        .byteena_b (1'b1),
        .data_a (wdata),
        .data_b (3'b0),
        .wren_a (we),
        .wren_b (1'b0),
        .q_a (),
        .q_b (qb),
        .eccstatus ()
    );
    defparam
        u_port_b.address_reg_b = "CLOCK0",
        u_port_b.clock_enable_input_a = "NORMAL",
        u_port_b.clock_enable_input_b = "NORMAL",
        u_port_b.clock_enable_output_b = "NORMAL",
        u_port_b.init_file = "mif/terrain_ram.mif",
        u_port_b.intended_device_family = "Cyclone III",
        u_port_b.lpm_type = "altsyncram",
        u_port_b.numwords_a = 512,
        u_port_b.numwords_b = 512,
        u_port_b.operation_mode = "DUAL_PORT",
        u_port_b.outdata_aclr_b = "NONE",
        u_port_b.outdata_reg_b = "UNREGISTERED",
        u_port_b.read_during_write_mode_mixed_ports = "OLD_DATA",
        u_port_b.width_a = 3,
        u_port_b.widthad_a = 9,
        u_port_b.width_b = 3,
        u_port_b.widthad_b = 9;
endmodule
`endif
