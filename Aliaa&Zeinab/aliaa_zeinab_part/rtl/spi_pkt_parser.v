`timescale 1ns/1ps
// Verifies 368-byte SPI packets (magic + seq + 120 samples + CRC-16).
// Only pushes samples to sync_fifo after CRC passes. Inserts hold samples
// (up to 2 packets) if a sequence gap is detected.
module spi_pkt_parser #(
    parameter PKT_SAMPLES = 120
)(
    input  wire        clk,
    input  wire        rst_n,
    // From spi_slave
    input  wire [7:0]  in_data,
    input  wire        in_valid,
    input  wire        in_sof,
    input  wire        in_eof,
    // To sync_fifo
    output reg  [23:0] smp_wdata,
    output reg         smp_winc,
    input  wire        smp_wfull,
    // Status & counters
    output reg         pkt_good,
    output reg  [31:0] pkt_seq,
    output reg  [15:0] cnt_good,
    output reg  [15:0] cnt_crc_err,
    output reg  [15:0] cnt_ignored,
    output reg  [15:0] cnt_lost,
    output reg  [15:0] cnt_filled,
    output reg         overflow
);
    localparam [8:0] PKT_BYTES = 9'd8 + (PKT_SAMPLES * 3); // 368 bytes

    function [15:0] crc16_next;
        input [15:0] c;
        input [7:0]  d;
        integer i;
        reg [15:0] tmp;
        begin
            tmp = c ^ {d, 8'h00};
            for (i = 0; i < 8; i = i + 1) begin
                if (tmp[15]) tmp = {tmp[14:0], 1'b0} ^ 16'h1021;
                else         tmp = {tmp[14:0], 1'b0};
            end
            crc16_next = tmp;
        end
    endfunction

    reg [23:0] pkt_buf [0:PKT_SAMPLES-1];

    reg        rx_active, bad_hdr;
    reg [8:0]  byte_idx;
    reg [1:0]  sub_byte;
    reg [6:0]  wr_idx;
    reg [15:0] smp_hi;
    reg [31:0] rx_seq, exp_seq;
    reg        have_seq;
    reg [15:0] crc, rx_crc;

    localparam [1:0] D_IDLE = 2'd0, D_FILL = 2'd1, D_PKT = 2'd2;
    reg [1:0]  d_state;
    reg [8:0]  fill_left;
    reg [6:0]  rd_idx;
    reg [23:0] last_sample;

    wire [31:0] seq_gap = rx_seq - exp_seq;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            rx_active   <= 1'b0;
            bad_hdr     <= 1'b0;
            byte_idx    <= 9'd0;
            sub_byte    <= 2'd0;
            wr_idx      <= 7'd0;
            smp_hi      <= 16'd0;
            rx_seq      <= 32'd0;
            exp_seq     <= 32'd0;
            have_seq    <= 1'b0;
            crc         <= 16'hFFFF;
            rx_crc      <= 16'd0;
            d_state     <= D_IDLE;
            fill_left   <= 9'd0;
            rd_idx      <= 7'd0;
            last_sample <= 24'd0;
            smp_wdata   <= 24'd0;
            smp_winc    <= 1'b0;
            pkt_good    <= 1'b0;
            pkt_seq     <= 32'd0;
            cnt_good    <= 16'd0;
            cnt_crc_err <= 16'd0;
            cnt_ignored <= 16'd0;
            cnt_lost    <= 16'd0;
            cnt_filled  <= 16'd0;
            overflow    <= 1'b0;
        end else begin
            pkt_good <= 1'b0;
            smp_winc <= 1'b0;

            if (smp_winc && smp_wfull) overflow <= 1'b1;

            if (in_sof) begin
                rx_active <= 1'b1;
                bad_hdr   <= 1'b0;
                byte_idx  <= 9'd0;
                sub_byte  <= 2'd0;
                wr_idx    <= 7'd0;
                crc       <= 16'hFFFF;
            end else if (rx_active && in_valid) begin
                if (byte_idx == 9'd0) begin
                    if (in_data != 8'hAA) bad_hdr <= 1'b1;
                    crc <= crc16_next(crc, in_data);
                end else if (byte_idx == 9'd1) begin
                    if (in_data != 8'h55) bad_hdr <= 1'b1;
                    crc <= crc16_next(crc, in_data);
                end else if (byte_idx <= 9'd5) begin
                    rx_seq <= {rx_seq[23:0], in_data};
                    crc    <= crc16_next(crc, in_data);
                end else if (byte_idx < (PKT_BYTES - 9'd2)) begin
                    crc <= crc16_next(crc, in_data);
                    if (sub_byte == 2'd0) begin
                        smp_hi[15:8] <= in_data;
                        sub_byte     <= 2'd1;
                    end else if (sub_byte == 2'd1) begin
                        smp_hi[7:0]  <= in_data;
                        sub_byte     <= 2'd2;
                    end else begin
                        pkt_buf[wr_idx] <= {smp_hi, in_data};
                        wr_idx          <= wr_idx + 7'd1;
                        sub_byte        <= 2'd0;
                    end
                end else if (byte_idx == (PKT_BYTES - 9'd2)) begin
                    rx_crc[15:8] <= in_data;
                end else if (byte_idx == (PKT_BYTES - 9'd1)) begin
                    rx_crc[7:0]  <= in_data;
                end

                if (byte_idx < 9'd511) byte_idx <= byte_idx + 9'd1;
            end

            if (rx_active && in_eof) begin
                rx_active <= 1'b0;
                if (bad_hdr || (byte_idx != PKT_BYTES)) begin
                    cnt_ignored <= cnt_ignored + 16'd1;
                end else if (rx_crc != crc) begin
                    cnt_crc_err <= cnt_crc_err + 16'd1;
                end else begin
                    pkt_good <= 1'b1;
                    pkt_seq  <= rx_seq;
                    cnt_good <= cnt_good + 16'd1;
                    have_seq <= 1'b1;
                    exp_seq  <= rx_seq + 32'd1;
                    rd_idx   <= 7'd0;

                    if (have_seq && (rx_seq != exp_seq) && (seq_gap < 32'd1000)) begin
                        cnt_lost <= cnt_lost + seq_gap[15:0];
                        if (seq_gap >= 32'd2) begin
                            cnt_filled <= cnt_filled + 16'd2;
                            fill_left  <= 9'd240;
                        end else begin
                            cnt_filled <= cnt_filled + 16'd1;
                            fill_left  <= 9'd120;
                        end
                        d_state <= D_FILL;
                    end else begin
                        fill_left <= 9'd0;
                        d_state   <= D_PKT;
                    end
                end
            end

            case (d_state)
                D_FILL: begin
                    smp_wdata <= last_sample;
                    smp_winc  <= 1'b1;
                    if (fill_left == 9'd1) begin
                        fill_left <= 9'd0;
                        d_state   <= D_PKT;
                    end else begin
                        fill_left <= fill_left - 9'd1;
                    end
                end

                D_PKT: begin
                    smp_wdata <= pkt_buf[rd_idx];
                    smp_winc  <= 1'b1;
                    if (rd_idx == PKT_SAMPLES - 1) begin
                        last_sample <= pkt_buf[rd_idx];
                        d_state     <= D_IDLE;
                    end else begin
                        rd_idx <= rd_idx + 7'd1;
                    end
                end

                default: ;
            endcase
        end
    end
endmodule
