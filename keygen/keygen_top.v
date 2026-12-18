module keygen_top (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    input  wire [255:0] zeta,

    // Cổng ghi pk (164 từ 64-bit) & sk (320 từ 64-bit)
    output wire         pk_wr_en,
    output wire [7:0]   pk_wr_addr,
    output wire [63:0]  pk_wr_data,
    output wire         sk_wr_en,
    output wire [8:0]   sk_wr_addr,
    output wire [63:0]  sk_wr_data,
    output wire         done
);

    wire [255:0] reg_rho, reg_K;
    wire         shk256_free_for_pack;
    wire         pack_shk256_init, pack_shk256_in_valid, pack_shk256_in_last, pack_shk256_out_ready;
    wire [63:0]  pack_shk256_in_data, pack_shk256_out_data;
    wire [7:0]   pack_shk256_in_keep;
    wire         pack_shk256_out_valid, pack_shk256_in_ready;
    wire         s_orig_valid, s_orig_is_s2;
    wire [2:0]   s_orig_3bit;
    wire         t_coeff_valid, t_coeff_ready;
    wire [22:0]  t_coeff_data;
    wire         t_compute_done;

    t_compute_engine u_t_compute (
        .clk                  (clk),
        .rst_n                (rst_n),
        .start                (start),
        .zeta                 (zeta),
        .done                 (t_compute_done),
        .reg_rho              (reg_rho),
        .reg_K                (reg_K),
        .shk256_free_for_pack (shk256_free_for_pack),
        .pack_shk256_init     (pack_shk256_init),
        .pack_shk256_in_data  (pack_shk256_in_data),
        .pack_shk256_in_keep  (pack_shk256_in_keep),
        .pack_shk256_in_valid (pack_shk256_in_valid),
        .pack_shk256_in_last  (pack_shk256_in_last),
        .pack_shk256_out_ready(pack_shk256_out_ready),
        .pack_shk256_out_data (pack_shk256_out_data),
        .pack_shk256_out_valid(pack_shk256_out_valid),
        .pack_shk256_in_ready (pack_shk256_in_ready),
        .s_orig_valid         (s_orig_valid),
        .s_orig_is_s2         (s_orig_is_s2),
        .s_orig_3bit          (s_orig_3bit),
        .t_coeff_valid        (t_coeff_valid),
        .t_coeff_ready        (t_coeff_ready),
        .t_coeff_data         (t_coeff_data)
    );

    key_pack_engine u_key_pack (
        .clk                  (clk),
        .rst_n                (rst_n),
        .shk256_free_for_pack (shk256_free_for_pack),
        .reg_rho              (reg_rho),
        .reg_K                (reg_K),
        .s_orig_valid         (s_orig_valid),
        .s_orig_3bit          (s_orig_3bit),
        .t_coeff_valid        (t_coeff_valid),
        .t_coeff_ready        (t_coeff_ready),
        .t_coeff_data         (t_coeff_data),
        .pack_shk256_init     (pack_shk256_init),
        .pack_shk256_in_data  (pack_shk256_in_data),
        .pack_shk256_in_keep  (pack_shk256_in_keep),
        .pack_shk256_in_valid (pack_shk256_in_valid),
        .pack_shk256_in_last  (pack_shk256_in_last),
        .pack_shk256_out_ready(pack_shk256_out_ready),
        .pack_shk256_out_data (pack_shk256_out_data),
        .pack_shk256_out_valid(pack_shk256_out_valid),
        .pack_shk256_in_ready (pack_shk256_in_ready),
        .pk_wr_en             (pk_wr_en),
        .pk_wr_addr           (pk_wr_addr),
        .pk_wr_data           (pk_wr_data),
        .sk_wr_en             (sk_wr_en),
        .sk_wr_addr           (sk_wr_addr),
        .sk_wr_data           (sk_wr_data),
        .done                 (done)
    );

endmodule


