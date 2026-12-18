`timescale 1ns/1ps
`include "../../dilithium_params.vh"

module tb_t_compute_engine;
    reg          clk, rst_n, start;
    reg  [255:0] zeta;
    wire         done;

    wire [255:0] reg_rho, reg_K;
    wire         shk256_free_for_pack;
    reg          pack_shk256_init, pack_shk256_in_valid, pack_shk256_in_last, pack_shk256_out_ready;
    reg  [63:0]  pack_shk256_in_data;
    reg  [7:0]   pack_shk256_in_keep;
    wire [63:0]  pack_shk256_out_data;
    wire         pack_shk256_out_valid, pack_shk256_in_ready;

    wire         s_orig_valid, s_orig_is_s2;
    wire [2:0]   s_orig_3bit;
    wire         t_coeff_valid;
    reg          t_coeff_ready;
    wire [22:0]  t_coeff_data;

    integer s_cnt = 0;
    integer t_cnt = 0;
    integer cyc_cnt = 0;
    integer errors = 0;

    t_compute_engine dut (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .start                 (start),
        .zeta                  (zeta),
        .done                  (done),
        .reg_rho               (reg_rho),
        .reg_K                 (reg_K),
        .shk256_free_for_pack  (shk256_free_for_pack),
        .pack_shk256_init      (pack_shk256_init),
        .pack_shk256_in_data   (pack_shk256_in_data),
        .pack_shk256_in_keep   (pack_shk256_in_keep),
        .pack_shk256_in_valid  (pack_shk256_in_valid),
        .pack_shk256_in_last   (pack_shk256_in_last),
        .pack_shk256_out_ready (pack_shk256_out_ready),
        .pack_shk256_out_data  (pack_shk256_out_data),
        .pack_shk256_out_valid (pack_shk256_out_valid),
        .pack_shk256_in_ready  (pack_shk256_in_ready),
        .s_orig_valid          (s_orig_valid),
        .s_orig_is_s2          (s_orig_is_s2),
        .s_orig_3bit           (s_orig_3bit),
        .t_coeff_valid         (t_coeff_valid),
        .t_coeff_ready         (t_coeff_ready),
        .t_coeff_data          (t_coeff_data)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (rst_n) cyc_cnt <= cyc_cnt + 1;
        if (s_orig_valid) begin
            s_cnt <= s_cnt + 1;
            if (s_orig_3bit > 3'd4) begin
                $display("[FAIL] s_orig_3bit out of range [0..4]: %0d", s_orig_3bit);
                errors = errors + 1;
            end
        end
        if (t_coeff_valid && t_coeff_ready) begin
            t_cnt <= t_cnt + 1;
            if (t_coeff_data >= `DILITHIUM_Q) begin
                $display("[FAIL] t_coeff_data >= Q: %0d", t_coeff_data);
                errors = errors + 1;
            end
        end
    end

    initial begin
        rst_n = 0; start = 0;
        zeta = 256'h000102030405060708090a0b0c0d0e0f101112131415161718191a1b1c1d1e1f;
        pack_shk256_init = 0; pack_shk256_in_valid = 0; pack_shk256_in_last = 0;
        pack_shk256_out_ready = 0; pack_shk256_in_data = 0; pack_shk256_in_keep = 8'hFF;
        t_coeff_ready = 1'b1;

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        @(negedge clk); start = 1'b1;
        @(negedge clk); start = 1'b0;

        // Chờ đến khi xong pha lấy mẫu s1, s2
        wait(shk256_free_for_pack == 1'b1);
        $display("[INFO] shk256_free_for_pack asserted at cycle %0d (s_cnt=%0d)", cyc_cnt, s_cnt);

        // Chèn thử 3 nhịp backpressure khi nhận t
        wait(t_coeff_valid == 1'b1);
        repeat(10) @(posedge clk);
        @(negedge clk) t_coeff_ready = 1'b0;
        repeat(3) @(posedge clk);
        @(negedge clk) t_coeff_ready = 1'b1;

        wait(done == 1'b1);
        @(posedge clk);

        if (s_cnt !== 2048) begin
            $display("[FAIL] Expected 2048 s_orig coeffs, got %0d", s_cnt);
            errors = errors + 1;
        end
        if (t_cnt !== 1024) begin
            $display("[FAIL] Expected 1024 t coeffs, got %0d", t_cnt);
            errors = errors + 1;
        end
        if (reg_rho === 256'd0 || reg_K === 256'd0) begin
            $display("[FAIL] reg_rho or reg_K remained zero!");
            errors = errors + 1;
        end

        if (errors == 0)
            $display("[PASS] tb_t_compute_engine: s_cnt=%0d, t_cnt=%0d, cycles=%0d!", s_cnt, t_cnt, cyc_cnt);
        else
            $display("[FAIL] tb_t_compute_engine: %0d errors!", errors);
        $finish;
    end
endmodule
