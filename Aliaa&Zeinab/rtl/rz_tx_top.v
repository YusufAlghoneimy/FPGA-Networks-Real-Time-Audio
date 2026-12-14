`timescale 1ns/1ps
// FPGA 1 (mic side) on the RZ-EasyFPGA A2.2 board (Cyclone IV EP4CE6E22C8).
// Wraps the tested tx_board_spi unchanged. The only difference from the
// DE10-Lite is the LEDs: on this board an LED lights when its pin is LOW,
// so the status signals are inverted here.
//   LED1 on = mic samples were lost (should stay off)
//   LED2 on = SPI byte missing mid packet (should stay off)
//   LED3, LED4 unused (off)
module rz_tx_top (
    input  wire       clk,        // 50 MHz oscillator, PIN_23
    input  wire       rst_n,      // RESET button, PIN_25 (low when pressed)
    // INMP441 mic
    input  wire       mic_sd,
    output wire       mic_sck,
    output wire       mic_ws,
    // SPI link to FPGA 2
    output wire       spi_sclk,
    output wire       spi_mosi,
    output wire       spi_cs_n,
    // LED1..LED4, active low
    output wire [3:0] led_n
);
    wire fifo_overflow, tx_underrun;

    tx_board_spi u_tx (
        .clk(clk), .rst_n(rst_n),
        .mic_sd(mic_sd), .bclk(mic_sck), .ws(mic_ws),
        .spi_sclk(spi_sclk), .spi_mosi(spi_mosi), .spi_cs_n(spi_cs_n),
        .fifo_overflow(fifo_overflow), .tx_underrun(tx_underrun)
    );

    assign led_n = ~{2'b00, tx_underrun, fifo_overflow};
endmodule
