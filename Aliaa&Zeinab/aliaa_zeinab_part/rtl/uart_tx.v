`timescale 1ns/1ps
// Standard 8N1 UART transmitter for CP2102 USB-to-TTL (default 115200 baud @ 50 MHz).
module uart_tx #(
    parameter CLK_FREQ  = 50_000_000,
    parameter BAUD_RATE = 115_200
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] tx_data,
    input  wire       tx_start,  // 1-cycle pulse when !tx_busy
    output reg        tx_busy,
    output reg        txd
);
    localparam integer CLKS_PER_BIT = CLK_FREQ / BAUD_RATE;

    reg [15:0] clk_cnt;
    reg [3:0]  bit_idx;
    reg [9:0]  shreg;            // {stop(1), data[7:0], start(0)}

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            tx_busy <= 1'b0;
            txd     <= 1'b1;
            clk_cnt <= 16'd0;
            bit_idx <= 4'd0;
            shreg   <= 10'h3FF;
        end else if (!tx_busy) begin
            txd <= 1'b1;
            if (tx_start) begin
                shreg   <= {1'b1, tx_data, 1'b0};
                tx_busy <= 1'b1;
                clk_cnt <= 16'd0;
                bit_idx <= 4'd0;
            end
        end else begin
            txd <= shreg[0];
            if (clk_cnt == CLKS_PER_BIT - 1) begin
                clk_cnt <= 16'd0;
                shreg   <= {1'b1, shreg[9:1]};
                if (bit_idx == 4'd9) begin
                    tx_busy <= 1'b0;
                end else begin
                    bit_idx <= bit_idx + 4'd1;
                end
            end else begin
                clk_cnt <= clk_cnt + 16'd1;
            end
        end
    end
endmodule
