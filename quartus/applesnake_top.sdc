# applesnake_top.sdc -- timing constraints, Quartus 9.0 / Cyclone III
# 50 MHz board clock, divided by 2 in fabric -> whole design runs on 25 MHz.

create_clock -name clk50 -period 20.000 [get_ports {clk50}]

create_generated_clock -name clk25 \
    -source [get_ports {clk50}] \
    -divide_by 2 \
    [get_registers {clk25}]

# let TimeQuest derive setup/hold uncertainty (removes clock-transfer warnings)
derive_clock_uncertainty
