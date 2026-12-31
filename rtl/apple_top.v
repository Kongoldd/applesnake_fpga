// =====================================================================
// apple_top.v -- 苹果蛇 top level (21x16 board, 30x30 px cells) for the
// 革新三代 EP3C55F484I7 board, Quartus 9.0, Verilog-2001.
//
// Hardware configuration (board DIP switches):
//   SEL1/SEL2 = 10  -> 4x4 keypad + audio (BZ1 2-3 = speaker)
//   VLPO = 0        -> LED1-8, PS/2, VGA enabled
//   KSI  = 0        -> F7-F10 unused (keys F1-F6 only)
//   TIS  = 0        -> VGA
//   DP9  = 2        -> LED9-16 select
// Inputs : F1..F6 (pressed = 0); 4x4 keypad 2/4/6/8 = up/left/right/down;
//          SW1-3 = level select {SW1,SW2,SW3}, SW1 is the MSB (0 custom,
//          1..7 built-in); SW8 = reset (up = reset).
// Outputs: LED1-16, 4-digit 7-seg DP1..DP4, VGA RGB + HS/VS, audio (B6).
// Clock  : 50 MHz / 2 -> single 25 MHz domain.
// =====================================================================
`ifndef APPLE_TOP_V
`define APPLE_TOP_V

