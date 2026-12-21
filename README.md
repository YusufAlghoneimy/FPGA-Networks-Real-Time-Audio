<p align="center">
  <img src="assets/banner.png" alt="Real Time Audio Between Two FPGAs: INMP441 microphone, two Cyclone IV boards linked over SPI, CP2102 serial link to a laptop" width="100%">
</p>

<p align="center">
  <img src="https://img.shields.io/badge/Verilog-RTL-A40020?style=for-the-badge" alt="Verilog">
  <img src="https://img.shields.io/badge/Cyclone_IV_E-EP4CE6E22C8-A40020?style=for-the-badge" alt="Cyclone IV E EP4CE6E22C8">
  <img src="https://img.shields.io/badge/Quartus_Prime_Lite-25.1-333333?style=for-the-badge" alt="Quartus Prime Lite 25.1">
  <img src="https://img.shields.io/badge/ModelSim-simulation-333333?style=for-the-badge" alt="ModelSim">
  <img src="https://img.shields.io/badge/Icarus_Verilog-8_testbenches-333333?style=for-the-badge" alt="Icarus Verilog">
  <img src="https://img.shields.io/badge/Python-3-333333?style=for-the-badge" alt="Python 3">
  <img src="https://img.shields.io/badge/CP2102-921600_baud-333333?style=for-the-badge" alt="CP2102 at 921600 baud">
</p>

<p align="center">
  <a href="docs/Real_Time_Audio_Report.pdf"><b>Final report (22 pages)</b></a> &nbsp;·&nbsp;
  <a href="#quick-start"><b>Quick start</b></a> &nbsp;·&nbsp;
  <a href="#the-link-between-the-boards"><b>Packet format</b></a> &nbsp;·&nbsp;
  <a href="#results"><b>Results</b></a> &nbsp;·&nbsp;
  <a href="#repository-map"><b>Repository map</b></a>
</p>

<br>

Two FPGA boards, three jumper wires and a shared ground. The task was to carry live speech from a microphone on one board to the other and play it on a laptop in real time, without gaps or clicks, while treating the wires between the boards as a small network: the audio travels in numbered packets protected by a CRC32 check, and the receiver checks every packet before it uses a single sample.

This repository is the complete record of that system. FPGA 1 reads an INMP441 I2S microphone at 48,828 samples per second, packs 120 samples at a time into 372 byte packets and sends them over SPI. FPGA 2 rejects damaged packets, fills short gaps from lost ones, buffers about 6 ms of audio and steers its playback clock to follow the sender's crystal. The audio then leaves FPGA 2 as serial data, a CP2102 adapter carries it into a laptop over USB, and a Python player cleans it up and plays it. Everything here was simulated as a whole system, built in Quartus for two RZ-EasyFPGA A2.2 boards and tested on the real hardware.

<p align="center">
  <img src="assets/metrics.png" alt="8.3 ms through both FPGAs, 0.998 match on the real boards, 0 errors in full system simulation, 24.4 kHz 14 bit audio to the laptop, 19 % largest chip use" width="100%">
</p>

<p align="center">
  <img src="assets/process.png" alt="Process: 1 capture, 2 packets, 3 link, 4 receive, 5 serial out, 6 play" width="100%">
</p>

## Contents

