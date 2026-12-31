# ============================================================================
# run_tb_ui.do -- compile + run the three UI self-checking testbenches
#
# Target : ModelSim-Altera 6.x / Quartus II 9.0 (Verilog-2001)
# Usage  : ModelSim transcript:
#              cd <project>/sim
#              do run_tb_ui.do
#          or command line:
#              vsim -c -do run_tb_ui.do
#
# The ROM/RAM modules are MegaWizard altsyncram blocks: ModelSim-Altera ships
# the altera_mf library, and altsyncram reads its init_file relative to the
# working directory, so the MIFs are copied to ./mif/ first.
#
# Each vsim runs one TB to completion and quits.  Every TB prints
# "[PASS]/[FAIL]" lines plus a final "RESULT: PASS/FAIL" banner, so the
# transcript is the regression record.
# ============================================================================

file mkdir mif
foreach f [glob -nocomplain ../quartus/mif/*.mif] {
    file copy -force $f mif/
}

vlib work
vmap work work

vlog ../rtl/editor_ctrl.v ../rtl/game_fsm.v ../rtl/vga_ctrl.v \
     ../rtl/text_rom.v ../rtl/sprite_rom.v \
     tb_editor_ctrl.v tb_game_fsm.v tb_vga_ctrl.v

# ctrl-c'ed incomplete assignment warnings are noise for this TB set
set NumericStdNoWarnings 1
set StdArithNoWarnings 1

# ----------------------------------------------------------------------------
# editor_ctrl: default state, cursor/tool, placement, spawn, F3 clear,
#              F4 validate/save + illegal maps
# ----------------------------------------------------------------------------
echo "=== tb_editor_ctrl ==="
vsim -L altera_mf -c tb_editor_ctrl -do "run -all; quit"

# ----------------------------------------------------------------------------
# game_fsm: menu/play/pause/edit/death/win, loader handshake, F5 abandon,
#           auto-advance hold counter (force shortcut)
# ----------------------------------------------------------------------------
echo "=== tb_game_fsm ==="
vsim -L altera_mf -c tb_game_fsm -do "run -all; quit"

# ----------------------------------------------------------------------------
# vga_ctrl: one complete 800x525 frame of timing + rgb, counter wrap,
#           snake/spawn/cursor/terrain colours at known pixels
# ----------------------------------------------------------------------------
echo "=== tb_vga_ctrl ==="
vsim -L altera_mf -c tb_vga_ctrl -do "run -all; quit"

echo "=== all UI testbenches done ==="
quit -f
