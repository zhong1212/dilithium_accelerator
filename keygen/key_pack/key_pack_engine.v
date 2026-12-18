module key_pack_engine (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         shk256_free_for_pack,
    input  wire [255:0] reg_rho,
    input  wire [255:0] reg_K,
    input  wire         s_orig_valid,
    input  wire [2:0]   s_orig_3bit,
    input  wire         t_coeff_valid,
    output wire         t_coeff_ready,
    input  wire [22:0]  t_coeff_data,

    output wire         pack_shk256_init,
    output wire [63:0]  pack_shk256_in_data,
    output wire [7:0]   pack_shk256_in_keep,
    output wire         pack_shk256_in_valid,
    output wire         pack_shk256_in_last,
    output wire         pack_shk256_out_ready,
    input  wire [63:0]  pack_shk256_out_data,
    input  wire         pack_shk256_out_valid,
    input  wire         pack_shk256_in_ready,

    output wire         pk_wr_en,
    output wire [7:0]   pk_wr_addr,
    output wire [63:0]  pk_wr_data,
    output wire         sk_wr_en,
    output wire [8:0]   sk_wr_addr,
    output wire [63:0]  sk_wr_data,
    output wire         done
);

    wire       t1_word_ready, t0_word_ready, s_word_ready;
    wire       pk_src_is_rho, sk_is_tr, t1_pop, t0_pop, s_pop;
    wire [1:0] rho_word_idx, sk_src_sel;

    key_pack_ctrl u_ctrl (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .shk256_free_for_pack  (shk256_free_for_pack),
        .t_coeff_valid         (t_coeff_valid),
        .t_coeff_ready         (t_coeff_ready),
        .done                  (done),
        .t1_word_ready         (t1_word_ready),
        .t0_word_ready         (t0_word_ready),
        .s_word_ready          (s_word_ready),
        .pack_shk256_in_ready  (pack_shk256_in_ready),
        .pack_shk256_out_valid (pack_shk256_out_valid),
        .pack_shk256_init      (pack_shk256_init),
        .pack_shk256_in_valid  (pack_shk256_in_valid),
        .pack_shk256_in_last   (pack_shk256_in_last),
        .pack_shk256_out_ready (pack_shk256_out_ready),
        .pk_src_is_rho         (pk_src_is_rho),
        .rho_word_idx          (rho_word_idx),
        .pk_wr_en              (pk_wr_en),
        .pk_wr_addr            (pk_wr_addr),
        .sk_wr_en              (sk_wr_en),
        .sk_wr_addr            (sk_wr_addr),
        .sk_src_sel            (sk_src_sel),
        .sk_is_tr              (sk_is_tr),
        .t1_pop                (t1_pop),
        .t0_pop                (t0_pop),
        .s_pop                 (s_pop)
    );

    key_pack_datapath u_datapath (
        .clk                  (clk),
        .rst_n                (rst_n),
        .reg_rho              (reg_rho),
        .reg_K                (reg_K),
        .s_orig_valid         (s_orig_valid),
        .s_orig_3bit          (s_orig_3bit),
        .t_coeff_valid        (t_coeff_valid),
        .t_coeff_ready        (t_coeff_ready),
        .t_coeff_data         (t_coeff_data),
        .pk_src_is_rho        (pk_src_is_rho),
        .rho_word_idx         (rho_word_idx),
        .sk_src_sel           (sk_src_sel),
        .sk_is_tr             (sk_is_tr),
        .t1_pop               (t1_pop),
        .t0_pop               (t0_pop),
        .s_pop                (s_pop),
        .t1_word_ready        (t1_word_ready),
        .t0_word_ready        (t0_word_ready),
        .s_word_ready         (s_word_ready),
        .pack_shk256_in_data  (pack_shk256_in_data),
        .pack_shk256_in_keep  (pack_shk256_in_keep),
        .pack_shk256_out_data (pack_shk256_out_data),
        .pk_wr_data           (pk_wr_data),
        .sk_wr_data           (sk_wr_data)
    );

endmodule
