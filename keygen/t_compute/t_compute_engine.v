module t_compute_engine (
    input  wire         clk,
    input  wire         rst_n,
    input  wire         start,
    input  wire [255:0] zeta,
    output wire         done,

    // Giao tiếp với key_pack_engine
    output wire [255:0] reg_rho,
    output wire [255:0] reg_K,
    output wire         shk256_free_for_pack,
    input  wire         pack_shk256_init,
    input  wire [63:0]  pack_shk256_in_data,
    input  wire [7:0]   pack_shk256_in_keep,
    input  wire         pack_shk256_in_valid,
    input  wire         pack_shk256_in_last,
    input  wire         pack_shk256_out_ready,
    output wire [63:0]  pack_shk256_out_data,
    output wire         pack_shk256_out_valid,
    output wire         pack_shk256_in_ready,

    output wire         s_orig_valid,
    output wire         s_orig_is_s2,
    output wire [2:0]   s_orig_3bit,
    output wire         t_coeff_valid,
    input  wire         t_coeff_ready,
    output wire [22:0]  t_coeff_data
);

    wire        shk256_init, shk256_in_valid, shk256_in_last, shk256_out_ready;
    wire [2:0]  shk256_in_sel;
    wire [3:0]  shk256_word_idx;
    wire        shk256_in_ready, shk256_out_valid;

    wire        rho_wr_en, rhop_wr_en, k_wr_en;
    wire [2:0]  seed_wr_idx;

    wire        gear256_load, gear256_step, gear256_empty, rej_bounded_ok;
    wire        s_wr_en, s_is_s2;
    wire [1:0]  s_poly_idx;
    wire [7:0]  s_wr_addr;

    wire        shk128_init, shk128_in_valid, shk128_in_last, shk128_out_ready;
    wire [2:0]  shk128_in_sel;
    wire [1:0]  a_i_idx, a_j_idx;
    wire        shk128_in_ready, shk128_out_valid;

    wire        gear128_load, gear128_step, gear128_has_24b, rej_ntt_ok;
    wire        a_wr_en, a_wr_bank;
    wire [7:0]  a_wr_addr;

    wire        alu_start, mac_first, a_rd_bank, alu_done;
    wire [1:0]  alu_mode, active_s1_idx;

    wire [1:0]  t_out_poly_idx;
    wire [7:0]  t_out_coeff_idx;
    wire        t_stream_en;

    t_compute_ctrl u_ctrl (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .start                 (start),
        .done                  (done),
        .shk256_init           (shk256_init),
        .shk256_in_valid       (shk256_in_valid),
        .shk256_in_last        (shk256_in_last),
        .shk256_out_ready      (shk256_out_ready),
        .shk256_in_sel         (shk256_in_sel),
        .shk256_word_idx       (shk256_word_idx),
        .shk256_in_ready       (shk256_in_ready),
        .shk256_out_valid      (shk256_out_valid),
        .rho_wr_en             (rho_wr_en),
        .rhop_wr_en            (rhop_wr_en),
        .k_wr_en               (k_wr_en),
        .seed_wr_idx           (seed_wr_idx),
        .shk256_free_for_pack  (shk256_free_for_pack),
        .gear256_load          (gear256_load),
        .gear256_step          (gear256_step),
        .gear256_empty         (gear256_empty),
        .rej_bounded_ok        (rej_bounded_ok),
        .s_wr_en               (s_wr_en),
        .s_is_s2               (s_is_s2),
        .s_poly_idx            (s_poly_idx),
        .s_wr_addr             (s_wr_addr),
        .shk128_init           (shk128_init),
        .shk128_in_valid       (shk128_in_valid),
        .shk128_in_last        (shk128_in_last),
        .shk128_out_ready      (shk128_out_ready),
        .shk128_in_sel         (shk128_in_sel),
        .a_i_idx               (a_i_idx),
        .a_j_idx               (a_j_idx),
        .shk128_in_ready       (shk128_in_ready),
        .shk128_out_valid      (shk128_out_valid),
        .gear128_load          (gear128_load),
        .gear128_step          (gear128_step),
        .gear128_has_24b       (gear128_has_24b),
        .rej_ntt_ok            (rej_ntt_ok),
        .a_wr_en               (a_wr_en),
        .a_wr_bank             (a_wr_bank),
        .a_wr_addr             (a_wr_addr),
        .alu_start             (alu_start),
        .alu_mode              (alu_mode),
        .mac_first             (mac_first),
        .active_s1_idx         (active_s1_idx),
        .a_rd_bank             (a_rd_bank),
        .alu_done              (alu_done),
        .t_out_poly_idx        (t_out_poly_idx),
        .t_out_coeff_idx       (t_out_coeff_idx),
        .t_stream_en           (t_stream_en),
        .t_coeff_valid         (t_coeff_valid),
        .t_coeff_ready         (t_coeff_ready)
    );

    t_compute_datapath u_datapath (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .zeta                  (zeta),
        .shk256_init           (shk256_init),
        .shk256_in_valid       (shk256_in_valid),
        .shk256_in_last        (shk256_in_last),
        .shk256_out_ready      (shk256_out_ready),
        .shk256_in_sel         (shk256_in_sel),
        .shk256_word_idx       (shk256_word_idx),
        .shk256_in_ready       (shk256_in_ready),
        .shk256_out_valid      (shk256_out_valid),
        .rho_wr_en             (rho_wr_en),
        .rhop_wr_en            (rhop_wr_en),
        .k_wr_en               (k_wr_en),
        .seed_wr_idx           (seed_wr_idx),
        .gear256_load          (gear256_load),
        .gear256_step          (gear256_step),
        .gear256_empty         (gear256_empty),
        .rej_bounded_ok        (rej_bounded_ok),
        .s_wr_en               (s_wr_en),
        .s_is_s2               (s_is_s2),
        .s_poly_idx            (s_poly_idx),
        .s_wr_addr             (s_wr_addr),
        .shk128_init           (shk128_init),
        .shk128_in_valid       (shk128_in_valid),
        .shk128_in_last        (shk128_in_last),
        .shk128_out_ready      (shk128_out_ready),
        .shk128_in_sel         (shk128_in_sel),
        .a_i_idx               (a_i_idx),
        .a_j_idx               (a_j_idx),
        .shk128_in_ready       (shk128_in_ready),
        .shk128_out_valid      (shk128_out_valid),
        .gear128_load          (gear128_load),
        .gear128_step          (gear128_step),
        .gear128_has_24b       (gear128_has_24b),
        .rej_ntt_ok            (rej_ntt_ok),
        .a_wr_en               (a_wr_en),
        .a_wr_bank             (a_wr_bank),
        .a_wr_addr             (a_wr_addr),
        .alu_start             (alu_start),
        .alu_mode              (alu_mode),
        .mac_first             (mac_first),
        .active_s1_idx         (active_s1_idx),
        .a_rd_bank             (a_rd_bank),
        .alu_done              (alu_done),
        .t_out_poly_idx        (t_out_poly_idx),
        .t_out_coeff_idx       (t_out_coeff_idx),
        .t_stream_en           (t_stream_en),
        .t_coeff_valid         (t_coeff_valid),
        .t_coeff_data          (t_coeff_data),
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
        .s_orig_3bit           (s_orig_3bit)
    );

endmodule
