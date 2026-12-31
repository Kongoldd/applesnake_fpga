# run_tb_storage.do -- ModelSim batch run of the storage testbenches
# Usage (from the sim/ directory):  vsim -c -do run_tb_storage.do
# Quartus 9.0 / ModelSim-Altera 6.5x, Verilog-2001.
#
# terrain_ram / custom_ram are MegaWizard altsyncram blocks: ModelSim-Altera
# ships the altera_mf library, and altsyncram reads its init_file relative to
# the working directory, so the MIFs are copied to ./mif/ first.

file mkdir mif
foreach f [glob -nocomplain ../quartus/mif/*.mif] {
    file copy -force $f mif/
}

vlib work
vlog -work work ../rtl/terrain_ram.v ../rtl/level_loader.v ../rtl/custom_ram.v \
     tb_terrain_ram.v tb_level_loader.v tb_custom_ram.v

vsim -L altera_mf -c -do "run -all; quit -f" tb_terrain_ram
vsim -L altera_mf -c -do "run -all; quit -f" tb_level_loader
vsim -L altera_mf -c -do "run -all; quit -f" tb_custom_ram
