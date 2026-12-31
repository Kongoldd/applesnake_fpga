# run_tb_core.do -- ModelSim batch run of the game-core testbench
# Usage (from the sim/ directory):  vsim -c -do run_tb_core.do
# Quartus 9.0 / ModelSim-Altera 6.5x, Verilog-2001.

vlib work
vlog -work work ../rtl/apple_core.v ../rtl/terrain_ram.v tb_apple_core.v

vsim -c -do "run -all; quit -f" tb_apple_core
