// =====================================================================
// bgm_player.v -- single-voice square-wave music player (SEL=10 mode,
// audio out on Buzz_out / B6, BZ1 jumper 2-3 selects the 2 W speaker).
// 25 MHz clock.  A note lasts dur * 10 ms; the tone is a 50 % duty
// square wave whose half period comes from a 63-entry pitch table
// (pitch 1..63 = MIDI 39..101 = D#2..F7; pitch 0 = rest/silence).
// Songs (song_sel): 0 = menu loop, 1 = game loop, 2 = win jingle,
//                   3 = death jingle.  A song change restarts playback.
// Song data lives in rtl/song_rom.v (MIF quartus/mif/song_rom.mif,
// 8192 x 14 bit = 4 songs x 2048 entries; built by tools/midi2song.py).
// =====================================================================
`ifndef BGM_PLAYER_V
`define BGM_PLAYER_V

module bgm_player(
    input  wire        clk,
    input  wire        rst,
    input  wire [1:0]  song_sel,
    output wire        audio
);

    localparam [17:0] TICK = 18'd249_999;   // 10 ms @ 25 MHz

    reg [1:0]  cur;
    reg [10:0] idx;
    reg [7:0]  note_left;
    reg [17:0] half;
    reg [17:0] tone_cnt;
    reg        tone;
    reg [17:0] tick_cnt;
    wire       tick = (tick_cnt == TICK);

    // song change: fire a "tick" two clocks later so the first note of the
    // new song starts right away instead of waiting for the next 10 ms tick
    always @(posedge clk) begin
        if (rst) tick_cnt <= 18'd0;
        else if (song_sel != cur) tick_cnt <= TICK - 18'd2;
        else if (tick) tick_cnt <= 18'd0;
        else tick_cnt <= tick_cnt + 18'd1;
    end

    wire [13:0] rom_word;
    wire [5:0]  pitch = rom_word[13:8];
    wire [7:0]  dur   = rom_word[7:0];

    song_rom u_song(
        .clock (clk),
        .addr  ({cur, idx}),
        .data  (rom_word)
    );

    // ---------------- note sequencer + tone generator -------------------
    always @(posedge clk) begin
        if (rst) begin
            cur       <= 2'd0;
            idx       <= 11'd0;
            note_left <= 8'd0;
            half      <= 18'd0;
            tone_cnt  <= 18'd0;
            tone      <= 1'b0;
        end else begin
            if (tick) begin
                if (note_left == 8'd0) begin
                    if (dur == 8'd0) begin
                        if (cur == 2'd0 || cur == 2'd1) begin
                            idx       <= 11'd0;  // loop the menu/game songs
                            note_left <= 8'd0;
                        end else begin
                            half <= 18'd0;       // jingle finished: silence
                        end
                    end else begin
                        half      <= half_period(pitch);
                        note_left <= dur - 8'd1;   // exact dur*10 ms per entry
                        idx       <= (idx == 11'd2047) ? 11'd0 : idx + 11'd1;
                    end
                end else begin
                    note_left <= note_left - 8'd1;
                end
            end
            // ---------------- tone generator ----------------------------
            if (half != 18'd0) begin
                if (tone_cnt >= half) begin
                    tone_cnt <= 18'd0;
                    tone     <= ~tone;
                end else begin
                    tone_cnt <= tone_cnt + 18'd1;
                end
            end else begin
                tone_cnt <= 18'd0;
                tone     <= 1'b0;
            end
            // song change: restart from the first entry and go silent;
            // this block comes last so it overrides the two blocks above
            if (song_sel != cur) begin
                cur       <= song_sel;
                idx       <= 11'd0;
                note_left <= 8'd0;
                half      <= 18'd0;
                tone_cnt  <= 18'd0;
                tone      <= 1'b0;
            end
        end
    end

    assign audio = tone;

    // ---------------- pitch table (25 MHz) ------------------------------
    // half period = 12_500_000 / f; 0 = rest / silence
    function [17:0] half_period;
        input [5:0] p;
        begin
            case (p)
                6'd1:  half_period = 18'd160706;   // D#2  77.8 Hz
                6'd2:  half_period = 18'd151686;   // E2  82.4 Hz
                6'd3:  half_period = 18'd143173;   // F2  87.3 Hz
                6'd4:  half_period = 18'd135137;   // F#2  92.5 Hz
                6'd5:  half_period = 18'd127553;   // G2  98.0 Hz
                6'd6:  half_period = 18'd120394;   // G#2  103.8 Hz
                6'd7:  half_period = 18'd113636;   // A2  110.0 Hz
                6'd8:  half_period = 18'd107258;   // A#2  116.5 Hz
                6'd9:  half_period = 18'd101238;   // B2  123.5 Hz
                6'd10: half_period = 18'd95556;    // C3  130.8 Hz
                6'd11: half_period = 18'd90193;    // C#3  138.6 Hz
                6'd12: half_period = 18'd85131;    // D3  146.8 Hz
                6'd13: half_period = 18'd80353;    // D#3  155.6 Hz
                6'd14: half_period = 18'd75843;    // E3  164.8 Hz
                6'd15: half_period = 18'd71586;    // F3  174.6 Hz
                6'd16: half_period = 18'd67569;    // F#3  185.0 Hz
                6'd17: half_period = 18'd63776;    // G3  196.0 Hz
                6'd18: half_period = 18'd60197;    // G#3  207.7 Hz
                6'd19: half_period = 18'd56818;    // A3  220.0 Hz
                6'd20: half_period = 18'd53629;    // A#3  233.1 Hz
                6'd21: half_period = 18'd50619;    // B3  246.9 Hz
                6'd22: half_period = 18'd47778;    // C4  261.6 Hz
                6'd23: half_period = 18'd45097;    // C#4  277.2 Hz
                6'd24: half_period = 18'd42566;    // D4  293.7 Hz
                6'd25: half_period = 18'd40177;    // D#4  311.1 Hz
                6'd26: half_period = 18'd37922;    // E4  329.6 Hz
                6'd27: half_period = 18'd35793;    // F4  349.2 Hz
                6'd28: half_period = 18'd33784;    // F#4  370.0 Hz
                6'd29: half_period = 18'd31888;    // G4  392.0 Hz
                6'd30: half_period = 18'd30098;    // G#4  415.3 Hz
                6'd31: half_period = 18'd28409;    // A4  440.0 Hz
                6'd32: half_period = 18'd26815;    // A#4  466.2 Hz
                6'd33: half_period = 18'd25310;    // B4  493.9 Hz
                6'd34: half_period = 18'd23889;    // C5  523.3 Hz
                6'd35: half_period = 18'd22548;    // C#5  554.4 Hz
                6'd36: half_period = 18'd21283;    // D5  587.3 Hz
                6'd37: half_period = 18'd20088;    // D#5  622.3 Hz
                6'd38: half_period = 18'd18961;    // E5  659.3 Hz
                6'd39: half_period = 18'd17897;    // F5  698.5 Hz
                6'd40: half_period = 18'd16892;    // F#5  740.0 Hz
                6'd41: half_period = 18'd15944;    // G5  784.0 Hz
                6'd42: half_period = 18'd15049;    // G#5  830.6 Hz
                6'd43: half_period = 18'd14205;    // A5  880.0 Hz
                6'd44: half_period = 18'd13407;    // A#5  932.3 Hz
                6'd45: half_period = 18'd12655;    // B5  987.8 Hz
                6'd46: half_period = 18'd11945;    // C6  1046.5 Hz
                6'd47: half_period = 18'd11274;    // C#6  1108.7 Hz
                6'd48: half_period = 18'd10641;    // D6  1174.7 Hz
                6'd49: half_period = 18'd10044;    // D#6  1244.5 Hz
                6'd50: half_period = 18'd9480;     // E6  1318.5 Hz
                6'd51: half_period = 18'd8948;     // F6  1396.9 Hz
                6'd52: half_period = 18'd8446;     // F#6  1480.0 Hz
                6'd53: half_period = 18'd7972;     // G6  1568.0 Hz
                6'd54: half_period = 18'd7525;     // G#6  1661.2 Hz
                6'd55: half_period = 18'd7102;     // A6  1760.0 Hz
                6'd56: half_period = 18'd6704;     // A#6  1864.7 Hz
                6'd57: half_period = 18'd6327;     // B6  1975.5 Hz
                6'd58: half_period = 18'd5972;     // C7  2093.0 Hz
                6'd59: half_period = 18'd5637;     // C#7  2217.5 Hz
                6'd60: half_period = 18'd5321;     // D7  2349.3 Hz
                6'd61: half_period = 18'd5022;     // D#7  2489.0 Hz
                6'd62: half_period = 18'd4740;     // E7  2637.0 Hz
                6'd63: half_period = 18'd4474;     // F7  2793.8 Hz
                default: half_period = 18'd0;
            endcase
        end
    endfunction

endmodule
`endif
