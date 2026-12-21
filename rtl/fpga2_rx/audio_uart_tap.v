`timescale 1ns/1ps
// Sends the audio that FPGA 2 plays out of a serial (UART) pin, so a
// USB-to-serial adapter (CP2102) can carry it to a laptop.
//
// It listens to the I2S stream that rx_board_spi already makes for the DAC
// (bclk, ws, sd, all from registers on this same 50 MHz clock), so the
// tested receiver is not changed at all.
//
//  1. Rebuild each 24-bit left-channel sample from the I2S stream
//     (48.828 kHz, MSB one BCLK after WS changes, 24 data bits).
//  2. Average every two samples: 24.414 kHz, a simple low-pass filter.
//  3. Multiply by 2^GAIN_SHIFT (the mic is quiet), clipping at full scale.
//  4. Keep the top 14 bits and send them as 2 bytes:
//       byte 1 = 1 s13 s12 s11 s10 s9 s8 s7   (top bit 1 marks the start)
//       byte 2 = 0 s6  s5  s4  s3  s2 s1 s0
//     8 data bits, no parity, 1 stop bit, at 921600 baud.
//     2 bytes x 10 bits x 24414 per second = 488 kbit/s, about half the line.
module audio_uart_tap #(
    parameter integer CLK_HZ     = 50000000,
    parameter integer BAUD       = 921600,
    parameter integer GAIN_SHIFT = 3            // x8 = +18 dB
)(
    input  wire clk,
    input  wire rst_n,
    input  wire bclk,
    input  wire ws,
    input  wire sd,
    output reg  tx
);
    // ---------------- 1. rebuild samples from I2S ----------------
    reg        bclk_d, ws_last;
    reg [5:0]  pos;
    reg [23:0] shreg;
    reg [23:0] smp;
    reg        smp_valid;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bclk_d    <= 1'b0;
            ws_last   <= 1'b1;
            pos       <= 6'd63;
            shreg     <= 24'd0;
            smp       <= 24'd0;
            smp_valid <= 1'b0;
        end else begin
            bclk_d    <= bclk;
            smp_valid <= 1'b0;
            if (bclk && !bclk_d) begin                   // BCLK rising edge
                if (ws != ws_last) pos <= 6'd0;
                else if (pos != 6'd63) pos <= pos + 6'd1;
                ws_last <= ws;
                if (ws == ws_last && pos + 6'd1 >= 6'd1 && pos + 6'd1 <= 6'd24) begin
                    shreg <= {shreg[22:0], sd};
                    if (pos + 6'd1 == 6'd24 && ws == 1'b0) begin   // left sample done
                        smp       <= {shreg[22:0], sd};
                        smp_valid <= 1'b1;
                    end
                end
            end
        end
    end

    // ---------------- 2 and 3. average pairs, gain, clip ----------------
    reg        half;                     // 0 = first of a pair, 1 = second
    reg [23:0] first;
    reg [13:0] out14;
    reg        out_valid;

    wire signed [24:0] pair_sum = $signed({first[23], first}) + $signed({smp[23], smp});
    wire signed [23:0] avg      = pair_sum[24:1];
    // the top GAIN_SHIFT+1 bits must all match the sign, or the gain would overflow
    wire [GAIN_SHIFT:0] top     = avg[23:23-GAIN_SHIFT];
    wire        fits            = (top == {(GAIN_SHIFT+1){1'b0}}) || (top == {(GAIN_SHIFT+1){1'b1}});
    wire [23:0] amplified       = fits ? (avg <<< GAIN_SHIFT)
                                       : (avg[23] ? 24'h800000 : 24'h7FFFFF);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            half      <= 1'b0;
            first     <= 24'd0;
            out14     <= 14'd0;
            out_valid <= 1'b0;
        end else begin
            out_valid <= 1'b0;
            if (smp_valid) begin
                if (!half) begin
                    first <= smp;
                    half  <= 1'b1;
                end else begin
                    out14     <= amplified[23:10];
                    out_valid <= 1'b1;
                    half      <= 1'b0;
                end
            end
        end
    end

    // ---------------- 4. UART transmitter, 2 bytes per sample ----------------
    // Fractional baud generator: exact 921600 on average.
    reg [26:0] bacc;
    reg        btick;
    wire [27:0] bnext = {1'b0, bacc} + BAUD;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            bacc  <= 27'd0;
            btick <= 1'b0;
        end else if (bnext >= CLK_HZ) begin
            bacc  <= bnext - CLK_HZ;
            btick <= 1'b1;
        end else begin
            bacc  <= bnext[26:0];
            btick <= 1'b0;
        end
    end

    reg [19:0] frame;      // both bytes with start and stop bits, sent LSB first
    reg [4:0]  bits_left;
    reg        pending;
    reg [13:0] pend_val;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx        <= 1'b1;
            frame     <= 20'hFFFFF;
            bits_left <= 5'd0;
            pending   <= 1'b0;
            pend_val  <= 14'd0;
        end else begin
            if (out_valid) begin
                pending  <= 1'b1;
                pend_val <= out14;
            end
            if (btick) begin
                if (bits_left != 5'd0) begin
                    tx        <= frame[0];
                    frame     <= {1'b1, frame[19:1]};
                    bits_left <= bits_left - 5'd1;
                end else if (pending || out_valid) begin
                    // byte 1: start, {1, s13..s7}, stop; byte 2: start, {0, s6..s0}, stop
                    // (data bits go out LSB first)
                    frame     <= {1'b1, 1'b0, (out_valid ? out14[6:0]  : pend_val[6:0]),  1'b0,
                                  1'b1, 1'b1, (out_valid ? out14[13:7] : pend_val[13:7]), 1'b0};
                    bits_left <= 5'd20;
                    pending   <= 1'b0;
                    tx        <= 1'b1;
                end else begin
                    tx <= 1'b1;
                end
            end
        end
    end
endmodule
