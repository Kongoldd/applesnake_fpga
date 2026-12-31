// =====================================================================
// level_rom.v -- 1-port ROM (MegaWizard altsyncram, ROM mode) from
// quartus/mif/level_rom.mif : 4096 x 3 bit.
// Address = {level[2:0], idx[8:0]}; idx = y*21 + x (0..335), 512 slots
// per level.  Slot 0 unused, slots 1..7 are the built-in levels.
// Synchronous read: data is valid one clock after addr is presented.
// =====================================================================
`ifndef LEVEL_ROM_V
`define LEVEL_ROM_V

module level_rom(
    input  wire        clock,
    input  wire [11:0] addr,
    output wire [2:0]  data
);
    altsyncram altsyncram_component (
        .address_a (addr),
        .clock0 (clock),
        .q_a (data),
        .aclr0 (1'b0),
        .address_b (1'b0),
        .addressstall_a (1'b0),
        .addressstall_b (1'b0),
        .byteena_a (1'b1),
        .byteena_b (1'b1),
        .clock1 (1'b1),
        .clocken0 (1'b1),
        .clocken1 (1'b1),
        .clocken2 (1'b1),
        .clocken3 (1'b1),
        .data_a ({3{1'b1}}),
        .data_b (1'b1),
        .eccstatus (),
        .q_b (),
        .rden_a (1'b1),
        .rden_b (1'b1),
        .wren_a (1'b0),
        .wren_b (1'b0)
    );
    defparam
        altsyncram_component.address_aclr_a = "NONE",
        altsyncram_component.clock_enable_input_a = "NORMAL",
        altsyncram_component.clock_enable_output_a = "NORMAL",
        altsyncram_component.init_file = "mif/level_rom.mif",
        altsyncram_component.intended_device_family = "Cyclone III",
        altsyncram_component.lpm_type = "altsyncram",
        altsyncram_component.numwords_a = 4096,
        altsyncram_component.operation_mode = "ROM",
        altsyncram_component.outdata_aclr_a = "NONE",
        altsyncram_component.outdata_reg_a = "UNREGISTERED",
        altsyncram_component.width_a = 3,
        altsyncram_component.widthad_a = 12;
endmodule
`endif
