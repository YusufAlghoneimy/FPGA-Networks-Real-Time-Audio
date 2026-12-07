# FPGA 2, output side

Everything on FPGA 2 after the link: the jitter buffer, playback with clock drift
control, and I2S output to the PCM5102A DAC.

## Files

| File | What it does |
|---|---|
| rtl/sync_fifo.v | Jitter buffer, 1024 samples (shared with FPGA 1, same file) |
| rtl/rx_playback.v | Starts playback at 360 samples, keeps the buffer near 300 by steering the clock |
| rtl/i2s_clkgen_nco.v | Steerable I2S clock: BCK 3.125 MHz, LCK 48.83 kHz |
| rtl/i2s_tx.v | Sends each 24 bit sample to the DAC on both channels |
| rtl/reset_sync.v | Clean reset from KEY0 (shared) |
| rtl/rx_board_spi.v | FPGA 2 top level that joins the link and this part |
| rtl/dac_test_top.v | Board test: steady 763 Hz tone into the DAC, no link needed |
| rtl/i2s_clkgen.v | Fixed I2S clock used by the tone test (same file as FPGA 1) |

The full top rx_board_spi.v also needs the link files: spi_slave.v, spi_pkt_parser.v, crc32_eth.v.

## Handoff from the link

The packet parser writes samples into the jitter buffer:
smp_wdata [23:0], smp_winc (one clock per sample), smp_wfull (buffer full).

## Pins (DE10-Lite GPIO header)

| Header pin | FPGA pin | DAC pin |
|---|---|---|
| 31 | AA7 | BCK |
| 33 | AA6 | LCK |
| 35 | AA5 | DIN |
| 11 | 5 V | VIN |
| 30 | GND | GND |
| 29 | 3.3 V | XSMT |

SCK, FLT, DEMP and FMT on the DAC go to GND.

LEDs on the full design: LEDR0 playing, LEDR1 corrupted packet, LEDR2 lost packet, LEDR3 buffer problem.

## Run the tests in ModelSim

```
cd <this folder>/sim
vlib work
vlog ../rtl/reset_sync.v ../rtl/sync_fifo.v ../rtl/i2s_clkgen.v ../rtl/i2s_clkgen_nco.v ../rtl/i2s_tx.v ../rtl/rx_playback.v ../rtl/dac_test_top.v *.v
vsim -onfinish stop work.tb_i2s_tx
run -all
```

Repeat with tb_sync_fifo, tb_playback (takes about 2 minutes) and tb_dac_test.
rx_board_spi.v is left out of that vlog line because it needs the link files too.

## Tone test on the board

Open quartus/fpga2_dactest/dac_test.qpf, compile, and program dac_test.sof.
A clean steady beep from the speaker means the DAC, its wiring and the 48.83 kHz rate all work.
