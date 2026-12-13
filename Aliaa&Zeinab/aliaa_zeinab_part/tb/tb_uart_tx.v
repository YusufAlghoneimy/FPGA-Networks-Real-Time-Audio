`timescale 1ns/1ps
// Self-checking testbench for uart_tx (115200 baud, 8N1).
module tb_uart_tx;
    reg clk = 0, rst_n = 0;
    always #10 clk = ~clk;

    localparam integer BIT_NS = (50_000_000 / 115_200) * 20;

    reg  [7:0] tx_data = 8'd0;
    reg        tx_start = 1'b0;
    wire       tx_busy, txd;

    uart_tx #(.CLK_FREQ(50_000_000), .BAUD_RATE(115_200)) dut (
        .clk(clk), .rst_n(rst_n),
        .tx_data(tx_data), .tx_start(tx_start),
        .tx_busy(tx_busy), .txd(txd)
    );

    reg [7:0] test_bytes [0:3];
    reg [7:0] rx_byte;
    integer i, b, errors = 0;

    initial begin
        test_bytes[0] = 8'h55;
        test_bytes[1] = 8'hA3;
        test_bytes[2] = 8'h00;
        test_bytes[3] = 8'hFF;

        #100 rst_n = 1;
        #200;

        for (i = 0; i < 4; i = i + 1) begin
            @(negedge clk);
            tx_data  = test_bytes[i];
            tx_start = 1'b1;
            @(negedge clk);
            tx_start = 1'b0;

            @(negedge txd);
            #(BIT_NS / 2);
            if (txd !== 1'b0) errors = errors + 1;
            for (b = 0; b < 8; b = b + 1) begin
                #BIT_NS;
                rx_byte[b] = txd;
            end
            #BIT_NS;
            if (txd !== 1'b1) errors = errors + 1;
            if (rx_byte !== test_bytes[i]) errors = errors + 1;
            else $display("ok   : UART byte %0d = %h", i, rx_byte);
            wait (!tx_busy);
            #1000;
        end

        if (errors == 0) $display("PASS: uart_tx, 4 bytes verified at 115200 baud");
        else             $display("FAIL: uart_tx, %0d errors", errors);
        $finish;
    end
endmodule
