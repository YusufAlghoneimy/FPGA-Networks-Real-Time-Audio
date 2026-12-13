`timescale 1ns/1ps
// Standalone FPGA 2 output test for CP2102 (no SPI link needed).
// Streams a steady ~509 Hz 8-bit unsigned sine wave at 8,138 Hz over 115200 baud.
//   LEDR0 : blinks ~1.5 times/sec while running
module uart_test_top (
    input  wire clk,       // 50 MHz (PIN_P11)
    input  wire rst_n,     // KEY0   (PIN_B8)
    output wire uart_txd,  // GPIO_30 (PIN_AA5) -> CP2102 RXD
    output wire led        // LEDR0   (PIN_A8)
);
    wire srst_n;
    reset_sync u_rs (.clk(clk), .arst_n(rst_n), .rst_n(srst_n));

    reg [3:0] phase;
    reg [7:0] tone;
    always @(*) begin
        case (phase)
            4'd0 : tone = 8'd128;
            4'd1 : tone = 8'd152;
            4'd2 : tone = 8'd173;
            4'd3 : tone = 8'd187;
            4'd4 : tone = 8'd192;
            4'd5 : tone = 8'd187;
            4'd6 : tone = 8'd173;
            4'd7 : tone = 8'd152;
            4'd8 : tone = 8'd128;
            4'd9 : tone = 8'd104;
            4'd10: tone = 8'd83;
            4'd11: tone = 8'd69;
            4'd12: tone = 8'd64;
            4'd13: tone = 8'd69;
            4'd14: tone = 8'd83;
            4'd15: tone = 8'd104;
        endcase
    end

    reg  [12:0] div_cnt;
    reg         tx_start;
    wire        tx_busy;

    always @(posedge clk or negedge srst_n) begin
        if (!srst_n) begin
            div_cnt  <= 13'd0;
            phase    <= 4'd0;
            tx_start <= 1'b0;
        end else begin
            tx_start <= 1'b0;
            if (div_cnt == 13'd6143) begin
                div_cnt <= 13'd0;
                if (!tx_busy) begin
                    tx_start <= 1'b1;
                    phase    <= phase + 4'd1;
                end
            end else begin
                div_cnt <= div_cnt + 13'd1;
            end
        end
    end

    uart_tx #(.CLK_FREQ(50_000_000), .BAUD_RATE(115_200)) u_uart (
        .clk(clk), .rst_n(srst_n),
        .tx_data(tone), .tx_start(tx_start),
        .tx_busy(tx_busy), .txd(uart_txd)
    );

    reg [24:0] blink;
    always @(posedge clk or negedge srst_n)
        if (!srst_n) blink <= 25'd0;
        else         blink <= blink + 1'b1;
    assign led = blink[24];
endmodule
