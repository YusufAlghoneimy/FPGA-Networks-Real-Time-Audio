`timescale 1ns/1ps
// Jitter-buffered I2S playback with PI clock-drift tracking (DAC version).
// Prefetches sample 1 before asserting playing so startup never underruns.
// Matches rx_board_spi.v and tb_playback.v (target level = 300 samples).
module rx_playback #(
    parameter [10:0] TARGET_LEVEL = 11'd300
)(
    input  wire               clk,
    input  wire               rst_n,
    // sync_fifo read side
    input  wire [10:0]        level,
    input  wire               rempty,
    output reg                rinc,
    input  wire [23:0]        rdata,
    input  wire               rvalid,
    // I2S DAC outputs
    output wire               bclk,
    output wire               ws,
    output wire               dac_sd,
    // Diagnostics
    output reg                playing,
    output reg  [15:0]        underruns,
    output reg  [10:0]        avg_level,
    output reg  signed [31:0] rate_adj
);
    localparam signed [31:0] NOMINAL_STEP = 32'sd536870912; // 2^29 -> 48.828 kHz
    localparam signed [31:0] MAX_ADJ      = 32'sd2097152;   // +/-3906 ppm clamp

    wire [31:0] nco_step = NOMINAL_STEP + rate_adj;
    wire        bclk_rise, bclk_fall, sample_taken;
    wire [5:0]  bit_idx;

    i2s_clkgen_nco u_nco (
        .clk(clk), .rst_n(rst_n), .step(nco_step),
        .bclk(bclk), .ws(ws),
        .bclk_rise(bclk_rise), .bclk_fall(bclk_fall), .bit_idx(bit_idx)
    );

    reg [23:0] cur_sample;
    reg        sample_ready, fetch_pending;

    wire [23:0] tx_sample = (playing && sample_ready) ? cur_sample : 24'd0;

    i2s_tx u_tx (
        .clk(clk), .rst_n(rst_n), .bclk_fall(bclk_fall), .bit_idx(bit_idx),
        .sample_in(tx_sample), .sample_taken(sample_taken), .sd(dac_sd)
    );

    // 120-sample level averager + 3-stage PI pipeline (upd[2] observed by tb_playback)
    reg [6:0]         avg_cnt;
    reg [17:0]        lvl_sum, lvl_sum_lat;
    reg [2:0]         upd;
    reg signed [11:0] err;
    reg signed [31:0] integ;

    wire [26:0]        div120_prod = (lvl_sum_lat * 9'd273) + 27'd16384; // rounded /120
    wire signed [31:0] err32       = {{20{err[11]}}, err};
    wire signed [31:0] integ_next  = integ + (err32 <<< 14);             // Ki = 2^14
    wire signed [31:0] pi_next     = integ_next + (err32 <<< 18);        // Kp = 2^18

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            playing       <= 1'b0;
            underruns     <= 16'd0;
            rinc          <= 1'b0;
            cur_sample    <= 24'd0;
            sample_ready  <= 1'b0;
            fetch_pending <= 1'b0;
            avg_cnt       <= 7'd0;
            lvl_sum       <= 18'd0;
            lvl_sum_lat   <= 18'd0;
            avg_level     <= 11'd0;
            upd           <= 3'd0;
            err           <= 12'sd0;
            integ         <= 32'sd0;
            rate_adj      <= 32'sd0;
        end else begin
            rinc   <= 1'b0;
            upd[0] <= 1'b0;
            upd[1] <= upd[0];
            upd[2] <= upd[1];

            if (rvalid) begin
                cur_sample    <= rdata;
                sample_ready  <= 1'b1;
                fetch_pending <= 1'b0;
            end

            if (!playing) begin
                if (level >= TARGET_LEVEL) begin
                    if (sample_ready) begin
                        playing <= 1'b1;
                    end else if (!fetch_pending && !rempty) begin
                        rinc          <= 1'b1;
                        fetch_pending <= 1'b1;
                    end
                end
            end else begin
                if (!sample_ready && !fetch_pending && !rempty) begin
                    rinc          <= 1'b1;
                    fetch_pending <= 1'b1;
                end

                if (sample_taken) begin
                    if (sample_ready) begin
                        sample_ready <= 1'b0;
                        if (!rempty && !fetch_pending) begin
                            rinc          <= 1'b1;
                            fetch_pending <= 1'b1;
                        end
                    end else begin
                        underruns <= underruns + 16'd1;
                    end

                    if (avg_cnt == 7'd119) begin
                        lvl_sum_lat <= lvl_sum + {7'd0, level};
                        lvl_sum     <= 18'd0;
                        avg_cnt     <= 7'd0;
                        upd[0]      <= 1'b1;
                    end else begin
                        lvl_sum <= lvl_sum + {7'd0, level};
                        avg_cnt <= avg_cnt + 7'd1;
                    end
                end
            end

            if (upd[0]) begin
                avg_level <= div120_prod[25:15];
                err       <= $signed({1'b0, div120_prod[25:15]}) - $signed({1'b0, TARGET_LEVEL});
            end

            if (upd[1]) begin
                if      (integ_next >  MAX_ADJ) integ <=  MAX_ADJ;
                else if (integ_next < -MAX_ADJ) integ <= -MAX_ADJ;
                else                            integ <= integ_next;

                if      (pi_next >  MAX_ADJ) rate_adj <=  MAX_ADJ;
                else if (pi_next < -MAX_ADJ) rate_adj <= -MAX_ADJ;
                else                         rate_adj <= pi_next;
            end
        end
    end
endmodule