| | Section | What it covers |
|:-:|:--|:--|
| 1 | [System overview](#system-overview) | The path of the sound and the blocks on each board |
| 2 | [Hardware](#hardware) | The board, the three modules and the wiring |
| 3 | [FPGA 1: the sender](#fpga-1-the-sender) | Microphone input, packet builder, SPI master |
| 4 | [The link between the boards](#the-link-between-the-boards) | Packet format, CRC32, timing |
| 5 | [FPGA 2: the receiver](#fpga-2-the-receiver) | Packet checks, loss concealment, jitter buffer, clock tracking |
| 6 | [Serial link to the laptop](#serial-link-to-the-laptop) | How 24 bit audio fits through a 921600 baud line |
| 7 | [The Python player](#the-python-player) | Filtering, echo suppression and playback on the laptop |
| 8 | [Results](#results) | Chip usage, full system simulation, recorded speech, real boards |
| 9 | [Hardware photos](#hardware-photos) | The setup used for the tests |
| 10 | [Quick start](#quick-start) | Program the boards, run the player, rebuild, simulate |

<br>

## System overview

<p align="center"><img src="assets/figures/signal_chain.jpg" alt="Microphone, FPGA 1, FPGA 2, CP2102, laptop" width="100%"></p>
<p align="center"><sub>The path of the sound, from the microphone to the laptop.</sub></p>

FPGA 1 reads the microphone, groups the samples into packets and sends them over three wires. FPGA 2 checks the packets, buffers the audio and plays it out at a steady rate. Each board runs entirely on its own 50 MHz crystal, so the design never needs a clock crossing FIFO: the receiver deals with the difference between the two crystals by tracking the sender's rate instead.

<p align="center"><img src="assets/figures/block_diagram.png" alt="Block diagram of FPGA 1 and FPGA 2" width="92%"></p>
<p align="center"><sub>Block diagram. The PCM5102A DAC is an optional second output on FPGA 2; the laptop is the main output.</sub></p>

## Hardware

<table>
<tr>
<td width="25%"><img src="assets/figures/rz_easyfpga_a2_2.jpg" alt="RZ-EasyFPGA A2.2 board"></td>
<td width="25%"><img src="assets/figures/inmp441.jpg" alt="INMP441 microphone module"></td>
<td width="25%"><img src="assets/figures/cp2102.jpg" alt="CP2102 USB to TTL adapter"></td>
<td width="25%"><img src="assets/figures/pcm5102a.jpg" alt="PCM5102A DAC module"></td>
</tr>
<tr>
<td valign="top"><sub><b>RZ-EasyFPGA A2.2</b> × 2<br>Cyclone IV E EP4CE6E22C8, 6,272 logic elements, 50 MHz crystal. FPGA 1 sends, FPGA 2 receives.</sub></td>
<td valign="top"><sub><b>INMP441</b><br>Digital MEMS microphone, 24 bit I2S, 3.3 V. L/R tied to ground, so it uses the left channel.</sub></td>
<td valign="top"><sub><b>CP2102</b><br>USB to TTL adapter. Turns the 3.3 V serial output of FPGA 2 into a COM port on the laptop. Only RXD and GND are wired.</sub></td>
<td valign="top"><sub><b>PCM5102A</b> (optional)<br>I2S DAC. FPGA 2 still drives its pins, so headphones can be connected directly, but the system does not need it.</sub></td>
</tr>
</table>

| Board item | Value |
|:--|:--|
| FPGA | Altera Cyclone IV E, EP4CE6E22C8 |
| Clock and reset | 50 MHz crystal on PIN_23, RESET key on PIN_25 |
| LEDs | 4 user LEDs on PIN_87, 86, 85, 84, lit when the pin is low |
| Connections | Everything on header P1 |
| Tools | Quartus Prime Lite 25.1, programmed over JTAG |

The university moved from the DE10-Lite to the RZ-EasyFPGA A2.2, so the design was ported to this board. Only the top level files changed: the LEDs are inverted because they light on a low pin.

### Wiring

<table>
<tr>
<td width="52%"><img src="assets/figures/wiring.png" alt="Wiring of both boards, the INMP441 and the CP2102"></td>
<td width="48%" valign="top">

| From | To |
|:--|:--|
| FPGA 1 P1-23, 25, 27 | FPGA 2 P1-23, 25, 27 (SCLK, MOSI, CS) |
| FPGA 1 P1-2 | FPGA 2 P1-2 (common ground) |
| FPGA 1 P1-24, 26, 28 | INMP441 SCK, WS, SD |
| FPGA 1 P1-35, P1-1 | INMP441 VDD (3.3 V), GND |
| INMP441 L/R | GND |
| FPGA 2 P1-30 | CP2102 RXD |
| FPGA 2 P1-1 | CP2102 GND |

The CP2102 +5V and 3V3 pins stay unconnected: the adapter is powered by the laptop's USB port.

</td>
</tr>
</table>

<details>
<summary><b>FPGA pin assignments</b></summary>
<br>

| Signal | FPGA 1 | FPGA 2 | Header |
|:--|:-:|:-:|:-:|
| SPI SCLK | PIN_138 (out) | PIN_138 (in) | P1-23 |
| SPI MOSI | PIN_142 (out) | PIN_142 (in) | P1-25 |
| SPI CS | PIN_144 (out) | PIN_144 (in, weak pull up) | P1-27 |
| Microphone SCK / DAC BCK | PIN_141 | PIN_141 | P1-24 |
| Microphone WS / DAC LCK | PIN_143 | PIN_143 | P1-26 |
| Microphone SD / DAC DIN | PIN_1 (in, weak pull up) | PIN_1 (out) | P1-28 |
| Serial out to the CP2102 | | PIN_3 | P1-30 |

The DAC lines on FPGA 2 use the lowest drive current (4 mA) to stop ringing on the jumper wires. All assignments are in [`quartus/fpga1_tx/rz_tx.qsf`](quartus/fpga1_tx/rz_tx.qsf) and [`quartus/fpga2_rx/rz_rx_uart.qsf`](quartus/fpga2_rx/rz_rx_uart.qsf).
</details>

## FPGA 1: the sender

The microphone gets its I2S clocks from FPGA 1: SCK at 3.125 MHz and WS at 48,828 Hz, both divided from the 50 MHz crystal (50 MHz / 1024 per sample). Each 24 bit sample lands in a FIFO. As soon as 120 samples are waiting, the packet builder streams one packet through the SPI master, computing the CRC32 on the fly as the bytes go out.

| File | Role |
|:--|:--|
| [`rz_tx_top.v`](rtl/fpga1_tx/rz_tx_top.v) | Board top level: pins and active low LEDs |
| [`tx_board_spi.v`](rtl/fpga1_tx/tx_board_spi.v) | Connects microphone, FIFO, packet builder and SPI master |
| [`i2s_clkgen.v`](rtl/common/i2s_clkgen.v) | SCK 3.125 MHz and WS 48.828 kHz, plus edge strobes for the logic |
| [`i2s_rx.v`](rtl/fpga1_tx/i2s_rx.v) | Reads each 24 bit left channel sample from the INMP441 |
| [`sync_fifo.v`](rtl/common/sync_fifo.v) | Holds samples until the packet builder takes them |
| [`spi_pkt_builder.v`](rtl/fpga1_tx/spi_pkt_builder.v) | Builds the 372 byte packet with header, sequence number and CRC32 |
| [`crc32_eth.v`](rtl/common/crc32_eth.v) | Ethernet CRC32, one byte per clock |
| [`spi_master.v`](rtl/fpga1_tx/spi_master.v) | SPI mode 0 at 3.125 MHz, CS held low for the whole packet |

Every module runs on the 50 MHz clock and uses enable strobes rather than derived clocks, which keeps the timing analysis simple and the design portable between boards.

## The link between the boards

<p align="center"><img src="assets/figures/packet_format.png" alt="Layout of one 372 byte audio packet" width="88%"></p>

| Property | Value |
|:--|:--|
| Packet | "AU", version, sample count, 32 bit sequence number, 120 samples of 3 bytes, CRC32 |
| Size and rate | 372 bytes, one packet every 2.46 ms |
| Line | SPI mode 0, 3.125 MHz, 3 wires plus ground |
| Load | The link is busy about 40 % of the time, so it always keeps up |
| Check | CRC32, the same polynomial Ethernet uses. A good packet leaves the residue 0x2144DF1C |

The sequence number is what turns three wires into a network link: the receiver can tell a damaged packet from a missing one and react differently to each.

## FPGA 2: the receiver

The SPI slave treats SCLK as data, not as a clock. All three link wires are synchronized into FPGA 2's own 50 MHz domain, and a short glitch filter ignores spikes under about 20 ns, so ringing on a jumper wire cannot create a false edge. A packet is only accepted after a real CS falling edge, so a board that comes out of reset in the middle of a packet simply skips it.

- **Checking.** The header, version, count, length and CRC are all checked. Samples wait in a holding memory and enter the jitter buffer only if the whole packet is correct.
- **Loss concealment.** If the sequence number shows that one or two packets are missing, the next good packet is written in their place as well. The buffer keeps its level and the gap is filled with real neighbouring audio instead of silence.
- **Jitter buffer.** Playback starts at 360 samples and holds an average of about 300 (about 6 ms), enough for one lost packet without running dry.
- **Clock tracking.** Once every 120 frames a PI controller compares the buffer level with its target and nudges a phase accumulator clock, so playback follows FPGA 1's crystal. In simulation it settled at 1,090 ppm against a sender running 1,000 ppm fast, with the buffer averaging 302 samples.

| File | Role |
|:--|:--|
| [`rz_rx_uart_top.v`](rtl/fpga2_rx/rz_rx_uart_top.v) | Board top level: receiver, serial output and active low LEDs |
| [`rx_board_spi.v`](rtl/fpga2_rx/rx_board_spi.v) | Connects SPI slave, parser, jitter buffer and playback |
| [`spi_slave.v`](rtl/fpga2_rx/spi_slave.v) | Synchronized SPI receiver with glitch filter and clean packet start |
| [`spi_pkt_parser.v`](rtl/fpga2_rx/spi_pkt_parser.v) | Packet checks, CRC residue, counters and loss concealment |
| [`rx_playback.v`](rtl/fpga2_rx/rx_playback.v) | Reads the jitter buffer and steers the playback rate with a PI loop |
| [`i2s_clkgen_nco.v`](rtl/fpga2_rx/i2s_clkgen_nco.v) | I2S clock with an adjustable rate (32 bit phase accumulator) |
| [`i2s_tx.v`](rtl/fpga2_rx/i2s_tx.v) | I2S output for the optional PCM5102A |
| [`audio_uart_tap.v`](rtl/fpga2_rx/audio_uart_tap.v) | Rebuilds the played samples and sends them to the CP2102 |

### Status LEDs

Each board reports its state on its four LEDs, so a fault can be found without a computer.

| Board | LED1 | LED2 | LED3 | LED4 |
|:--|:--|:--|:--|:--|
| FPGA 1 | Microphone samples lost | SPI link could not keep up | off | off |
| FPGA 2 | Playing | Corrupted packet seen | Lost packet seen | Buffer ran dry or overflowed |

In normal use only LED1 on FPGA 2 is lit. The FPGA 2 fault LEDs stay on until reset, so a loose wire that caused a single error is still visible later.

## Serial link to the laptop

<p align="center"><img src="assets/figures/serial_format.png" alt="Each sample is sent as two bytes" width="88%"></p>

The audio tap listens to the same I2S stream that FPGA 2 plays, so the tested receiver did not change at all.

| Step | Detail |
|:--|:--|
| Line | 921600 baud, 8N1, which carries 92,160 bytes per second |
| Rate | 24 bit audio at 48.8 kHz does not fit, so every two samples are averaged: 24,414 samples per second, which still covers speech |
| Level | The audio is raised 8 times with clipping and the top 14 bits are kept |
| Load | Two bytes per sample is 48,828 bytes per second, about half of the line |
| Framing | The top bit of each byte marks the first byte of a sample, so the laptop finds the sample boundaries even if it starts reading mid stream |

## The Python player

[`pc/fpga_audio_player.py`](pc/fpga_audio_player.py) runs on the laptop. It finds the CP2102 by itself, rebuilds the samples and plays them on the headphone jack or the laptop speakers.

<p align="center"><img src="assets/figures/player_pipeline.png" alt="Steps inside fpga_audio_player.py" width="92%"></p>

- **Read the serial port.** Opens the CP2102 at 921600 baud. If the adapter is unplugged, it waits and reconnects.
- **Rebuild the samples.** Joins each pair of bytes back into one 14 bit sample, using the top bit to stay aligned.
- **Low cut filter and noise gate.** Removes hum and rumble below 150 Hz and mutes the room noise between words.
- **Echo suppressor.** At start it plays two short beeps and measures how long the sound takes to come back through the microphone and how loud it is. After that, sound that is only the echo of what was just played is turned down 26 dB, so it cannot loop.
- **Howl guard.** If a loud sound goes on for more than 1.2 s with no pause, it mutes for 0.8 s and cuts the volume to about a third.
- **Buffer and resample.** Keeps about 80 ms of audio and converts 24,414 to 48,000 samples per second for the sound card. Once a second it prints the sample rate and a level bar.

| Key | Action |
|:-:|:--|
| `J` | Play on the headphone jack |
| `L` | Play on the laptop speakers |
| `+` `-` | Louder, quieter |
| `C` | Measure the echo again |
| `Q` | Quit |

<details>
<summary><b>Command line options</b></summary>
<br>

| Option | Meaning |
|:--|:--|
| `--port COM5` | Choose the serial port by hand |
| `--gain 1` | Volume (1 = as sent) |
| `--gate 0.02` | Noise gate level (0 turns it off) |
| `--lowcut 150` | Low cut frequency in Hz (0 turns it off) |
| `--out jack` | `jack`, `laptop`, or a device number |
| `--wav out.wav` | Also save the audio to a WAV file |
| `--echo 1.5` | How strictly echo is suppressed |
| `--noecho`, `--noguard` | Turn off the echo suppressor or the howl guard |
| `--list` | Show serial ports and audio outputs |

Example: `python pc/fpga_audio_player.py --out laptop --gain 2`
</details>

## Results

### Chip usage and timing

| Quartus Prime Lite 25.1, EP4CE6E22C8 | FPGA 1 | FPGA 2 |
|:--|--:|--:|
| Logic elements | 491 (8 %) | 1,218 (19 %) |
| Registers | 349 | 759 |
| Memory bits | 6,144 | 27,456 |
| Multipliers | 0 | 2 |
| Pins | 12 | 13 |

Both designs meet timing at 50 MHz and use only a small part of the chip.

### Full system simulation

Both boards, the microphone and the CP2102 were simulated together for 60 ms, with FPGA 1's crystal set 100 ppm fast ([`sim/tb_rz_uart.v`](sim/tb_rz_uart.v)).

| Check | Result |
|:--|:--|
| Playback | 2,521 samples played in order, 0 wrong, 0 silent |
| Serial output | 1,464 serial samples, 0 framing errors, 0 mismatches against the DAC stream |
| Serial rate | 24,400 samples per second measured (24,414 expected) |
| LEDs | Only LED1 on FPGA 2 lit, as expected |

### Recorded speech through the same Verilog

To see real speech pass through the design, 0.2 s of speech recorded from the system was turned into a sample file and played into the microphone pin of FPGA 1 in ModelSim. Both complete designs, the same Verilog as on the boards, processed it, and the DAC and serial pins of FPGA 2 were decoded back into sound.

<table>
<tr>
<td width="55%"><img src="assets/figures/modelsim_voice.png" alt="ModelSim: input speech, FPGA 2 DAC output and serial output"></td>
<td width="45%" valign="top">

| Measure | Value |
|:--|:--|
| Speech into FPGA 1 starts, peak | 5.857 ms, 234,346 |
| DAC output starts, peak | 14.201 ms, 234,346 (identical) |
| Delay to the DAC output | **8.344 ms** |
| Delay to the serial output | **8.407 ms** |
| Serial peak (×8 gain removed) | 217,344, raw 1,698 of 8,191, no clipping |

</td>
</tr>
<tr>
<td colspan="2"><sub>Input speech (top), FPGA 2 DAC output (middle) and serial output to the laptop (bottom). The DAC output carries exactly the same samples as the input, only later. The delay is one 120 sample packet (2.46 ms) plus the jitter buffer (about 6 ms). The serial peak is about 7 % lower because FPGA 2 averages every two samples.</sub></td>
</tr>
</table>

### Input against output on the real boards

A known 10 s test sound (a 1 kHz tone, a sweep from 100 Hz to 10 kHz and three beeps) was played from a phone 20 to 30 cm from the microphone. The laptop recorded what FPGA 2 sent, and the recording was aligned with the original file.

<table>
<tr>
<td width="55%"><img src="assets/figures/board_input_vs_output.png" alt="Input file against output received from FPGA 2"></td>
<td width="45%" valign="top">

| Measure | Value |
|:--|:--|
| Shape match in 0.2 s pieces (median) | **0.958** |
| Shape match, 1 kHz tone close up | **0.998** |
| Clipping, gaps in the recording | none, none |

1.000 means identical. The phone and the FPGA run on separate clocks, so they drift a few milliseconds apart over 10 s; matched over the whole file at once the value is 0.251. The weaker output below about 200 Hz and the stronger output around 2 kHz come from the phone speaker, the room and the microphone, not from the FPGA system, as the simulation above shows.

</td>
</tr>
</table>

### Speech received on the laptop

Speech received through both FPGAs was saved with the player's `--wav` option and drawn as a waveform (top) and a spectrogram (bottom, brighter means stronger).

<p align="center"><img src="assets/figures/speech_42s.jpg" alt="42.8 s of speech received through both FPGAs" width="90%"></p>
<p align="center"><sub>42.8 s of speech. The loudest point is about 24 % of full scale and the level is steady, with no clipping or dropouts. The light bands are pauses, where the noise gate turns the background down.</sub></p>

<table>
<tr>
<td width="50%"><img src="assets/figures/speech_3s.jpg" alt="3 s of the same recording"></td>
<td width="50%"><img src="assets/figures/speech_vowel_30ms.png" alt="30 ms of a vowel"></td>
</tr>
<tr>
<td><sub><b>3 s.</b> The harmonics and formants of the voice are clear. Most of the energy sits between 100 Hz and 4.5 kHz; the 12.2 kHz top of the plot is the limit set by the 24,414 samples per second serial rate.</sub></td>
<td><sub><b>30 ms of a vowel.</b> The wave repeats about every 5.6 ms, a voice pitch of about 180 Hz.</sub></td>
</tr>
</table>

**Observations from testing.** With the laptop speakers the microphone hears its own output and an echo builds up, so a headset was used for the tests. A higher software gain also raises the microphone noise; speaking 5 to 10 cm from the microphone gives a louder voice without more noise. The sound reaches the headset about 150 to 200 ms after the direct sound, made up of the link, the player buffer and Windows audio. It can be heard as a repeat, but the recording contains none.

## Hardware photos

<table>
<tr>
<td width="50%"><img src="assets/hardware/two_boards_wired.jpg" alt="The two RZ-EasyFPGA boards wired together"></td>
<td width="50%"><img src="assets/hardware/inmp441_on_fpga1.jpg" alt="The INMP441 microphone on FPGA 1"></td>
</tr>
<tr>
<td align="center"><sub>The two RZ-EasyFPGA boards wired together</sub></td>
<td align="center"><sub>The INMP441 microphone on FPGA 1</sub></td>
</tr>
<tr>
<td width="50%"><img src="assets/hardware/cp2102_to_laptop.jpg" alt="The CP2102 between FPGA 2 and the laptop"></td>
<td width="50%" valign="middle"><img src="assets/hardware/python_player_terminal.png" alt="The laptop running the Python player"></td>
</tr>
<tr>
<td align="center"><sub>The CP2102 between FPGA 2 and the laptop</sub></td>
<td align="center"><sub>The Python player running: about 24,400 samples per second and a level bar each second</sub></td>
</tr>
</table>

## Quick start

**What you need:** two RZ-EasyFPGA A2.2 boards, an INMP441, a CP2102 adapter, jumper wires, Quartus Prime Lite with the USB Blaster driver, and Python 3 on the laptop.

1. Wire the boards as in [the wiring table](#wiring).
2. In the Quartus Programmer, program FPGA 2 with [`bitstreams/rz_rx_uart.sof`](bitstreams/rz_rx_uart.sof), then FPGA 1 with [`bitstreams/rz_tx.sof`](bitstreams/rz_tx.sof), then press RESET on FPGA 2.
3. Plug the CP2102 into the laptop (Silicon Labs CP210x driver).
4. Install the libraries once and start the player:

```bash
git clone https://github.com/YusufAlghoneimy/FPGA-Networks-Real-Time-Audio.git
cd FPGA-Networks-Real-Time-Audio
pip install -r pc/requirements.txt
python pc/fpga_audio_player.py
```

5. Stay quiet during the two calibration beeps, then speak into the microphone. Only LED1 on FPGA 2 should be lit.

### Rebuild in Quartus

Open [`quartus/fpga1_tx/rz_tx.qpf`](quartus/fpga1_tx/rz_tx.qpf) and [`quartus/fpga2_rx/rz_rx_uart.qpf`](quartus/fpga2_rx/rz_rx_uart.qpf) in Quartus Prime Lite and compile. Both projects read their Verilog from [`rtl`](rtl), and the `.sof` files appear in each project's `output_files` folder. [`quartus/dac_test`](quartus/dac_test) builds a 763 Hz tone test that checks a PCM5102A and its wiring on its own, without the link.

### Run the simulations

With [Icarus Verilog](https://steveicarus.github.io/iverilog/) installed, run every testbench from the repository root:

```bash
python sim/run_all.py              # all eight testbenches
python sim/run_all.py tb_rz_uart   # just the full system test
```

| Testbench | What it checks |
|:--|:--|
| `tb_rz_uart` | Both boards, the microphone and the CP2102 together for 60 ms, sender 100 ppm fast |
| `tb_playback` | Playback follows a sender whose clock is 1,000 ppm off, with no gaps |
| `tb_sync_fifo` | 1,484 words through the FIFO with no loss or reordering |
| `tb_i2s_rx` | 20 microphone samples read correctly |
| `tb_i2s_tx` | 16 samples out correctly on both DAC channels |
| `tb_i2s_clkgen` | SCK and WS timing over 5 frames |
| `tb_mic_test` | The microphone loudness test from the first build |
| `tb_dac_test` | The tone test sends its sine table in order |

The same files compile in ModelSim with `vlog` and run with `vsim`.

## Repository map

```
FPGA-Networks-Real-Time-Audio
├── rtl
│   ├── common          reset, FIFO, CRC32 and I2S clock shared by the boards
│   ├── fpga1_tx        sender: microphone input, packet builder, SPI master
│   ├── fpga2_rx        receiver: SPI slave, packet checks, playback, serial output
│   └── tests           stand alone board tests (microphone meter, DAC tone)
├── quartus
│   ├── fpga1_tx        Quartus project for FPGA 1 (top: rz_tx_top)
│   ├── fpga2_rx        Quartus project for FPGA 2 (top: rz_rx_uart_top)
│   └── dac_test        Quartus project for the DAC tone test
├── bitstreams          ready .sof files for both boards
├── sim                 testbenches and run_all.py
├── pc                  fpga_audio_player.py and requirements.txt
├── docs
│   ├── Real_Time_Audio_Report.pdf
│   └── wiring          wiring diagram (PNG, PDF) and the script that draws it
└── assets              images used in this README
```

## Limitations and next steps

- **One direction.** Audio travels from FPGA 1 to FPGA 2 only. A second link in the other direction would make it a full intercom.
- **Short wires.** The SPI link was tested over jumper wires on a bench. A longer cable would need differential signalling or a lower clock.
- **Laptop bandwidth.** The 921600 baud line halves the sample rate to 24,414 per second and keeps 14 bits. A faster serial adapter or USB FIFO chip would carry the full 48.8 kHz, 24 bit stream.
- **No compression.** The audio is sent as raw samples. Compression would let the same link run over slower or wireless connections.
- **Laptop delay.** Most of the 150 to 200 ms heard on the headset comes from the player buffer and Windows audio, not from the FPGAs, which add about 8.3 ms.

## Team

<table>
<tr>
<td width="50%" valign="top">
<b>Yusuf Osama Alghoneimy</b> · 16009255<br>
<sub>Microphone input on FPGA 1 (I2S receiver and sample buffer), and the final Cyclone IV version with the CP2102 laptop output and the Python player</sub>
</td>
<td width="50%" valign="top">
<b>Ahmed Subhi</b> · 17006337<br>
<sub>Output side on FPGA 2: jitter buffer, playback that follows the sender's clock, and the I2S DAC output</sub>
</td>
</tr>
<tr>
<td width="50%" valign="top">
<b>Aliaa Tarek</b> · 17006290<br>
<sub>SPI link between the boards with CRC checked packets, and the first CP2102 serial output</sub>
</td>
<td width="50%" valign="top">
<b>Zeinab Mahmoud</b> · 16009962<br>
<sub>SPI link between the boards with CRC checked packets, and the first CP2102 serial output</sub>
</td>
</tr>
</table>

**Supervision.** Eng. Shehab Hesham.

Built for the Computer Networks course, German International University, Egypt, 2026. Group 1.

## Cite this work

```bibtex
@misc{alghoneimy_2026_fpga_audio,
  author       = {Alghoneimy, Yusuf Osama and Tarek, Aliaa and Mahmoud, Zeinab and Subhi, Ahmed},
  title        = {Real Time Audio Transmission Between Two FPGAs: CRC Checked Packets over SPI with a CP2102 Link to a Laptop},
  year         = {2026},
  publisher    = {GitHub},
  howpublished = {\url{https://github.com/YusufAlghoneimy/FPGA-Networks-Real-Time-Audio}},
  note         = {Computer Networks course project, German International University}
}
```

GitHub also offers this citation from [`CITATION.cff`](CITATION.cff) through the *Cite this repository* button.

## Licence and image credits

- **Code** (Verilog, Quartus projects, Python): [MIT](LICENSE).
- **Report, diagrams, figures and photos of the setup**: [CC BY 4.0](LICENSE-CC-BY-4.0.md). Reuse them freely with attribution.
- **Module photos** belong to their owners and are not covered by either licence: RZ-EasyFPGA A2.2 from the Makers Electronics listing (makerselectronics.com), INMP441 and CP2102 from components101.com, PCM5102A by Jeremy Cook on embeddedcomputing.com.
