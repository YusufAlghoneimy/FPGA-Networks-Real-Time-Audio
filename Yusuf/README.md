# FPGA 1, microphone input side

Reads the INMP441 I2S microphone on FPGA 1 and hands the samples to the link.

## Files

| File | What it does |
|---|---|
| rtl/i2s_clkgen.v | I2S clock for the mic: SCK 3.125 MHz, WS 48.83 kHz (50 MHz / 1024) |
| rtl/i2s_rx.v | Reads each 24 bit sample from the mic, left channel only |
| rtl/sync_fifo.v | Holds the samples until the packet builder takes them |
| rtl/reset_sync.v | Clean reset from the RESET button |
| rtl/mic_test_top.v | Board test from the first build: mic into an LED loudness bar, no link needed |

The full FPGA 1 design that uses these files is `rz_tx_top.v` in `Aliaa&Zeinab/rtl`,
built by the Quartus project `Aliaa&Zeinab/rz_fpga1_tx`.

## Pins (RZ-EasyFPGA A2.2, header P1)

| Header pin | FPGA pin | Mic pin |
|---|---|---|
| P1-24 | PIN_141 | SCK |
| P1-26 | PIN_143 | WS |
| P1-28 | PIN_1 | SD (weak pull-up on) |
| P1-35 | 3.3 V | VDD |
| P1-1 | GND | GND and L/R |

L/R tied to GND makes the mic send on the left channel. On the full design, LED1
on FPGA 1 lights if mic samples are ever lost, so it should stay off.

## Tests

| Testbench | Checks |
|---|---|
| sim/tb_i2s_clkgen.v | clock timing over 5 frames |
| sim/tb_i2s_rx.v | 20 samples read back correctly |
| sim/tb_sync_fifo.v | 1484 words with no loss or reordering |
| sim/tb_mic_test.v | loudness bar and FIFO path |

With Icarus Verilog, from this folder:

```
iverilog -g2012 -o tb.vvp sim/tb_mic_test.v rtl/*.v
vvp -n tb.vvp
```

`mic_test_top.v` was written for the ten LEDs of the DE10-Lite. On the RZ board the
mic is checked through the full system instead.
