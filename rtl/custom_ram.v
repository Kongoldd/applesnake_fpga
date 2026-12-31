// =====================================================================
// custom_ram.v -- stored custom level: 512 x 3 bit (cell index
// 0..335 used), MegaWizard altsyncram DUAL_PORT, contents from
// quartus/mif/custom_ram.mif (all zero).
// One write port for the editor; one synchronous read port (editor
// init / level_loader share the address in apple_top).  Read data is
// valid one clock after raddr is presented.  No header registers:
// the snake head is simply cell code 5, body/tail are implied.
// =====================================================================
`ifndef CUSTOM_RAM_V
`define CUSTOM_RAM_V

module custom_ram(
    input  wire       clk,
    input  wire       we,
    input  wire [8:0] waddr,
    input  wire [2:0] wdata,
    input  wire [8:0] raddr,
    output wire [2:0] q
);
    altsyncram altsyncram_component (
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
        .address_b (raddr),
        .addressstall_a (1'b0),
        .addressstall_b (1'b0),
        .byteena_a (1'b1),
        .byteena_b (1'b1),
        .data_a (wdata),
        .data_b (3'b0),
        .wren_a (we),
        .wren_b (1'b0),
        .q_a (),
        .q_b (q),
        .eccstatus ()
    );
    defparam
        altsyncram_component.address_reg_b = "CLOCK0",
        altsyncram_component.clock_enable_input_a = "NORMAL",
        altsyncram_component.clock_enable_input_b = "NORMAL",
        altsyncram_component.clock_enable_output_b = "NORMAL",
        altsyncram_component.init_file = "mif/custom_ram.mif",
        altsyncram_component.intended_device_family = "Cyclone III",
        altsyncram_component.lpm_type = "altsyncram",
        altsyncram_component.numwords_a = 512,
        altsyncram_component.numwords_b = 512,
        altsyncram_component.operation_mode = "DUAL_PORT",
        altsyncram_component.outdata_aclr_b = "NONE",
        altsyncram_component.outdata_reg_b = "UNREGISTERED",
        altsyncram_component.read_during_write_mode_mixed_ports = "OLD_DATA",
        altsyncram_component.width_a = 3,
        altsyncram_component.widthad_a = 9,
        altsyncram_component.width_b = 3,
        altsyncram_component.widthad_b = 9;
endmodule
`endif
