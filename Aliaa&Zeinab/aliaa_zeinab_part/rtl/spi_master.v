`timescale 1ns/1ps
// Byte-stream SPI Master (Mode 0: CPOL=0, CPHA=0).
// CLK_DIV = 16 -> 3.125 MHz SCLK from 50 MHz system clock.
module spi_master #(
    parameter CLK_DIV = 16  // must be even, >= 8
)(
    input  wire       clk,
    input  wire       rst_n,
    input  wire [7:0] in_data,
    input  wire       in_valid,
    input  wire       in_last,   // assert with final byte of packet to release cs_n
    output wire       in_ready,
    output wire       busy,
    output reg        sclk,
    output reg        mosi,
    output reg        cs_n
);
    localparam HALF_DIV = CLK_DIV / 2;

    localparam [2:0]
        ST_IDLE      = 3'd0,
        ST_SETUP     = 3'd1,
        ST_HIGH      = 3'd2,
        ST_LOW       = 3'd3,
        ST_WAIT_NEXT = 3'd4,
        ST_END       = 3'd5,
        ST_GAP       = 3'd6;

    reg [2:0] state;
    reg [7:0] shreg;
    reg [2:0] bit_cnt;
    reg [7:0] div_cnt;
    reg       last_byte;

    assign in_ready = (state == ST_IDLE) || (state == ST_WAIT_NEXT);
    assign busy     = (state != ST_IDLE);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state     <= ST_IDLE;
            shreg     <= 8'd0;
            bit_cnt   <= 3'd0;
            div_cnt   <= 8'd0;
            last_byte <= 1'b0;
            sclk      <= 1'b0;
            mosi      <= 1'b0;
            cs_n      <= 1'b1;
        end else begin
            case (state)
                ST_IDLE: begin
                    sclk <= 1'b0;
                    cs_n <= 1'b1;
                    if (in_valid) begin
                        shreg     <= in_data;
                        last_byte <= in_last;
                        mosi      <= in_data[7];
                        cs_n      <= 1'b0;
                        bit_cnt   <= 3'd0;
                        div_cnt   <= 8'd0;
                        state     <= ST_SETUP;
                    end
                end

                ST_SETUP: begin
                    if (div_cnt == HALF_DIV - 1) begin
                        div_cnt <= 8'd0;
                        sclk    <= 1'b1;
                        state   <= ST_HIGH;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_HIGH: begin
                    if (div_cnt == HALF_DIV - 1) begin
                        div_cnt <= 8'd0;
                        sclk    <= 1'b0;
                        if (bit_cnt == 3'd7) begin
                            if (last_byte) state <= ST_END;
                            else           state <= ST_WAIT_NEXT;
                        end else begin
                            bit_cnt <= bit_cnt + 3'd1;
                            mosi    <= shreg[6];
                            shreg   <= {shreg[6:0], 1'b0};
                            state   <= ST_LOW;
                        end
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_LOW: begin
                    if (div_cnt == HALF_DIV - 1) begin
                        div_cnt <= 8'd0;
                        sclk    <= 1'b1;
                        state   <= ST_HIGH;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_WAIT_NEXT: begin
                    if (in_valid) begin
                        shreg     <= in_data;
                        last_byte <= in_last;
                        mosi      <= in_data[7];
                        bit_cnt   <= 3'd0;
                        div_cnt   <= 8'd0;
                        state     <= ST_LOW;
                    end
                end

                ST_END: begin
                    if (div_cnt == HALF_DIV - 1) begin
                        div_cnt <= 8'd0;
                        cs_n    <= 1'b1;
                        mosi    <= 1'b0;
                        state   <= ST_GAP;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                ST_GAP: begin
                    if (div_cnt == CLK_DIV - 1) begin
                        div_cnt <= 8'd0;
                        state   <= ST_IDLE;
                    end else begin
                        div_cnt <= div_cnt + 8'd1;
                    end
                end

                default: state <= ST_IDLE;
            endcase
        end
    end
endmodule
