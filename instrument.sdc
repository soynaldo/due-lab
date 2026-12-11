create_clock -name clk_100 -period 10.000 [get_ports {clk_100}]
# ui_div[1] is a real /4 clock routed by Quartus as a clock, not a timing exception.
create_generated_clock -name ui_clk -source [get_ports {clk_100}] -divide_by 4 [get_registers {ui_div[1]}]
derive_clock_uncertainty
set_false_path -to [get_ports {vga_* dac0_* dac1_* touch_tx sd_sck sd_cmd sd_dat3 diag_tx}]
# Solo hasta primer FF sincronizador, conservar tiempo entre etapas CDC.
set_false_path -from [get_ports {touch_rx sd_dat0 diag_rx}] -to [get_registers {*|r1}]