module apple_top(
    input  wire        clk50,
    input  wire [5:0]  key_raw,       // F1..F6, pressed = 0
    input  wire [2:0]  sw_lvl,        // sw_lvl[0]=SW1 (MSB) .. sw_lvl[2]=SW3
    input  wire        sw_rst,        // SW8 up = reset
    output wire [15:0] led,           // LED1..LED16, lit = 0
    output wire [3:0]  kbd_row,       // 4x4 keypad row drive (one-hot low)
    input  wire [3:0]  kbd_col,       // 4x4 keypad column read (low = press)
    output wire        audio,         // Buzz_out / B6 (SEL=10)
    output wire [7:0]  seg,
    output wire [7:0]  dig,
    output wire        r, g, b,
    output wire        hsync, vsync
);

    // ---------------- 25 MHz clock + power-on reset --------------------
    reg clk25;
    initial clk25 = 1'b0;
    always @(posedge clk50) clk25 <= ~clk25;

    reg [7:0] por = 8'd0;
    always @(posedge clk25) if (!por[7]) por <= por + 8'd1;
    wire rst = ~por[7] | sw_rst;      // SW8 also resets everything

    // SW1 is the high bit, SW3 the low bit.
    wire [2:0] sw = {sw_lvl[0], sw_lvl[1], sw_lvl[2]};

    // ---------------- key debounce (F1..F6) ----------------------------
    wire [5:0] kp;                     // 1-cycle press pulses
    genvar gi;
    generate
        for (gi = 0; gi < 6; gi = gi + 1) begin: g_deb
            debounce u_deb(
                .clk        (clk25),
                .rst        (rst),
                .raw_in     (key_raw[gi]),
                .press_pulse(kp[gi])
            );
        end
    endgenerate

    wire kf1 = kp[0], kf2 = kp[1], kf3 = kp[2];
    wire kf4 = kp[3], kf5 = kp[4], kf6 = kp[5];

    // ---------------- 4x4 keypad (independent 12 ms debounce) ----------
    wire [15:0] kpad_pressed, kpad_edge;
    keypad_4x4 u_kpad(
        .clk      (clk25),
        .rst      (rst),
        .col_in   (kbd_col),
        .row      (kbd_row),
        .pressed  (kpad_pressed),
        .kp_edge  (kpad_edge)
    );

    // Measured on board: the raw scan index equals the key label
    // (1->1, 2->2, 4->4, 6->6, 8->8, 9->9), i.e. the electrical matrix
    // is ordered by label, not by the printed grid.
    // Directions: 2=up 8=down 4=left 6=right.
    wire dir_up = kpad_edge[2];        // key "2"
    wire dir_lf = kpad_edge[4];        // key "4"
    wire dir_rt = kpad_edge[6];        // key "6"
    wire dir_dn = kpad_edge[8];        // key "8"

    // ---------------- level / terrain storage --------------------------
    wire [11:0] rom_addr;              // level_rom: {level[2:0], cell[8:0]}
    wire [2:0]  rom_data;
    wire [8:0]  ld_c_raddr;
    wire [2:0]  c_cell;
    wire        ld_done, ld_busy;
    wire        ld_we;
    wire [8:0]  ld_waddr;
    wire [2:0]  ld_wdata;
    wire [4:0]  l_hdr_hx;
    wire [3:0]  l_hdr_hy;

    // ---------------- game fsm -----------------------------------------
    wire [2:0]  state;
    wire        core_rst, core_start;
    wire [2:0]  lv_num;
    wire        load_start, load_src;
    wire [2:0]  load_level;
    wire        level_active, custom_active, edit_mode, invalid_sel;
    wire        custom_saved;
    wire        loading;
    wire        edit_bad;

    game_fsm u_fsm(
        .clk             (clk25),
        .rst             (rst),
        .sw              (sw),
        .kf1(kf1), .kf2(kf2), .kf3(kf3), .kf4(kf4), .kf5(kf5), .kf6(kf6),
        .ld_done         (ld_done),
        .ed_ok           (ed_ok),
        .ed_fail         (ed_fail),
        .core_death      (core_death),
        .core_win        (core_win),
        .win_scroll_done (1'b1),
        .state           (state),
        .lv_num          (lv_num),
        .level_active    (level_active),
        .custom_active   (custom_active),
        .edit_mode       (edit_mode),
        .invalid_sel     (invalid_sel),
        .custom_saved    (custom_saved),
        .core_rst        (core_rst),
        .core_start      (core_start),
        .load_start      (load_start),
        .load_src        (load_src),
        .load_level      (load_level),
        .loading         (loading),
        .edit_bad        (edit_bad)
    );

    level_rom u_rom(
        .clock (clk25),
        .addr  (rom_addr),
        .data  (rom_data)
    );

    level_loader u_ldr(
        .clk        (clk25),
        .rst        (rst),
        .start      (load_start),
        .src        (load_src),
        .level      (load_level),
        .rom_data   (rom_data),
        .c_data     (c_cell),
        .rom_addr   (rom_addr),
        .c_raddr    (ld_c_raddr),
        .busy       (ld_busy),
        .we         (ld_we),
        .waddr      (ld_waddr),
        .wdata      (ld_wdata),
        .hdr_hx     (l_hdr_hx),
        .hdr_hy     (l_hdr_hy),
        .done_pulse (ld_done)
    );

    // ---------------- terrain memory (1 write, 2 sync reads) -----------
    wire        e_we;
    wire [8:0]  e_waddr;
    wire [2:0]  e_wdata;
    wire [8:0]  e_raddr;
    wire [8:0]  core_raddr;
    wire        core_we;
    wire [8:0]  core_waddr;
    wire [2:0]  core_wdata;
    wire [8:0]  vga_raddr;
    wire [2:0]  terr_logic, terr_vga;
    wire [8:0]  terr_raddr = edit_mode ? e_raddr : core_raddr;

    wire        we_mux = ld_we | e_we | core_we;
    wire [8:0]  wa_mux = ld_we ? ld_waddr : (e_we ? e_waddr : core_waddr);
    wire [2:0]  wd_mux = ld_we ? ld_wdata : (e_we ? e_wdata : core_wdata);

    terrain_ram u_terr(
        .clk   (clk25),
        .we    (we_mux),
        .waddr (wa_mux),
        .wdata (wd_mux),
        .ra    (terr_raddr),
        .rb    (vga_raddr),
        .qa    (terr_logic),
        .qb    (terr_vga)
    );

    // ---------------- custom level storage -----------------------------
    wire        c_we;
    wire [8:0]  c_waddr;
    wire [2:0]  c_wdata;
    wire [8:0]  ed_c_raddr;
    wire [8:0]  c_raddr_mux = edit_mode ? ed_c_raddr : ld_c_raddr;
    wire [2:0]  ed_tool;
    wire [4:0]  ed_cx;
    wire [3:0]  ed_cy;
    wire        ed_ok, ed_fail, ed_spawn;
    wire [4:0]  ed_spawn_x;
    wire [3:0]  ed_spawn_y;
    wire [143:0] snake_flat;
    wire [4:0]   snake_len;
    wire [7:0]   apples;
    wire [4:0]   head_x;
    wire [3:0]   head_y;
    wire        core_win, core_death;

    custom_ram u_cust(
        .clk   (clk25),
        .we    (c_we),
        .waddr (c_waddr),
        .wdata (c_wdata),
        .raddr (c_raddr_mux),
        .q     (c_cell)
    );

    // ---------------- editor -------------------------------------------
    editor_ctrl u_ed(
        .clk         (clk25),
        .rst         (rst),
        .edit_mode   (edit_mode),
        .kf1(kf1), .kf2(kf2), .kf3(kf3), .kf4(kf4),
        .dir_up      (dir_up),
        .dir_dn      (dir_dn),
        .dir_lf      (dir_lf),
        .dir_rt      (dir_rt),
        .custom_saved(custom_saved),
        .c_data      (c_cell),
        .rd_data     (terr_logic),
        .cx          (ed_cx),
        .cy          (ed_cy),
        .tool        (ed_tool),
        .ed_raddr    (e_raddr),
        .ed_we       (e_we),
        .ed_waddr    (e_waddr),
        .ed_wdata    (e_wdata),
        .c_we        (c_we),
        .c_waddr     (c_waddr),
        .c_wdata     (c_wdata),
        .c_raddr     (ed_c_raddr),
        .spawn_x     (ed_spawn_x),
        .spawn_y     (ed_spawn_y),
        .spawn_valid (ed_spawn),
        .ok_pulse    (ed_ok),
        .fail_pulse  (ed_fail)
    );

    // ---------------- snake core ---------------------------------------
    wire mv_up = (state == 3'd1) && !loading && dir_up;
    wire mv_dn = (state == 3'd1) && !loading && dir_dn;
    wire mv_lf = (state == 3'd1) && !loading && dir_lf;
    wire mv_rt = (state == 3'd1) && !loading && dir_rt;

    apple_core u_core(
        .clk        (clk25),
        .rst        (rst | core_rst),
        .start      (core_start),
        .mv_up_s    (mv_up),
        .mv_dn_s    (mv_dn),
        .mv_lf_s    (mv_lf),
        .mv_rt_s    (mv_rt),
        .hdr_hx     (l_hdr_hx),
        .hdr_hy     (l_hdr_hy),
        .rd_addr    (core_raddr),
        .rd_data    (terr_logic),
        .wr_en      (core_we),
        .wr_addr    (core_waddr),
        .wr_data    (core_wdata),
        .snake_flat (snake_flat),
        .len        (snake_len),
        .apples     (apples),
        .head_x     (head_x),
        .head_y     (head_y),
        .win_pulse  (core_win),
        .death_pulse(core_death)
    );

    // ---------------- music / audio -------------------------------------
    // BGM: single-voice square wave on Buzz_out / B6 (SEL=10 mode, BZ1
    // jumper 2-3 = 2 W speaker). song_rom is an altsyncram initialized
    // from quartus/mif/song_rom.mif (8192 x 14, 4 songs x 2048 entries).
    // song_sel: 0 menu/editor, 1 game/pause, 2 win, 3 death.
    reg [1:0] song_sel;
    always @(*) begin
        case (state)
            3'd1, 3'd2: song_sel = 2'd1;   // PLAY / PAUSE
            3'd4:       song_sel = 2'd3;   // DEATH
            3'd5:       song_sel = 2'd2;   // WIN
            default:    song_sel = 2'd0;   // MENU / EDIT
        endcase
    end

    bgm_player u_bgm(
        .clk      (clk25),
        .rst      (rst),
        .song_sel (song_sel),
        .audio    (audio)
    );

    // ---------------- displays -----------------------------------------
    seg7_ctrl u_seg(
        .clk           (clk25),
        .rst           (rst),
        .state         (state),
        .level_active  (level_active),
        .custom_active (custom_active),
        .lv_num        (lv_num),
        .edit_mode     (edit_mode),
        .edit_bad      (edit_bad),
        .tool          (ed_tool),
        .invalid_sel   (invalid_sel),
        .score         (apples),
        .seg           (seg),
        .dig           (dig)
    );

    led_ctrl u_led(
        .clk   (clk25),
        .rst   (rst),
        .state (state),
        .led   (led)
    );

    vga_ctrl u_vga(
        .clk         (clk25),
        .rst         (rst),
        .state       (state),
        .edit_mode   (edit_mode),
        .cx          (ed_cx),
        .cy          (ed_cy),
        .tool        (ed_tool),
        .snake_flat  (snake_flat),
        .len         (snake_len),
        .spawn_x     (ed_spawn_x),
        .spawn_y     (ed_spawn_y),
        .spawn_valid (ed_spawn),
        .rb          (vga_raddr),
        .terr        (terr_vga),
        .r           (r),
        .g           (g),
        .b           (b),
        .hsyncb      (hsync),
        .vsyncb      (vsync)
    );

endmodule
`endif
