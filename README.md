<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/hero-dark.svg"><img src="assets/hero.svg" alt="Microphone, transmitter FPGA, three SPI wires with a packet moving across, receiver FPGA and laptop" width="100%"></picture></p>

Live speech captured on one FPGA board, sent to a second board as numbered and checked packets, and played on a laptop. Everything between the microphone pin and the serial output is written in Verilog, with no soft processor. The system was simulated, built in Quartus and tested on two RZ-EasyFPGA A2.2 boards.

<table>
<tr>
<td width="50%"><img src="assets/hardware/two_boards_wired.jpg" alt="The two boards wired together"></td>
<td width="50%"><img src="assets/hardware/inmp441_on_fpga1.jpg" alt="Microphone wired to FPGA 1"></td>
</tr>
<tr>
<td><img src="assets/hardware/cp2102_to_laptop.jpg" alt="CP2102 adapter between FPGA 2 and the laptop"></td>
<td><img src="assets/hardware/python_player_terminal.png" alt="Python player running on the laptop"></td>
</tr>
</table>

[Report, 22 pages](docs/Real_Time_Audio_Report.pdf) | [Protocol](#link-protocol) | [Test results](#test-results) | [Build and run](#build-and-run)

## Specification

| | |
|:--|:--|
| Capture | INMP441 microphone, 24 bit I2S, 48,828 samples per second |
| Link | SPI mode 0, 3.125 MHz, 3 wires and ground, about 40 % busy |
| Packet | 372 bytes: 120 samples, 32 bit sequence number, CRC32 |
| Delay, microphone to serial output | 8.4 ms in simulation |
| Output to laptop | 14 bit, 24,414 samples per second, 921600 baud |
| Largest FPGA use | 1,218 of 6,272 logic elements (19 %) |
| Clock | 50 MHz on each board, timing met |

## Link protocol

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/packet-dark.svg"><img src="assets/packet.svg" alt="Packet layout: AU, version, count, sequence number, 120 samples, CRC32" width="100%"></picture></p>

The CRC32 polynomial is the one Ethernet uses. The receiver runs the check over the whole packet and expects the residue `0x2144DF1C`. The sequence number separates the two failure cases: a damaged packet fails the CRC, a missing one leaves a gap in the count.

| Event | Receiver action |
|:--|:--|
| CRC, header, count or length wrong | packet dropped before any sample is used |
| One or two packets missing | the next good packet also fills the gap |
| Reset in the middle of a packet | waits for the next falling edge of CS |
| Spike shorter than about 20 ns | removed by the glitch filter |

## Transmitter

| Module | Function |
|:--|:--|
| [`i2s_clkgen.v`](rtl/common/i2s_clkgen.v) | 3.125 MHz bit clock and 48.828 kHz word clock from the 50 MHz crystal |
| [`i2s_rx.v`](rtl/fpga1_tx/i2s_rx.v) | reads 24 bit samples from the microphone |
| [`sync_fifo.v`](rtl/common/sync_fifo.v) | holds samples until 120 are ready |
| [`spi_pkt_builder.v`](rtl/fpga1_tx/spi_pkt_builder.v) | header, sequence number, samples and CRC as one stream |
| [`crc32_eth.v`](rtl/common/crc32_eth.v) | CRC32, one byte per clock |
| [`spi_master.v`](rtl/fpga1_tx/spi_master.v) | sends the packet with CS held low |

Top level: [`rz_tx_top.v`](rtl/fpga1_tx/rz_tx_top.v) with [`tx_board_spi.v`](rtl/fpga1_tx/tx_board_spi.v). All logic runs on one 50 MHz clock with enable strobes.

## Receiver

| Module | Function |
|:--|:--|
| [`spi_slave.v`](rtl/fpga2_rx/spi_slave.v) | samples the link in the local clock domain, glitch filter |
| [`spi_pkt_parser.v`](rtl/fpga2_rx/spi_pkt_parser.v) | packet checks, counters, loss concealment |
| [`rx_playback.v`](rtl/fpga2_rx/rx_playback.v) | jitter buffer and PI control of the playback rate |
| [`i2s_clkgen_nco.v`](rtl/fpga2_rx/i2s_clkgen_nco.v) | adjustable I2S clock, 32 bit phase accumulator |
| [`i2s_tx.v`](rtl/fpga2_rx/i2s_tx.v) | optional DAC output, PCM5102A |
| [`audio_uart_tap.v`](rtl/fpga2_rx/audio_uart_tap.v) | serial output to the CP2102 |

Top level: [`rz_rx_uart_top.v`](rtl/fpga2_rx/rz_rx_uart_top.v) with [`rx_board_spi.v`](rtl/fpga2_rx/rx_board_spi.v).

### Clock recovery

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/bucket-dark.svg"><img src="assets/bucket.svg" alt="Jitter buffer as a tank whose outflow is regulated by its level" width="100%"></picture></p>

A PI controller compares the buffer level with its target once every 120 frames and adjusts the playback clock. In simulation it settled at 1,090 ppm against a transmitter running 1,000 ppm fast, with an average of 302 samples in the buffer. No clock crossing FIFO is needed.

### Serial framing

<p align="center"><picture><source media="(prefers-color-scheme: dark)" srcset="assets/two-bytes-dark.svg"><img src="assets/two-bytes.svg" alt="A 14 bit sample split into two bytes with marker bits" width="92%"></picture></p>

24 bit audio at 48.8 kHz does not fit through 921600 baud. Every two samples are averaged, the level is raised 8 times with clipping, and the top 14 bits are sent as two bytes.

<details>
<summary>Block diagram</summary>
<br>
<img src="assets/figures/block_diagram.png" alt="Block diagram of both FPGAs" width="100%">
</details>

## Test results

### Hardware

A test signal (1 kHz tone, sweep from 100 Hz to 10 kHz, three beeps) was played from a phone 20 to 30 cm from the microphone and recorded on the laptop.

<img src="assets/figures/board_input_vs_output.png" alt="Input file against the output of FPGA 2" width="85%">

| Comparison | Match (1.000 is identical) |
|:--|--:|
| 1 kHz tone, close up | **0.998** |
| 0.2 s pieces, median | **0.958** |
| Whole file at once | 0.251 |

The whole file value is low because the phone and the FPGA run on separate clocks and drift a few milliseconds apart over 10 s. There was no clipping and there were no gaps.

**Recorded speech, 42.8 s**

<img src="assets/figures/speech_42s.jpg" alt="Waveform and spectrogram of 42.8 s of speech" width="100%">

<details>
<summary>3 s and 30 ms of the same recording</summary>
<br>
<img src="assets/figures/speech_3s.jpg" alt="3 s of speech" width="49%"> <img src="assets/figures/speech_vowel_30ms.png" alt="30 ms of a vowel" width="49%">
</details>

### Simulation

Recorded speech was fed into the microphone pin of FPGA 1 in ModelSim, through both complete designs.

<img src="assets/figures/modelsim_voice.png" alt="ModelSim: input, DAC output and serial output" width="85%">

| | Start | Delay | Peak |
|:--|--:|--:|--:|
| Input | 5.857 ms | | 234,346 |
| DAC output | 14.201 ms | **8.344 ms** | 234,346, identical |
| Serial output | | **8.407 ms** | 217,344, average of two samples |

In the 60 ms system test, with the transmitter crystal 100 ppm fast, 2,521 samples played in order with 0 errors, and 1,464 serial samples had 0 framing errors.

### Resources

| EP4CE6E22C8, Quartus Prime Lite 25.1 | FPGA 1 | FPGA 2 |
|:--|--:|--:|
| Logic elements | 491 (8 %) | 1,218 (19 %) |
| Registers | 349 | 759 |
| Memory bits | 6,144 | 27,456 |
| Multipliers | 0 | 2 |

## Python player

[`fpga_audio_player.py`](pc/fpga_audio_player.py) finds the CP2102, rebuilds the samples and plays them. In order: low cut filter at 150 Hz, noise gate, echo suppressor, howl guard, 80 ms buffer, resampling to 48 kHz.

Keys: `J` headphone jack, `L` laptop speakers, `+` `-` volume, `C` measure the echo again, `Q` quit.

<details>
<summary>Command line options</summary>

| Option | Meaning |
|:--|:--|
| `--port COM5` | serial port |
| `--gain 1` | volume |
| `--gate 0.02` | noise gate level, 0 for off |
| `--lowcut 150` | low cut frequency in Hz, 0 for off |
| `--out jack` | `jack`, `laptop` or a device number |
| `--wav out.wav` | also save to a WAV file |
| `--echo 1.5` | strength of the echo suppressor |
| `--noecho`, `--noguard` | turn off the echo suppressor or the howl guard |
| `--list` | list serial ports and audio outputs |

</details>

## Build and run

**Parts**

<table>
<tr>
<td width="25%"><img src="assets/figures/rz_easyfpga_a2_2.jpg" alt="RZ-EasyFPGA A2.2"><br>2 × RZ-EasyFPGA A2.2, Cyclone IV E</td>
<td width="25%"><img src="assets/figures/inmp441.jpg" alt="INMP441"><br>INMP441 microphone</td>
<td width="25%"><img src="assets/figures/cp2102.jpg" alt="CP2102"><br>CP2102 USB to TTL</td>
<td width="25%"><img src="assets/figures/pcm5102a.jpg" alt="PCM5102A"><br>PCM5102A DAC, optional</td>
</tr>
</table>

**Wiring**

<img src="assets/figures/wiring.png" align="right" alt="Wiring diagram" width="46%">

| From | To |
|:--|:--|
| FPGA 1 P1-23, 25, 27 | FPGA 2 P1-23, 25, 27 |
| FPGA 1 P1-2 | FPGA 2 P1-2, ground |
| FPGA 1 P1-24, 26, 28 | INMP441 SCK, WS, SD |
| FPGA 1 P1-35, P1-1 | INMP441 VDD 3.3 V, GND |
| INMP441 L/R | GND |
| FPGA 2 P1-30, P1-1 | CP2102 RXD, GND |

Leave the CP2102 5 V and 3.3 V pins unconnected.

<br clear="right">

**Program and play**

1. Program FPGA 2 with [`rz_rx_uart.sof`](bitstreams/rz_rx_uart.sof), then FPGA 1 with [`rz_tx.sof`](bitstreams/rz_tx.sof), then press RESET on FPGA 2.
2. Connect the CP2102 and run:

```bash
pip install -r pc/requirements.txt
python pc/fpga_audio_player.py
```

3. Stay quiet during the two calibration beeps. Only LED1 on FPGA 2 should be lit. Use a headset, because laptop speakers feed back into the microphone.

**Simulate** with Icarus Verilog:

```bash
python sim/run_all.py              # all eight testbenches
python sim/run_all.py tb_rz_uart   # full system test only
```

**Rebuild** from [`rz_tx.qpf`](quartus/fpga1_tx/rz_tx.qpf) and [`rz_rx_uart.qpf`](quartus/fpga2_rx/rz_rx_uart.qpf) in Quartus Prime Lite.

<details>
<summary>Pins, status LEDs and testbenches</summary>

| Signal | FPGA 1 | FPGA 2 | Header |
|:--|:-:|:-:|:-:|
| SPI SCLK | PIN_138 | PIN_138 | P1-23 |
| SPI MOSI | PIN_142 | PIN_142 | P1-25 |
| SPI CS | PIN_144 | PIN_144 | P1-27 |
| Microphone SCK, DAC BCK | PIN_141 | PIN_141 | P1-24 |
| Microphone WS, DAC LCK | PIN_143 | PIN_143 | P1-26 |
| Microphone SD, DAC DIN | PIN_1 | PIN_1 | P1-28 |
| Serial out | | PIN_3 | P1-30 |

Clock on PIN_23, RESET on PIN_25, LEDs on PIN_87, 86, 85 and 84, active low.

| Board | LED1 | LED2 | LED3 | LED4 |
|:--|:--|:--|:--|:--|
| FPGA 1 | samples lost | link too slow | off | off |
| FPGA 2 | playing | damaged packet | lost packet | buffer empty or full |

| Testbench | Check |
|:--|:--|
| `tb_rz_uart` | both boards, microphone and CP2102 for 60 ms |
| `tb_playback` | playback against a 1,000 ppm clock error |
| `tb_sync_fifo` | 1,484 words without loss or reordering |
| `tb_i2s_rx`, `tb_i2s_tx` | samples in and out |
| `tb_i2s_clkgen` | clock timing over 5 frames |
| `tb_mic_test`, `tb_dac_test` | stand alone board tests |

[`quartus/dac_test`](quartus/dac_test) builds a 763 Hz tone to check a PCM5102A on its own.

</details>

## Limitations

- One direction only, FPGA 1 to FPGA 2.
- Tested over short jumper wires. A longer cable needs differential signalling or a lower clock.
- The serial line halves the sample rate and reduces the audio to 14 bits.
- The sound reaches the headset 150 to 200 ms after the direct sound. Most of that is the player buffer and Windows audio.

## Team

| | |
|:--|:--|
| Yusuf Osama Alghoneimy | microphone input, final Cyclone IV version, CP2102 output, Python player |
| Ahmed Subhi | jitter buffer, clock tracking, I2S DAC output |
| Aliaa Tarek, Zeinab Mahmoud | SPI link with CRC checked packets, first serial output |

Supervised by Eng. Shehab Hesham. Introduction to Computer Networks, German International University, 2026.
Code under [MIT](LICENSE), report and figures under [CC BY 4.0](LICENSE-CC-BY-4.0.md).
