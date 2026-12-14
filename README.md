# FPGA Networks: Real Time Audio

Real time audio sent from one FPGA board to another and played on a laptop.

FPGA 1 records an INMP441 microphone and sends the audio to FPGA 2 over a three
wire SPI link, in packets of 120 samples protected by a CRC32 check. FPGA 2 checks
each packet, fills short gaps from lost packets, keeps a small jitter buffer and
follows the sender's clock. It then sends the audio as serial data through a
CP2102 USB to TTL adapter, and a Python script plays it on the laptop.

![Wiring](Aliaa&Zeinab/docs/wiring_uart.png)

## Hardware

| Part | Role |
|---|---|
| 2 x RZ-EasyFPGA A2.2 (Cyclone IV E, EP4CE6E22C8, 50 MHz) | FPGA 1 sends, FPGA 2 receives |
| INMP441 I2S microphone | Audio input on FPGA 1 |
| CP2102 USB to TTL serial adapter | Carries the audio from FPGA 2 into the laptop at 921600 baud |
| PCM5102A I2S DAC (optional) | Second output on FPGA 2, same audio as the laptop |
| Laptop with Python 3 | Plays the audio with `fpga_audio_player.py` |

## Where things are

| Folder | Part | Who |
|---|---|---|
| `Yusuf` | Microphone input on FPGA 1 (I2S receiver, sample buffer) | Yusuf Osama Alghoneimy |
| `Aliaa&Zeinab` | SPI link with CRC packets, serial output to the CP2102, laptop player, and the complete working system with both Quartus projects | Aliaa Tarek, Zeinab Mahmoud |
| `Ahmed` | Output side on FPGA 2 (jitter buffer, clock tracking, I2S DAC output) | Ahmed Subhi |

To build and run the whole system, start in [`Aliaa&Zeinab`](Aliaa&Zeinab/README.md):
it has the two Quartus projects, the ready bitstreams, the wiring and the steps.

## Quick start

1. Wire the boards as in the diagram above (all on header P1).
2. Program FPGA 2 with `Aliaa&Zeinab/bitstreams/rz_rx_uart.sof`, then FPGA 1 with
   `Aliaa&Zeinab/bitstreams/rz_tx.sof`, then press RESET on FPGA 2.
3. Plug the CP2102 into the laptop and run:

```
pip install pyserial sounddevice numpy
python "Aliaa&Zeinab/pc/fpga_audio_player.py"
```

## Team

Group 1, Networks course, supervised by Eng. Shehab Hesham.

| Name | ID |
|---|---|
| Yusuf Osama Alghoneimy | 16009255 |
| Aliaa Tarek | 17006290 |
| Zeinab Mahmoud | 16009962 |
| Ahmed Subhi | 17006337 |
