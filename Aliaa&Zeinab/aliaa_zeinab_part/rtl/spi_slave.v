`timescale 1ns/1ps
// Byte-oriented SPI Slave (Mode 0 default: CPOL=0, CPHA=0).
// Synchronizes external SPI lines into the 50 MHz clock domain and outputs
// 1-cycle out_valid / out_sof / out_eof pulses for spi_pkt_parser.
module spi_slave #(
    parameter DATA_WIDTH = 8,
    parameter CPOL       = 0,
    parameter CPHA       = 0
)(
    input  wire                  clk,        // 50 MHz system clock
    input  wire                  rst_n,      // active-low clean reset
    input  wire                  sclk,
    input  wire                  mosi,
    input  wire                  cs_n,
    output reg  [DATA_WIDTH-1:0] out_data,
    output reg                   out_valid,  // 1-cycle pulse per received byte
    output wire                  out_sof,    // 1-cycle pulse on cs_n falling edge
    output wire                  out_eof     // 1-cycle pulse on cs_n rising edge
);
    localparam SHIFT_NUM = $clog2(DATA_WIDTH + 1);
    localparam CPOL_BIT  = (CPOL != 0) ? 1'b1 : 1'b0;

    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg sclk_m, sclk_a, sclk_b;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg cs_m, cs_a, cs_b;
    (* altera_attribute = "-name SYNCHRONIZER_IDENTIFICATION FORCED_IF_ASYNCHRONOUS" *)
    reg mosi_m, mosi_s;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sclk_m <= CPOL_BIT; sclk_a <= CPOL_BIT; sclk_b <= CPOL_BIT;
            cs_m   <= 1'b1;     cs_a   <= 1'b1;     cs_b   <= 1'b1;
            mosi_m <= 1'b0;     mosi_s <= 1'b0;
        end else begin
            sclk_m <= sclk; sclk_a <= sclk_m; sclk_b <= sclk_a;
            cs_m   <= cs_n; cs_a   <= cs_m;   cs_b   <= cs_a;
            mosi_m <= mosi; mosi_s <= mosi_m;
        end
    end

    wire sclk_posedge = ~sclk_b &  sclk_a;
    wire sclk_negedge =  sclk_b & ~sclk_a;
    assign out_sof    =  cs_b   & ~cs_a;
    assign out_eof    = ~cs_b   &  cs_a;

    wire sampl_en;
    generate
        if (CPHA == 0) assign sampl_en = sclk_posedge;
        else           assign sampl_en = sclk_negedge;
    endgenerate

    reg [DATA_WIDTH-1:0] shreg;
    reg [SHIFT_NUM-1:0]  sampl_num;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            shreg     <= {DATA_WIDTH{1'b0}};
            out_data  <= {DATA_WIDTH{1'b0}};
            sampl_num <= {SHIFT_NUM{1'b0}};
            out_valid <= 1'b0;
        end else begin
            out_valid <= 1'b0;
            if (cs_a) begin
                sampl_num <= {SHIFT_NUM{1'b0}};
            end else if (sampl_en) begin
                shreg <= {shreg[DATA_WIDTH-2:0], mosi_s};
                if (sampl_num == DATA_WIDTH - 1) begin
                    out_data  <= {shreg[DATA_WIDTH-2:0], mosi_s};
                    out_valid <= 1'b1;
                    sampl_num <= {SHIFT_NUM{1'b0}};
                end else begin
                    sampl_num <= sampl_num + 1'b1;
                end
            end
        end
    end
endmodule
