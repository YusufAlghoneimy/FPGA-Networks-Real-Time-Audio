`timescale 1ns/1ps
// Reads 120 24-bit samples from sync_fifo and streams a 368-byte SPI packet:
//   [0..1]     : 0xAA, 0x55
//   [2..5]     : seq[31:0] (big-endian)
//   [6..365]   : 120 x 3-byte samples (big-endian)
//   [366..367] : CRC-16-CCITT (poly 0x1021, init 0xFFFF) over bytes 0..365
module spi_pkt_builder #(
    parameter AW = 9,
    parameter PKT_SAMPLES = 120
)(
    input  wire        clk,
    input  wire        rst_n,
    // sync_fifo read interface
    input  wire [AW:0] fifo_count,
    input  wire [23:0] fifo_rdata,
    input  wire        fifo_rvalid,
    output reg         fifo_rinc,
    // spi_master interface
    input  wire        spi_ready,
    input  wire        spi_busy,
    output reg  [7:0]  spi_data,
    output reg         spi_valid,
    output reg         spi_last,
    output reg         pkt_sent
);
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

    localparam [2:0]
        S_IDLE     = 3'd0,
        S_LOAD_HDR = 3'd1,
        S_SEND_HDR = 3'd2,
        S_POP_SMP  = 3'd3,
        S_WAIT_SMP = 3'd4,
        S_SEND_SMP = 3'd5,
        S_SEND_CRC = 3'd6;

    reg [2:0]  state;
    reg [31:0] seq, tx_seq;
    reg [15:0] crc;
    reg [2:0]  hdr_idx;
    reg [6:0]  smp_idx;
    reg [1:0]  byte_sel;
    reg [23:0] cur_smp;
    reg        crc_hi_done;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state       <= S_IDLE;
            seq         <= 32'd0;
            tx_seq      <= 32'd0;
            crc         <= 16'hFFFF;
            hdr_idx     <= 3'd0;
            smp_idx     <= 7'd0;
            byte_sel    <= 2'd0;
            cur_smp     <= 24'd0;
            crc_hi_done <= 1'b0;
            fifo_rinc   <= 1'b0;
            spi_data    <= 8'd0;
            spi_valid   <= 1'b0;
            spi_last    <= 1'b0;
            pkt_sent    <= 1'b0;
        end else begin
            fifo_rinc <= 1'b0;
            pkt_sent  <= 1'b0;

            case (state)
                S_IDLE: begin
                    spi_valid <= 1'b0;
                    spi_last  <= 1'b0;
                    if ((fifo_count >= PKT_SAMPLES) && !spi_busy) begin
                        tx_seq      <= seq;
                        seq         <= seq + 32'd1;
                        crc         <= 16'hFFFF;
                        hdr_idx     <= 3'd0;
                        smp_idx     <= 7'd0;
                        crc_hi_done <= 1'b0;
                        state       <= S_LOAD_HDR;
                    end
                end

                S_LOAD_HDR: begin
                    case (hdr_idx)
                        3'd0:    spi_data <= 8'hAA;
                        3'd1:    spi_data <= 8'h55;
                        3'd2:    spi_data <= tx_seq[31:24];
                        3'd3:    spi_data <= tx_seq[23:16];
                        3'd4:    spi_data <= tx_seq[15:8];
                        default: spi_data <= tx_seq[7:0];
                    endcase
                    spi_valid <= 1'b1;
                    spi_last  <= 1'b0;
                    state     <= S_SEND_HDR;
                end

                S_SEND_HDR: begin
                    if (spi_valid && spi_ready) begin
                        spi_valid <= 1'b0;
                        crc       <= crc16_next(crc, spi_data);
                        if (hdr_idx == 3'd5) begin
                            fifo_rinc <= 1'b1;
                            state     <= S_WAIT_SMP;
                        end else begin
                            hdr_idx <= hdr_idx + 3'd1;
                            state   <= S_LOAD_HDR;
                        end
                    end
                end

                S_POP_SMP: begin
                    fifo_rinc <= 1'b1;
                    state     <= S_WAIT_SMP;
                end

                S_WAIT_SMP: begin
                    if (fifo_rvalid) begin
                        cur_smp   <= fifo_rdata;
                        byte_sel  <= 2'd0;
                        spi_data  <= fifo_rdata[23:16];
                        spi_valid <= 1'b1;
                        spi_last  <= 1'b0;
                        state     <= S_SEND_SMP;
                    end
                end

                S_SEND_SMP: begin
                    if (spi_valid && spi_ready) begin
                        crc <= crc16_next(crc, spi_data);
                        if (byte_sel == 2'd0) begin
                            byte_sel  <= 2'd1;
                            spi_data  <= cur_smp[15:8];
                            spi_valid <= 1'b1;
                        end else if (byte_sel == 2'd1) begin
                            byte_sel  <= 2'd2;
                            spi_data  <= cur_smp[7:0];
                            spi_valid <= 1'b1;
                        end else begin
                            spi_valid <= 1'b0;
                            if (smp_idx == PKT_SAMPLES - 1) begin
                                crc_hi_done <= 1'b0;
                                state       <= S_SEND_CRC;
                            end else begin
                                smp_idx <= smp_idx + 7'd1;
                                state   <= S_POP_SMP;
                            end
                        end
                    end
                end

                S_SEND_CRC: begin
                    if (!spi_valid) begin
                        spi_data  <= crc_hi_done ? crc[7:0] : crc[15:8];
                        spi_valid <= 1'b1;
                        spi_last  <= crc_hi_done;
                    end else if (spi_ready) begin
                        spi_valid <= 1'b0;
                        spi_last  <= 1'b0;
                        if (!crc_hi_done) begin
                            crc_hi_done <= 1'b1;
                        end else begin
                            pkt_sent <= 1'b1;
                            state    <= S_IDLE;
                        end
                    end
                end

                default: state <= S_IDLE;
            endcase
        end
    end
endmodule
