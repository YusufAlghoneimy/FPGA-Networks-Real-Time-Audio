`timescale 1ns/1ps
// FPGA 2 (receiver) on the RZ-EasyFPGA A2.2, laptop-audio version.
// Same tested receiver as rz_rx_top (rx_board_spi, unchanged). The audio it
// plays is also sent out of uart_tx to a CP2102 USB-to-serial adapter, and
// a Python script on the laptop plays it through the laptop speakers.
// The DAC pins still work, so a PCM5102A can be connected as well.
//   LED1 on = audio is playing
//   LED2 on = a corrupted packet was seen      (sticky until reset)
//   LED3 on = a packet went missing            (sticky until reset)
//   LED4 on = jitter buffer ran dry or overflowed (sticky until reset)
module rz_rx_uart_top (
    input  wire       clk,        // 50 MHz oscillator, PIN_23
    input  wire       rst_n,      // RESET button, PIN_25 (low when pressed)
    // SPI link from FPGA 1
    input  wire       spi_sclk,
    input  wire       spi_mosi,
    input  wire       spi_cs_n,
    // PCM5102A DAC (optional)
    output wire       dac_bck,
    output wire       dac_lck,
    output wire       dac_din,
    // serial audio to the CP2102 RXD pin
    output wire       uart_tx,
    // LED1..LED4, active low
    output wire [3:0] led_n
);
    wire playing, crc_err, lost, problem;
    wire bclk, ws, sd;
    wire srst_n;
    reset_sync u_rs (.clk(clk), .arst_n(rst_n), .rst_n(srst_n));

    rx_board_spi u_rx (
        .clk(clk), .rst_n(rst_n),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_cs_n(spi_cs_n),
        .bclk(bclk), .ws(ws), .dac_sd(sd),
        .led_playing(playing), .led_crc_err(crc_err),
        .led_lost(lost), .led_problem(problem)
    );

    assign dac_bck = bclk;
    assign dac_lck = ws;
    assign dac_din = sd;

    audio_uart_tap #(.CLK_HZ(50000000), .BAUD(921600), .GAIN_SHIFT(3)) u_uart (
        .clk(clk), .rst_n(srst_n), .bclk(bclk), .ws(ws), .sd(sd), .tx(uart_tx)
    );

    assign led_n = ~{problem, lost, crc_err, playing};
endmodule
