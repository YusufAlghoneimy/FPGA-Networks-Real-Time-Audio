# Link and laptop output: the working system

This folder holds the complete system that was tested on real hardware: two
RZ-EasyFPGA A2.2 boards (Cyclone IV E, EP4CE6E22C8), an INMP441 microphone and a
CP2102 USB to TTL serial adapter that carries the audio into a laptop.

FPGA 1 records the microphone and sends the audio to FPGA 2 over a three wire SPI
link, in packets protected by a CRC32 check. FPGA 2 checks every packet, buffers
the audio, hides lost packets, and sends the audio out of one pin as serial data.
The CP2102 turns that serial data into USB, and `pc/fpga_audio_player.py` plays it
on the laptop.

The earlier DE10-Lite version of this part (115200 baud, 8 bit audio) was replaced
by this one, which runs at 921600 baud with 14 bit audio on the Cyclone IV boards.

## Folders

| Folder | What it holds |
|---|---|
| `rz_fpga1_tx` | Quartus project for FPGA 1, the microphone side (top: `rz_tx_top`) |
| `rz_fpga2_rx_uart` | Quartus project for FPGA 2, the receiver with the serial output (top: `rz_rx_uart_top`) |
| `rtl` | Verilog for both boards. Both projects read their sources from here |
| `sim` | `tb_rz_uart.v`: both boards, the mic and the CP2102 together, checks every sample |
| `pc` | `fpga_audio_player.py`, the laptop player, and its `requirements.txt` |
| `docs` | Wiring diagram (PNG and PDF) and the script that draws it |
| `bitstreams` | `rz_tx.sof` and `rz_rx_uart.sof`, built in Quartus Prime Lite 25.1 from this code |

## Wiring

Everything uses header P1 on both boards.

| From | To |
|---|---|
| FPGA 1 P1-23, P1-25, P1-27 | FPGA 2 P1-23, P1-25, P1-27 (SCLK, MOSI, CS) |
| FPGA 1 P1-2 | FPGA 2 P1-2 (common ground) |
| FPGA 1 P1-24, P1-26, P1-28 | INMP441 SCK, WS, SD |
| FPGA 1 P1-35 (3.3 V), P1-1 (GND) | INMP441 VDD, GND. INMP441 L/R goes to GND |
| FPGA 2 P1-30 | CP2102 RXD |
| FPGA 2 P1-1 | CP2102 GND |

Do not connect the CP2102 +5V or 3V3 pins: the CP2102 is powered by the laptop's
USB port and only its RXD and GND are wired to the board.

![Wiring](docs/wiring_uart.png)

## Status LEDs

The LEDs on the RZ board light when their pin is low.

| Board | LED1 | LED2 | LED3 | LED4 |
|---|---|---|---|---|
| FPGA 1 | mic samples lost | SPI link could not keep up | off | off |
| FPGA 2 | playing | corrupted packet seen | lost packet seen | buffer ran dry or overflowed |

In normal use only LED1 on FPGA 2 is lit.

## Serial format

921600 baud, 8 data bits, no parity, 1 stop bit. FPGA 2 averages every two
samples, giving 24414 samples per second, multiplies by 8 with clipping and keeps
the top 14 bits. Each sample is two bytes, `1 s13..s7` then `0 s6..s0`. The top bit
of each byte tells the laptop which byte starts a sample.

## Running it

1. Program FPGA 2 with `bitstreams/rz_rx_uart.sof`, then FPGA 1 with
   `bitstreams/rz_tx.sof`, then press RESET on FPGA 2. To rebuild, open
   `rz_fpga1_tx/rz_tx.qpf` and `rz_fpga2_rx_uart/rz_rx_uart.qpf` in Quartus and compile.
2. Plug the CP2102 into the laptop.
3. On the laptop: `pip install -r pc/requirements.txt`, then `python pc/fpga_audio_player.py`.
4. Stay quiet during the two calibration beeps, then talk into the microphone.
   The script prints about 24414 samples per second and a loudness bar.

### Laptop player options

| Option | Meaning |
|---|---|
| `--port COM5` | Pick the serial port by hand (otherwise the CP210x is found automatically) |
| `--gain 1` | Volume (1 = as sent) |
| `--gate 0.02` | Noise gate: anything quieter is muted (0 turns it off) |
| `--lowcut 150` | Removes hum and rumble below this frequency in Hz (0 turns it off) |
| `--out jack` | `jack` = headphone jack, `laptop` = built in speakers, or a number from `--list` |
| `--wav out.wav` | Also saves what you hear to a WAV file |
| `--echo 1.5` | How strictly echo is suppressed |
| `--noecho`, `--noguard` | Turn off the echo suppressor or the howl guard |
| `--list` | Show the serial ports and audio outputs, then exit |

Keys while it runs: J (jack), L (laptop speakers), + and - (volume), C (measure
the echo again), Q (quit).

## Results

Quartus Prime Lite 25.1, both designs meet timing at 50 MHz.

| Design | Logic elements | Registers | Memory bits | Pins |
|---|---|---|---|---|
| FPGA 1 (`rz_tx`) | 491 of 6,272 (8%) | 349 | 6,144 | 12 |
| FPGA 2 (`rz_rx_uart`) | 1,218 of 6,272 (19%) | 759 | 27,456 | 13 |

Simulation `tb_rz_uart` (60 ms, FPGA 1 clock 100 ppm fast): 2521 samples played
in order, 0 bad, 0 silent; 1464 serial samples received with 0 framing errors and
0 mismatches against the audio stream, at 24400 samples per second.

To run it with Icarus Verilog, from this folder:

```
iverilog -g2012 -o tb_rz_uart.vvp sim/tb_rz_uart.v rtl/*.v
vvp -n tb_rz_uart.vvp
```
