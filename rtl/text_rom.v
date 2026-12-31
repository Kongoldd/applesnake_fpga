// =====================================================================
// text_rom.v -- 1-port ROM (MegaWizard altsyncram, ROM mode) built from
// quartus/mif/text_rom.mif (64 x 96 bit).  addr = {msg[1:0], row[3:0]};
// msg 0 = MENU title (W=64), 1 = WIN (W=80), 2 = DEATH (W=96).
// pixel(col) = word[W-1-col].  Synchronous read: data one clock after addr.
// =====================================================================
`ifndef TEXT_ROM_V
`define TEXT_ROM_V

module text_rom(
    input  wire        clock,
    input  wire [5:0]  addr,
    output wire [95:0] word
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
        .data_a ({96{1'b1}}),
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
        altsyncram_component.init_file = "mif/text_rom.mif",
        altsyncram_component.intended_device_family = "Cyclone III",
        altsyncram_component.lpm_type = "altsyncram",
        altsyncram_component.numwords_a = 64,
        altsyncram_component.operation_mode = "ROM",
        altsyncram_component.outdata_aclr_a = "NONE",
        altsyncram_component.outdata_reg_a = "UNREGISTERED",
        altsyncram_component.width_a = 96,
        altsyncram_component.widthad_a = 6;
endmodule
`endif
