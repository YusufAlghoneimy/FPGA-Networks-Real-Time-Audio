`timescale 1ns/1ps
// Both RZ-EasyFPGA wrappers connected by the three SPI wires (2 ns each),
// FPGA 1 crystal 100 ppm fast. Same mic model and self-checking DAC model as
// the other system tests. Checks that the wrappers pass audio through
// unchanged (every sample in order) and that the LEDs are active low:
// FPGA 2 LED1 lit (pin low) = playing, all other LEDs dark (pins high).
module tb_rz_uart;
    localparam real SIM_NS = 0.06e9;            // 60 ms

    reg clk_a = 0, clk_b = 0, rst_n = 0;
    always #9.999 clk_a = ~clk_a;
    always #10    clk_b = ~clk_b;

    wire mic_sck, mic_ws, mic_sd, sclk, mosi, cs_n;
    wire [3:0] led_a, led_b;
    rz_tx_top u_a (.clk(clk_a), .rst_n(rst_n), .mic_sd(mic_sd), .mic_sck(mic_sck), .mic_ws(mic_ws),
                   .spi_sclk(sclk), .spi_mosi(mosi), .spi_cs_n(cs_n), .led_n(led_a));
    wire w_sclk, w_mosi, w_cs;
    assign #2 w_sclk = sclk;
    assign #2 w_mosi = mosi;
    assign #2 w_cs   = cs_n;
    wire dac_bck, dac_lck, dac_din;
    wire uart_tx;
    rz_rx_uart_top u_b (.clk(clk_b), .rst_n(rst_n), .spi_sclk(w_sclk), .spi_mosi(w_mosi), .spi_cs_n(w_cs),
                   .dac_bck(dac_bck), .dac_lck(dac_lck), .dac_din(dac_din), .uart_tx(uart_tx), .led_n(led_b));

    // =====================================================================
    // Record every left sample the DAC pins carry (for the UART check)
    // =====================================================================
    reg [23:0] dacs [0:7999];
    integer    n_dacs = 0;
    reg        r_ws_last = 1'b1;
    integer    r_pos = 99;
    reg [23:0] r_sh = 24'd0;
    always @(posedge dac_bck) begin
        if (dac_lck !== r_ws_last) r_pos = 0; else r_pos = r_pos + 1;
        if (r_pos >= 1 && r_pos <= 24) r_sh = {r_sh[22:0], dac_din};
        if (r_pos == 24 && dac_lck == 1'b0 && n_dacs < 8000) begin
            dacs[n_dacs] = r_sh;
            n_dacs = n_dacs + 1;
        end
        r_ws_last = dac_lck;
    end

    // =====================================================================
    // UART receiver model, 921600 baud, 8N1, like the CP2102
    // =====================================================================
    localparam real BIT_NS = 1.0e9 / 921600.0;
    reg  [13:0] uarts [0:3999];
    integer     n_uarts = 0, n_frame_err = 0, n_sync_err = 0;
    reg  [7:0]  rxb, hi_byte;
    reg         have_hi = 0;
    integer     bi;
    initial begin : uart_rx
        forever begin
            @(negedge uart_tx);
            #(BIT_NS * 1.5);
            for (bi = 0; bi < 8; bi = bi + 1) begin
                rxb[bi] = uart_tx;
                #(BIT_NS);
            end
            if (uart_tx !== 1'b1) n_frame_err = n_frame_err + 1;    // stop bit
            if (rxb[7]) begin
                if (have_hi) n_sync_err = n_sync_err + 1;
                hi_byte = rxb;
                have_hi = 1;
            end else if (have_hi) begin
                if (n_uarts < 4000) uarts[n_uarts] = {hi_byte[6:0], rxb[6:0]};
                n_uarts = n_uarts + 1;
                have_hi = 0;
            end else n_sync_err = n_sync_err + 1;
            #(BIT_NS * 0.4);
        end
    end

    // expected UART value from two DAC samples: average, x8 with clipping, top 14 bits
    function [13:0] expect14;
        input [23:0] a, b;
        integer sa, sb, avg, g;
        begin
            sa = a[23] ? a - 16777216 : a;
            sb = b[23] ? b - 16777216 : b;
            avg = (sa + sb) >>> 1;
            g = avg * 8;
            if (g > 8388607)  g = 8388607;
            if (g < -8388608) g = -8388608;
            expect14 = (g >>> 10) & 14'h3FFF;
        end
    endfunction

    // =====================================================================
    // Mic model (Board A): sample n = (n * 9E3779B1)[23:0]
    // =====================================================================
    reg        m_ws_last = 1'b1;
    integer    m_pos     = 99;
    reg [31:0] m_n       = 32'd0;
    reg [31:0] m_prod;
    reg [23:0] m_word    = 24'd0;
    reg        m_sd      = 1'b0;
    assign mic_sd = m_sd;

    always @(posedge mic_sck) begin
        if (mic_ws !== m_ws_last) begin
            m_pos = 0;
            if (mic_ws == 1'b0) begin
                m_n    = m_n + 1;
                m_prod = m_n * 32'h9E3779B1;
                m_word = m_prod[23:0];
            end
        end else begin
            m_pos = m_pos + 1;
        end
        m_ws_last = mic_ws;
    end

    always @(negedge mic_sck) begin : mic_out
        integer k;
        k = m_pos + 1;
        if (m_ws_last == 1'b0 && k >= 1 && k <= 24)
            m_sd <= #30 m_word[24 - k];
        else
            m_sd <= #30 1'b0;
    end

    // =====================================================================
    // DAC model and checker (Board B)
    // Sample number n is recovered as (value * 8B2F51) mod 2^24.
    // Allowed steps from one played sample to the next:
    //   +1    normal
    //   +121   start of a packet that stands in for 1 missing packet
    //   +241  start of a packet that stands in for 2 missing packets
    //   -119   the same packet played again (the real copy after a stand-in)
    // =====================================================================
    reg        d_ws_last = 1'b1;
    integer    d_pos     = 99;
    reg [23:0] d_shreg   = 24'd0;
    reg [47:0] d_prod;
    integer    cur, prev = 0, run_ok = 0;
    integer    locked = 0, played = 0, steps_ok = 0;
    integer    fill_pkts = 0, n_back = 0, n_bad = 0, n_silent = 0;
    real       t_lock = 0.0;

    always @(posedge dac_bck) begin
        if (dac_lck !== d_ws_last) d_pos = 0;
        else                       d_pos = d_pos + 1;
        if (d_pos >= 1 && d_pos <= 24)
            d_shreg = {d_shreg[22:0], dac_din};
        if (d_pos == 24 && dac_lck == 1'b0) begin
            d_prod = d_shreg * 48'h8B2F51;
            cur    = d_prod[23:0];
            if (!locked) begin
                if (d_shreg != 24'd0 && run_ok == 1 && cur == prev + 1) begin
                    locked = 1;
                    t_lock = $realtime;
                    $display("playback locked onto the mic stream at %0.4f s (sample %0d)",
                             $realtime * 1.0e-9, cur);
                end
                run_ok = (d_shreg != 24'd0) ? 1 : 0;
                prev   = cur;
            end else begin
                played = played + 1;
                if (d_shreg == 24'd0) begin
                    n_silent = n_silent + 1;
                    if (n_silent <= 3)
                        $display("ERROR: silence in the output at %0.4f s", $realtime * 1.0e-9);
                end else begin
                    if (cur == prev + 1)        steps_ok  = steps_ok + 1;
                    else if (cur == prev + 81)  fill_pkts = fill_pkts + 1;
                    else if (cur == prev + 161) fill_pkts = fill_pkts + 2;
                    else if (cur == prev - 79)  n_back    = n_back + 1;
                    else begin
                        n_bad = n_bad + 1;
                        if (n_bad <= 5)
                            $display("ERROR: played sample %0d right after %0d at %0.4f s",
                                     cur, prev, $realtime * 1.0e-9);
                    end
                    if (cur != prev + 1)
                        $display("  concealment step %0d -> %0d at %0.4f s",
                                 prev, cur, $realtime * 1.0e-9);
                    prev = cur;
                end
            end
        end
        d_ws_last = dac_lck;
    end

    integer errors = 0;
    initial begin
        #200 rst_n = 1'b1;
        #(SIM_NS);
        $display("--- tb_rz_uart ---");
        $display("played %0d samples after lock: %0d in order, %0d bad, %0d silent",
                 played, steps_ok, n_bad, n_silent);
        $display("FPGA 1 LED pins %b (all 1 = all dark), FPGA 2 LED pins %b (1110 = only LED1 lit)",
                 led_a, led_b);
        if (!locked || played < 2000)                 begin errors = errors + 1; $display("ERROR: too little playback"); end
        if (n_bad != 0 || n_silent != 0 || fill_pkts != 0 || n_back != 0)
                                                      begin errors = errors + 1; $display("ERROR: samples not in order"); end
        if (led_a !== 4'b1111)                        begin errors = errors + 1; $display("ERROR: FPGA 1 LEDs"); end
        if (led_b !== 4'b1110)                        begin errors = errors + 1; $display("ERROR: FPGA 2 LEDs"); end
        begin : uart_check
            integer off, j, bad, best_bad, best_off, nz;
            best_bad = 1 << 30; best_off = -1;
            for (off = 0; off < 4; off = off + 1) begin
                bad = 0;
                for (j = 0; j < n_uarts && j < 4000 && 2*j+off+1 < n_dacs; j = j + 1)
                    if (uarts[j] !== expect14(dacs[2*j+off], dacs[2*j+off+1])) bad = bad + 1;
                if (bad < best_bad) begin best_bad = bad; best_off = off; end
            end
            nz = 0;
            for (j = 0; j < n_uarts && j < 4000; j = j + 1) if (uarts[j] != 14'd0) nz = nz + 1;
            $display("UART: %0d samples received (%0d non-zero), %0d framing errors, %0d sync errors",
                     n_uarts, nz, n_frame_err, n_sync_err);
            $display("UART: compared against the DAC stream (pair offset %0d): %0d mismatches",
                     best_off, best_bad);
            $display("UART rate: %0d samples in %0.1f ms = %0.0f per second (expected 24414)",
                     n_uarts, SIM_NS * 1.0e-6, n_uarts / (SIM_NS * 1.0e-9));
            if (n_uarts < 1000)                  begin errors = errors + 1; $display("ERROR: too few UART samples"); end
            if (nz < 500)                        begin errors = errors + 1; $display("ERROR: UART carries no audio"); end
            if (best_bad != 0)                   begin errors = errors + 1; $display("ERROR: UART samples differ from the DAC stream"); end
            if (n_frame_err != 0 || n_sync_err != 0) begin errors = errors + 1; $display("ERROR: UART framing"); end
        end
        if (errors == 0) $display("PASS: receiver plays in order, UART carries the same audio, LEDs active low");
        else             $display("FAIL: %0d errors", errors);
        $finish;
    end
endmodule
