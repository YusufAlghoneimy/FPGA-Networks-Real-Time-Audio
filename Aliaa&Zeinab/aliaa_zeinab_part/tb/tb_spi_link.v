`timescale 1ns/1ps
// End-to-end testbench: sync_fifo -> spi_pkt_builder -> spi_master ->
// spi_slave -> spi_pkt_parser -> sync_fifo.
module tb_spi_link;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;

    reg         tx_winc = 0;
    reg  [23:0] tx_wdata = 0;
    wire        tx_wfull, tx_rempty, tx_rvalid, tx_rinc;
    wire [23:0] tx_rdata;
    wire [9:0]  tx_count;

    sync_fifo #(.DW(24), .AW(9)) u_tx_fifo (
        .clk(clk), .rst_n(rst_n),
        .winc(tx_winc), .wdata(tx_wdata), .wfull(tx_wfull),
        .rinc(tx_rinc), .rdata(tx_rdata), .rvalid(tx_rvalid),
        .rempty(tx_rempty), .count(tx_count)
    );

    wire [7:0] m_data;
    wire       m_valid, m_last, m_ready, m_busy, pkt_sent;
    wire       sclk, mosi, cs_n;

    spi_pkt_builder #(.AW(9), .PKT_SAMPLES(120)) u_pb (
        .clk(clk), .rst_n(rst_n),
        .fifo_count(tx_count), .fifo_rdata(tx_rdata),
        .fifo_rvalid(tx_rvalid), .fifo_rinc(tx_rinc),
        .spi_ready(m_ready), .spi_busy(m_busy),
        .spi_data(m_data), .spi_valid(m_valid), .spi_last(m_last),
        .pkt_sent(pkt_sent)
    );

    spi_master #(.CLK_DIV(16)) u_master (
        .clk(clk), .rst_n(rst_n),
        .in_data(m_data), .in_valid(m_valid), .in_last(m_last),
        .in_ready(m_ready), .busy(m_busy),
        .sclk(sclk), .mosi(mosi), .cs_n(cs_n)
    );

    wire [7:0] s_data;
    wire       s_valid, s_sof, s_eof;
    spi_slave u_slave (
        .clk(clk), .rst_n(rst_n),
        .sclk(sclk), .mosi(mosi), .cs_n(cs_n),
        .out_data(s_data), .out_valid(s_valid), .out_sof(s_sof), .out_eof(s_eof)
    );

    wire [23:0] rx_wdata, rx_rdata;
    wire        rx_winc, rx_wfull, rx_rempty, rx_rvalid, pkt_good, ovf;
    wire [31:0] pkt_seq;
    wire [15:0] cnt_good, cnt_crc_err, cnt_ignored, cnt_lost, cnt_filled;
    wire [10:0] rx_count;
    reg         rx_rinc = 0;

    spi_pkt_parser #(.PKT_SAMPLES(120)) u_pp (
        .clk(clk), .rst_n(rst_n),
        .in_data(s_data), .in_valid(s_valid), .in_sof(s_sof), .in_eof(s_eof),
        .smp_wdata(rx_wdata), .smp_winc(rx_winc), .smp_wfull(rx_wfull),
        .pkt_good(pkt_good), .pkt_seq(pkt_seq),
        .cnt_good(cnt_good), .cnt_crc_err(cnt_crc_err),
        .cnt_ignored(cnt_ignored), .cnt_lost(cnt_lost), .cnt_filled(cnt_filled),
        .overflow(ovf)
    );

    sync_fifo #(.DW(24), .AW(10)) u_rx_fifo (
        .clk(clk), .rst_n(rst_n),
        .winc(rx_winc), .wdata(rx_wdata), .wfull(rx_wfull),
        .rinc(rx_rinc), .rdata(rx_rdata), .rvalid(rx_rvalid),
        .rempty(rx_rempty), .count(rx_count)
    );

    integer i, errors = 0;
    initial begin
        #100 rst_n = 1;
        for (i = 0; i < 240; i = i + 1) begin
            @(negedge clk);
            tx_wdata = 24'h100000 + i;
            tx_winc  = 1'b1;
        end
        @(negedge clk) tx_winc = 1'b0;

        wait (cnt_good == 16'd2);
        #5000;

        for (i = 0; i < 240; i = i + 1) begin
            @(negedge clk) rx_rinc = 1'b1;
            @(negedge clk) rx_rinc = 1'b0;
            if (rx_rdata !== (24'h100000 + i)) begin
                $display("ERROR: sample %0d got %h expected %h", i, rx_rdata, 24'h100000 + i);
                errors = errors + 1;
            end
        end

        if (errors == 0 && cnt_crc_err == 0 && cnt_lost == 0 && !ovf)
            $display("PASS: 2 SPI packets (240 samples) verified with 0 errors");
        else
            $display("FAIL: errors=%0d crc_err=%0d lost=%0d ovf=%0d", errors, cnt_crc_err, cnt_lost, ovf);
        $finish;
    end
endmodule
