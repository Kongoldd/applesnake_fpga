// =====================================================================
// keypad_4x4.v -- 4x4 matrix keypad with independent per-key debounce.
//   1 kHz row scan (row is driven for 1 ms, then the 4 columns of that
//   row are sampled).  Every key gets its own 12 ms debounce (3
//   consecutive samples, one sample every 4 ms due to the row scan).
//   kp_edge is a true 1-clock pulse on the debounced press edge;
//   pressed is the debounced held state.
// =====================================================================
`ifndef KEYPAD_4X4_V
`define KEYPAD_4X4_V

module keypad_4x4(
    input  wire        clk,
    input  wire        rst,
    input  wire [3:0]  col_in,
    output reg  [3:0]  row,
    output reg  [15:0] pressed,
    output reg  [15:0] kp_edge
);
    reg [14:0] scan_cnt;
    reg [1:0]  row_i;
    reg [63:0] dbc;          // 4 bits per key, consecutive-sample count 0..2
    integer    k;
    reg [3:0]  cur;
    reg        tick;

    always @(*) begin
        tick = (scan_cnt == 15'd24999);
        row  = ~(4'b0001 << row_i);
    end

    always @(posedge clk) begin
        if (rst) begin
            scan_cnt <= 15'd0;
            row_i <= 2'd0;
            pressed <= 16'd0;
            kp_edge <= 16'd0;
            dbc <= 64'd0;
        end else begin
            kp_edge <= 16'd0;
            if (tick) begin
                scan_cnt <= 15'd0;
                cur = ~col_in;
                for (k = 0; k < 4; k = k + 1) begin
                    if (cur[k] != pressed[{row_i, k[1:0]}]) begin
                        if (dbc[4*{row_i, k[1:0]} +: 4] == 4'd2) begin
                            pressed[{row_i, k[1:0]}] <= cur[k];
                            if (cur[k]) kp_edge[{row_i, k[1:0]}] <= 1'b1;
                            dbc[4*{row_i, k[1:0]} +: 4] <= 4'd0;
                        end else begin
                            dbc[4*{row_i, k[1:0]} +: 4] <= dbc[4*{row_i, k[1:0]} +: 4] + 4'd1;
                        end
                    end else begin
                        dbc[4*{row_i, k[1:0]} +: 4] <= 4'd0;
                    end
                end
                row_i <= row_i + 2'd1;
            end else begin
                scan_cnt <= scan_cnt + 15'd1;
            end
        end
    end
endmodule
`endif
