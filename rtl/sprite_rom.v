// =====================================================================
// sprite_rom.v -- 1-port ROM (MegaWizard altsyncram, ROM mode) built from
// quartus/mif/sprite_rom.mif (1024 x 90 bit).  24 variants x 32 rows;
// addr = {variant[4:0], row[4:0]}; pixel x = word[3*x +: 3].
// Synchronous read: data is valid one clock after addr is presented.
// =====================================================================
`ifndef SPRITE_ROM_V
`define SPRITE_ROM_V

module sprite_rom(
    input  wire        clock,
    input  wire [9:0]  addr,
    output wire [89:0] word
);
    altsyncram altsyncram_component (
        .address_a (addr),
        .clock0 (clock),
        .q_a (word),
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
        .data_a ({90{1'b1}}),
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
        altsyncram_component.init_file = "mif/sprite_rom.mif",
        altsyncram_component.intended_device_family = "Cyclone III",
        altsyncram_component.lpm_type = "altsyncram",
        altsyncram_component.numwords_a = 1024,
        altsyncram_component.operation_mode = "ROM",
        altsyncram_component.outdata_aclr_a = "NONE",
        altsyncram_component.outdata_reg_a = "UNREGISTERED",
        altsyncram_component.width_a = 90,
        altsyncram_component.widthad_a = 10;
endmodule
`endif
