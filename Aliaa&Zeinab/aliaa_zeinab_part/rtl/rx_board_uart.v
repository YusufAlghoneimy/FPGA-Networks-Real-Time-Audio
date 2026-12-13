`timescale 1ns/1ps
// FPGA-2 top-level (CP2102 USB-to-TTL output version):
// SPI slave -> packet parser -> sync_fifo -> 1-in-6 decimator (8.138 kHz, 8-bit) -> UART TX
module rx_board_uart (
    input  wire clk,            // 50 MHz (MAX10_CLK1_50, PIN_P11)
    input  wire rst_n,          // KEY0 (PIN_B8)
    // SPI link from FPGA-1
    input  wire spi_sclk,       // GPIO_0 (header pin 1, PIN_V10)
    input  wire spi_mosi,       // GPIO_2 (header pin 3, PIN_V9)
    input  wire spi_cs_n,       // GPIO_4 (header pin 5, PIN_V8)
    // UART to CP2102 RXD (connect GND too; leave +5V/3V3 disconnected)
    output wire uart_txd,       // GPIO_30 (header pin 35, PIN_AA5)
    // Status LEDs (same meaning as rx_board_spi.v)
    output wire led_playing,    // LEDR0
    output wire led_crc_err,    // LEDR1
    output wire led_lost,       // LEDR2
    output wire led_problem     // LEDR3
);
    wire srst_n;
    reset_sync u_rs (.clk(clk), .arst_n(rst_n), .rst_n(srst_n));

    wire [7:0] b_data;
    wire       b_valid, b_sof, b_eof;
    spi_slave u_spi (
        .clk(clk), .rst_n(srst_n),
        .sclk(spi_sclk), .mosi(spi_mosi), .cs_n(spi_cs_n),
        .out_data(b_data), .out_valid(b_valid), .out_sof(b_sof), .out_eof(b_eof)
    );

    wire [23:0] smp_wdata;
    wire        smp_winc, smp_wfull, pkt_good, buf_overflow;
    wire [31:0] pkt_seq;
    wire [15:0] cnt_good, cnt_crc_err, cnt_ignored, cnt_lost, cnt_filled;

    spi_pkt_parser u_pp (
        .clk(clk), .rst_n(srst_n),
        .in_data(b_data), .in_valid(b_valid), .in_sof(b_sof), .in_eof(b_eof),
        .smp_wdata(smp_wdata), .smp_winc(smp_winc), .smp_wfull(smp_wfull),
        .pkt_good(pkt_good), .pkt_seq(pkt_seq),
        .cnt_good(cnt_good), .cnt_crc_err(cnt_crc_err),
        .cnt_ignored(cnt_ignored), .cnt_lost(cnt_lost), .cnt_filled(cnt_filled),
        .overflow(buf_overflow)
    );

    wire        rempty, rvalid;
    reg         rinc;
    wire [23:0] rdata;
    wire [10:0] level;

    sync_fifo #(.DW(24), .AW(10)) u_jbuf (
        .clk(clk), .rst_n(srst_n),
        .winc(smp_winc), .wdata(smp_wdata), .wfull(smp_wfull),
        .rinc(rinc), .rdata(rdata), .rvalid(rvalid),
        .rempty(rempty), .count(level)
    );

    reg        playing, underrun;
    reg [10:0] tick_cnt;
    reg [2:0]  decim_cnt;
    reg [7:0]  uart_byte;
    reg        uart_start;
    wire       uart_busy;

    wire [10:0] tick_limit = (level > 11'd450) ? 11'd1015 :
                             (level < 11'd150) ? 11'd1031 : 11'd1023;

    always @(posedge clk or negedge srst_n) begin
        if (!srst_n) begin
            playing    <= 1'b0;
            underrun   <= 1'b0;
            tick_cnt   <= 11'd0;
            decim_cnt  <= 3'd0;
            rinc       <= 1'b0;
            uart_byte  <= 8'h80;
            uart_start <= 1'b0;
        end else begin
            rinc       <= 1'b0;
            uart_start <= 1'b0;

            if (!playing) begin
                if (level >= 11'd300) playing <= 1'b1;
            end else begin
                if (tick_cnt >= tick_limit) begin
                    tick_cnt <= 11'd0;
                    if (!rempty) rinc     <= 1'b1;
                    else         underrun <= 1'b1;
                end else begin
                    tick_cnt <= tick_cnt + 11'd1;
                end
            end

            if (rvalid) begin
                if (decim_cnt == 3'd5) begin
                    decim_cnt <= 3'd0;
                    if (!uart_busy) begin
                        uart_byte  <= {~rdata[23], rdata[22:16]};
                        uart_start <= 1'b1;
                    end
                end else begin
                    decim_cnt <= decim_cnt + 3'd1;
                end
            end
        end
    end

    uart_tx #(.CLK_FREQ(50_000_000), .BAUD_RATE(115_200)) u_uart (
        .clk(clk), .rst_n(srst_n),
        .tx_data(uart_byte), .tx_start(uart_start),
        .tx_busy(uart_busy), .txd(uart_txd)
    );

    assign led_playing = playing;
    assign led_crc_err = (cnt_crc_err != 16'd0);
    assign led_lost    = (cnt_lost    != 16'd0);
    assign led_problem = buf_overflow | underrun;
endmodule
