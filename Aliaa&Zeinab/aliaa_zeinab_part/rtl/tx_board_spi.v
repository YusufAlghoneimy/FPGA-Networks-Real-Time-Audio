`timescale 1ns/1ps
// FPGA-1 top-level (shared by BOTH DAC and TTL versions):
// INMP441 -> i2s_rx -> sync_fifo -> spi_pkt_builder -> spi_master
module tx_board_spi (
    input  wire clk,           // 50 MHz (MAX10_CLK1_50, PIN_P11)
    input  wire rst_n,         // KEY0 (PIN_B8)
    // INMP441 microphone
    input  wire mic_sd,        // GPIO_30 (header pin 35, PIN_AA5)
    output wire bclk,          // GPIO_26 (header pin 31, PIN_AA7)
    output wire ws,            // GPIO_28 (header pin 33, PIN_AA6)
    // SPI link to FPGA-2
    output wire spi_sclk,      // GPIO_0  (header pin 1, PIN_V10)
    output wire spi_mosi,      // GPIO_2  (header pin 3, PIN_V9)
    output wire spi_cs_n,      // GPIO_4  (header pin 5, PIN_V8)
    // Status LEDs
    output wire led_tx,        // LEDR0: toggles every ~64 packets
    output wire led_overflow   // LEDR1: latches high if mic FIFO overflows
);
    wire srst_n;
    reset_sync u_rs (.clk(clk), .arst_n(rst_n), .rst_n(srst_n));

    wire       bclk_rise, bclk_fall;
    wire [5:0] bit_idx;
    i2s_clkgen u_clk (
        .clk(clk), .rst_n(srst_n), .bclk(bclk), .ws(ws),
        .bclk_rise(bclk_rise), .bclk_fall(bclk_fall), .bit_idx(bit_idx)
    );

    wire [23:0] rx_sample;
    wire        rx_right, rx_valid;
    i2s_rx u_rx (
        .clk(clk), .rst_n(srst_n), .bclk_rise(bclk_rise), .bit_idx(bit_idx),
        .sd(mic_sd), .sample(rx_sample), .sample_right(rx_right),
        .sample_valid(rx_valid)
    );

    wire        wr = rx_valid & ~rx_right;   // left channel (L/R tied to GND)
    wire        fifo_full, fifo_empty, fifo_rvalid, fifo_rinc;
    wire [23:0] fifo_rdata;
    wire [9:0]  fifo_count;

    sync_fifo #(.DW(24), .AW(9)) u_fifo (
        .clk(clk), .rst_n(srst_n),
        .winc(wr), .wdata(rx_sample), .wfull(fifo_full),
        .rinc(fifo_rinc), .rdata(fifo_rdata), .rvalid(fifo_rvalid),
        .rempty(fifo_empty), .count(fifo_count)
    );

    wire [7:0] spi_data;
    wire       spi_valid, spi_last, spi_ready, spi_busy, pkt_sent;

    spi_pkt_builder #(.AW(9), .PKT_SAMPLES(120)) u_pb (
        .clk(clk), .rst_n(srst_n),
        .fifo_count(fifo_count), .fifo_rdata(fifo_rdata),
        .fifo_rvalid(fifo_rvalid), .fifo_rinc(fifo_rinc),
        .spi_ready(spi_ready), .spi_busy(spi_busy),
        .spi_data(spi_data), .spi_valid(spi_valid), .spi_last(spi_last),
        .pkt_sent(pkt_sent)
    );

    spi_master #(.CLK_DIV(16)) u_spi (
        .clk(clk), .rst_n(srst_n),
        .in_data(spi_data), .in_valid(spi_valid), .in_last(spi_last),
        .in_ready(spi_ready), .busy(spi_busy),
        .sclk(spi_sclk), .mosi(spi_mosi), .cs_n(spi_cs_n)
    );

    reg       ovf;
    reg [6:0] pkt_div;
    always @(posedge clk or negedge srst_n) begin
        if (!srst_n) begin
            ovf     <= 1'b0;
            pkt_div <= 7'd0;
        end else begin
            if (wr && fifo_full) ovf <= 1'b1;
            if (pkt_sent)        pkt_div <= pkt_div + 7'd1;
        end
    end

    assign led_tx       = pkt_div[6];
    assign led_overflow = ovf;
endmodule
