# FPGA 2, audio output side

Everything on FPGA 2 after the link: the jitter buffer, playback that follows the
sender's clock, and the I2S output for a PCM5102A DAC.

In the working system the laptop is the speaker: FPGA 2 also sends the same audio
out as serial data through the CP2102 (see `Aliaa&Zeinab`). The DAC output is still
driven on the pins below, so a PCM5102A can be plugged in as a second, optional
output without changing the design.

## Files

| File | What it does |
|---|---|
| rtl/sync_fifo.v | Jitter buffer, 1024 samples (same file as FPGA 1) |
| rtl/rx_playback.v | Starts playback at 360 samples and keeps the buffer near 300 by steering the clock |
| rtl/i2s_clkgen_nco.v | Steerable I2S clock: BCK 3.125 MHz, LCK 48.83 kHz |
| rtl/i2s_tx.v | Sends each 24 bit sample to the DAC on both channels |
| rtl/reset_sync.v | Clean reset from the RESET button (shared) |
| rtl/rx_board_spi.v | FPGA 2 core that joins the link and this part |
| rtl/dac_test_top.v | Board test: steady 763 Hz tone into the DAC, no link needed |
| rtl/i2s_clkgen.v | Fixed I2S clock used by the tone test (same file as FPGA 1) |

`rx_board_spi.v` also needs the link files (`spi_slave.v`, `spi_pkt_parser.v`,
`crc32_eth.v`), which are in `Aliaa&Zeinab/rtl` together with the full board top
`rz_rx_uart_top.v`.

## Pins (RZ-EasyFPGA A2.2, header P1)

| Header pin | FPGA pin | DAC pin |
|---|---|---|
| P1-24 | PIN_141 | BCK |
| P1-26 | PIN_143 | LCK |
| P1-28 | PIN_1 | DIN |
| P1-35 | 3.3 V | VIN and XSMT |
| P1-2 | GND | GND |

SCK, FLT, DEMP and FMT on the DAC go to GND. The DAC lines use the lowest drive
current (4 mA) to stop ringing on the jumper wires.

## Tests

| Testbench | Checks |
|---|---|
| sim/tb_i2s_tx.v | 16 samples come out correctly on both channels |
| sim/tb_sync_fifo.v | 1484 words with no loss or reordering |
| sim/tb_playback.v | playback follows a sender whose clock is off, with no gaps (about 2 minutes) |
| sim/tb_dac_test.v | the tone test sends the sine table in order |

With Icarus Verilog, from this folder:

```
iverilog -g2012 -o tb.vvp sim/tb_dac_test.v rtl/reset_sync.v rtl/sync_fifo.v rtl/i2s_clkgen.v rtl/i2s_clkgen_nco.v rtl/i2s_tx.v rtl/rx_playback.v rtl/dac_test_top.v
vvp -n tb.vvp
```

Change the testbench name for the others. In ModelSim, compile the same files
with `vlog` and run the testbench with `vsim`.

## Tone test on the board

Open `quartus/rz_dac_test/dac_test.qpf` in Quartus, compile, and program
`dac_test.sof`. LED1 blinks while it runs. A clean steady tone from the speaker
means the DAC, its wiring and the 48.83 kHz rate all work.
