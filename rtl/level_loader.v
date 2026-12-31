// =====================================================================
// level_loader.v -- copy one level into terrain_ram.
//   * 21x16 cells, cell index cnt = y*21 + x (0..335)
//   * src=0: built-in, level_rom addr = {level[2:0], cnt[8:0]}
//   * src=1: custom_ram, raddr = cnt
//   * cell code 5 (snake head) is captured as hdr_hx/hdr_hy and written
//     to terrain as 0 (the snake lives in apple_core, not in terrain)
//   * both memories are synchronous: issue addr -> one wait cycle -> use
// Synchronous read data is valid one clock after the address is presented.
// =====================================================================
`ifndef LEVEL_LOADER_V
`define LEVEL_LOADER_V

module level_loader(
    input  wire        clk,
    input  wire        rst,
    input  wire        start,
    input  wire        src,          // 0 builtin ROM, 1 custom RAM
    input  wire [2:0]  level,
    input  wire [2:0]  rom_data,
    input  wire [2:0]  c_data,
    output reg  [11:0] rom_addr,
    output reg  [8:0]  c_raddr,
    output reg         busy,
    output reg         we,
    output reg  [8:0]  waddr,
    output reg  [2:0]  wdata,
    output reg  [4:0]  hdr_hx,
    output reg  [3:0]  hdr_hy,
    output reg         done_pulse
);
    localparam L_IDLE = 3'd0, L_W = 3'd1, L_U = 3'd2;

    reg [2:0] st;
    reg [2:0] level_l;
    reg       src_l;
    reg [8:0] cnt;
    reg [4:0] x;
    reg [3:0] y;

    wire [2:0] cellv = src_l ? c_data : rom_data;
    wire [8:0] cnt_n = cnt + 9'd1;

    always @(posedge clk) begin
        if (rst) begin
            st <= L_IDLE;
            busy <= 1'b0;
            we <= 1'b0;
            waddr <= 9'd0;
            wdata <= 3'd0;
            rom_addr <= 12'd0;
            c_raddr <= 9'd0;
            hdr_hx <= 5'd10;
            hdr_hy <= 4'd8;
            done_pulse <= 1'b0;
            level_l <= 3'd0;
            src_l <= 1'b0;
            cnt <= 9'd0;
            x <= 5'd0;
            y <= 4'd0;
        end else begin
            we <= 1'b0;
            done_pulse <= 1'b0;
            case (st)
                L_IDLE: begin
                    if (start) begin
                        level_l <= level;
                        src_l <= src;
                        cnt <= 9'd0;
                        x <= 5'd0;
                        y <= 4'd0;
                        hdr_hx <= 5'd10;
                        hdr_hy <= 4'd8;
                        rom_addr <= {level, 9'd0};
                        c_raddr <= 9'd0;
                        busy <= 1'b1;
                        st <= L_W;
                    end
                end
                L_W: begin
                    st <= L_U;
                end
                L_U: begin
                    we <= 1'b1;
                    waddr <= cnt;
                    wdata <= (cellv == 3'd5) ? 3'd0 : cellv;
                    if (cellv == 3'd5) begin
                        hdr_hx <= x;
                        hdr_hy <= y;
                    end
                    if (cnt == 9'd335) begin
                        busy <= 1'b0;
                        done_pulse <= 1'b1;
                        st <= L_IDLE;
                    end else begin
                        cnt <= cnt_n;
                        if (x == 5'd20) begin
                            x <= 5'd0;
                            y <= y + 4'd1;
                        end else begin
                            x <= x + 5'd1;
                        end
                        rom_addr <= {level_l, cnt_n};
                        c_raddr <= cnt_n;
                        st <= L_W;
                    end
                end
                default: st <= L_IDLE;
            endcase
        end
    end
endmodule
`endif
