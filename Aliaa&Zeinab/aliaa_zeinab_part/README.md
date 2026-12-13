 SPI Link, DAC Playback, and CP2102 TTL Output



## Contents
- `rtl/`
  - **SPI Link:** `spi_master.v`, `spi_slave.v`, `spi_pkt_builder.v`, `spi_pkt_parser.v`, `tx_board_spi.v`
  - **Version 1 (PCM5102A DAC):** `rx_playback.v` (plugs into `Ahmed/rtl/rx_board_spi.v`)
  - **Version 2 (CP2102 USB-to-TTL):** `uart_tx.v`, `rx_board_uart.v`, `uart_test_top.v`
- `tb/` — `tb_spi_link.v`, `tb_uart_tx.v`
- `fpga1_tx/` — Quartus project for FPGA 1 (shared by both versions)
- `fpga2_rx_dac/` — Quartus project for FPGA 2 (PCM5102A DAC version)
- `fpga2_rx_ttl/` — Quartus project for FPGA 2 (CP2102 TTL version)
- `tests/uart_test/` — Standalone CP2102 tone test (~509 Hz sine @ 8,138 Hz)
- `pc/` — `pc_audio_rx.py` (WAV recorder), `pc_audio_live.py` (real-time playback), `requirements.txt`

