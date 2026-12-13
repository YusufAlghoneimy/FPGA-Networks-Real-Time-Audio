create_clock -name clk -period 20.000 [get_ports clk]
derive_clock_uncertainty
set_false_path -from [get_ports {rst_n spi_sclk spi_mosi spi_cs_n}]
set_false_path -to   [all_outputs]
