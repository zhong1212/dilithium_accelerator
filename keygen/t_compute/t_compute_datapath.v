`include "../../dilithium_params.vh"

module t_compute_datapath (
    input  wire         clk,
    input  wire         rst_n,
    input  wire [255:0] zeta,

    // Điều khiển từ t_compute_ctrl
    input  wire         shk256_init,
    input  wire         shk256_in_valid,
    input  wire         shk256_in_last,
    input  wire         shk256_out_ready,
    input  wire [2:0]   shk256_in_sel,
    input  wire [3:0]   shk256_word_idx,
    output wire         shk256_in_ready,
    output wire         shk256_out_valid,

    input  wire         rho_wr_en,
    input  wire         rhop_wr_en,
    input  wire         k_wr_en,
    input  wire [2:0]   seed_wr_idx,

    input  wire         gear256_load,
    input  wire         gear256_step,
    output wire         gear256_empty,
    output wire         rej_bounded_ok,
    input  wire         s_wr_en,
    input  wire         s_is_s2,
    input  wire [1:0]   s_poly_idx,
    input  wire [7:0]   s_wr_addr,

    input  wire         shk128_init,
    input  wire         shk128_in_valid,
    input  wire         shk128_in_last,
    input  wire         shk128_out_ready,
    input  wire [2:0]   shk128_in_sel,
    input  wire [1:0]   a_i_idx,
    input  wire [1:0]   a_j_idx,
    output wire         shk128_in_ready,
    output wire         shk128_out_valid,

    input  wire         gear128_load,
    input  wire         gear128_step,
    output wire         gear128_has_24b,
    output wire         rej_ntt_ok,
    input  wire         a_wr_en,
    input  wire         a_wr_bank,
    input  wire [7:0]   a_wr_addr,

    input  wire         alu_start,
    input  wire [1:0]   alu_mode,
    input  wire         mac_first,
    input  wire [1:0]   active_s1_idx,
    input  wire         a_rd_bank,
    output wire         alu_done,

    input  wire [1:0]   t_out_poly_idx,
    input  wire [7:0]   t_out_coeff_idx,
    input  wire         t_stream_en,
    input  wire         t_coeff_valid,
    output wire [22:0]  t_coeff_data,

    // Cổng xuất cho key_pack_engine & mượn u_keccak_256
    output reg  [255:0] reg_rho,
    output reg  [255:0] reg_K,
    input  wire         shk256_free_for_pack,
    input  wire         pack_shk256_init,
    input  wire [63:0]  pack_shk256_in_data,
    input  wire [7:0]   pack_shk256_in_keep,
    input  wire         pack_shk256_in_valid,
    input  wire         pack_shk256_in_last,
    input  wire         pack_shk256_out_ready,
    output wire [63:0]  pack_shk256_out_data,
    output wire         pack_shk256_out_valid,
    output wire         pack_shk256_in_ready,

    // Xuất bản gốc s1, s2 (3-bit) ngay khi lấy mẫu xong để đóng gói sk
    output wire         s_orig_valid,
    output wire         s_orig_is_s2,
    output wire [2:0]   s_orig_3bit
);

    localparam [22:0] Q = `DILITHIUM_Q;
    reg [511:0] reg_rho_prime;

    // -------------------------------------------------------------------------
    // 1. Lõi u_keccak_256 (SHAKE-256, mode = 4'd9) với MUX nhượng quyền
    // -------------------------------------------------------------------------
    reg [63:0] shk256_ctrl_in_data;
    reg [7:0]  shk256_ctrl_in_keep;

    always @(*) begin
        shk256_ctrl_in_data = 64'd0;
        shk256_ctrl_in_keep = 8'hFF;
        case (shk256_in_sel)
            3'd0: shk256_ctrl_in_data = zeta[shk256_word_idx[1:0]*64 +: 64];
            3'd1: begin
                shk256_ctrl_in_data = {48'd0, 8'h04, 8'h04}; // k=4, l=4
                shk256_ctrl_in_keep = 8'b0000_0011;
            end
            3'd2: shk256_ctrl_in_data = reg_rho_prime[shk256_word_idx[2:0]*64 +: 64];
            3'd3: begin
                shk256_ctrl_in_data = {48'd0, 8'h00, 5'd0, s_is_s2, s_poly_idx}; // nonce 2B LE
                shk256_ctrl_in_keep = 8'b0000_0011;
            end
        endcase
    end

    wire        shk256_mux_init      = shk256_free_for_pack ? pack_shk256_init      : shk256_init;
    wire [63:0] shk256_mux_in_data   = shk256_free_for_pack ? pack_shk256_in_data   : shk256_ctrl_in_data;
    wire [7:0]  shk256_mux_in_keep   = shk256_free_for_pack ? pack_shk256_in_keep   : shk256_ctrl_in_keep;
    wire        shk256_mux_in_valid  = shk256_free_for_pack ? pack_shk256_in_valid  : shk256_in_valid;
    wire        shk256_mux_in_last   = shk256_free_for_pack ? pack_shk256_in_last   : shk256_in_last;
    wire        shk256_mux_out_ready = shk256_free_for_pack ? pack_shk256_out_ready : shk256_out_ready;

    wire [63:0] shk256_out_data_w;
    wire        shk256_in_ready_w, shk256_out_valid_w, shk256_done_w;

    keccak_top u_keccak_256 (
        .clk       (clk),
        .rst_n     (rst_n),
        .mode      (`KECCAK_MODE_SHAKE256),
        .init      (shk256_mux_init),
        .in_data   (shk256_mux_in_data),
        .in_keep   (shk256_mux_in_keep),
        .in_valid  (shk256_mux_in_valid),
        .in_last   (shk256_mux_in_last),
        .in_ready  (shk256_in_ready_w),
        .out_data  (shk256_out_data_w),
        .out_valid (shk256_out_valid_w),
        .out_ready (shk256_mux_out_ready),
        .done      (shk256_done_w)
    );

    assign shk256_in_ready       = shk256_in_ready_w;
    assign shk256_out_valid      = shk256_out_valid_w;
    assign pack_shk256_out_data  = shk256_out_data_w;
    assign pack_shk256_out_valid = shk256_out_valid_w;
    assign pack_shk256_in_ready  = shk256_in_ready_w;

    // Chốt 3 thanh ghi khóa ở Bước 1
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            reg_rho       <= 256'd0;
            reg_rho_prime <= 512'd0;
            reg_K         <= 256'd0;
        end else begin
            if (rho_wr_en)  reg_rho[seed_wr_idx[1:0]*64 +: 64]       <= shk256_out_data_w;
            if (rhop_wr_en) reg_rho_prime[seed_wr_idx[2:0]*64 +: 64] <= shk256_out_data_w;
            if (k_wr_en)    reg_K[seed_wr_idx[1:0]*64 +: 64]         <= shk256_out_data_w;
        end
    end

    // -------------------------------------------------------------------------
    // 2. Gearbox 64-bit -> 4-bit & RejBounded (eta = 2)
    // -------------------------------------------------------------------------
    reg [63:0] gear256_buf;
    reg [4:0]  gear256_cnt; // Số nibble còn lại (0..16)

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gear256_buf <= 64'd0;
            gear256_cnt <= 5'd0;
        end else if (shk256_init) begin
            gear256_cnt <= 5'd0;
        end else if (gear256_load) begin
            gear256_buf <= shk256_out_data_w;
            gear256_cnt <= 5'd16;
        end else if (gear256_step && gear256_cnt != 5'd0) begin
            gear256_buf <= {4'd0, gear256_buf[63:4]};
            gear256_cnt <= gear256_cnt - 5'd1;
        end
    end

    assign gear256_empty  = (gear256_cnt == 5'd0);
    wire [3:0] nib_cur    = gear256_buf[3:0];
    assign rej_bounded_ok = (nib_cur < 4'd15);

    // Ánh xạ t = nib % 5 (với eta = 2 -> t in 0..4, c = 2 - t mod q)
    reg [2:0] t_mod5;
    always @(*) begin
        if (nib_cur < 4'd5)       t_mod5 = nib_cur[2:0];
        else if (nib_cur < 4'd10) t_mod5 = nib_cur - 4'd5;
        else                      t_mod5 = nib_cur - 4'd10;
    end

    wire [22:0] s_coeff_modq = (t_mod5 <= 3'd2) ? (23'd2 - t_mod5) : (Q + 23'd2 - t_mod5);

    assign s_orig_valid = s_wr_en;
    assign s_orig_is_s2 = s_is_s2;
    assign s_orig_3bit  = t_mod5;

    // -------------------------------------------------------------------------
    // 3. Lõi u_keccak_128 (SHAKE-128, mode = 4'd8) & Gearbox 64-bit -> 24-bit
    // -------------------------------------------------------------------------
    reg [63:0] shk128_in_data;
    reg [7:0]  shk128_in_mask;

    always @(*) begin
        if (shk128_in_sel <= 3'd3) begin
            shk128_in_data = reg_rho[shk128_in_sel[1:0]*64 +: 64];
            shk128_in_mask = 8'hFF;
        end else begin
            // FIPS 204 ExpandA: rho || j || i (little-endian: byte0=j, byte1=i)
            shk128_in_data = {48'd0, 6'd0, a_i_idx, 6'd0, a_j_idx};
            shk128_in_mask = 8'h03;
        end
    end

    wire [63:0] shk128_out_data_w;

    keccak_top u_keccak_128 (
        .clk       (clk),
        .rst_n     (rst_n),
        .mode      (`KECCAK_MODE_SHAKE128),
        .init      (shk128_init),
        .in_data   (shk128_in_data),
        .in_keep   (shk128_in_mask),
        .in_valid  (shk128_in_valid),
        .in_last   (shk128_in_last),
        .in_ready  (shk128_in_ready),
        .out_data  (shk128_out_data_w),
        .out_valid (shk128_out_valid),
        .out_ready (shk128_out_ready),
        .done      ()
    );

    // Bộ đệm dịch 88-bit dùng case cố định (triệt tiêu barrel shifter 88-bit)
    reg [87:0] gear128_buf;
    reg [3:0]  gear128_byte; // 0..10 bytes hiện có trong buffer

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            gear128_buf  <= 88'd0;
            gear128_byte <= 4'd0;
        end else if (shk128_init) begin
            gear128_buf  <= 88'd0;
            gear128_byte <= 4'd0;
        end else if (gear128_load) begin
            case (gear128_byte)
                4'd0: begin
                    gear128_buf  <= {24'd0, shk128_out_data_w};
                    gear128_byte <= 4'd8;
                end
                4'd1: begin
                    gear128_buf  <= {16'd0, shk128_out_data_w, gear128_buf[7:0]};
                    gear128_byte <= 4'd9;
                end
                4'd2: begin
                    gear128_buf  <= {8'd0, shk128_out_data_w, gear128_buf[15:0]};
                    gear128_byte <= 4'd10;
                end
                default: begin
                    gear128_buf  <= gear128_buf;
                    gear128_byte <= gear128_byte;
                end
            endcase
        end else if (gear128_step && (gear128_byte >= 4'd3)) begin
            gear128_buf  <= {24'd0, gear128_buf[87:24]};
            gear128_byte <= gear128_byte - 4'd3;
        end
    end

    assign gear128_has_24b = (gear128_byte >= 4'd3);
    wire [22:0] cand_a     = gear128_buf[22:0]; // Che bit 23
    assign rej_ntt_ok      = (cand_a < Q);

    // -------------------------------------------------------------------------
    // 4. Hệ thống BRAM & Unified ALU
    // -------------------------------------------------------------------------
    wire [7:0]  alu_addr_a, alu_addr_b;
    wire        alu_we_a, alu_we_b;
    wire [22:0] alu_wdata_a, alu_wdata_b;
    wire [23:0] s1_dout_a [0:3], s1_dout_b [0:3];
    wire [23:0] s2_dout_a [0:3];
    wire [23:0] a_dout    [0:1];
    wire [23:0] t_dout_a, t_dout_b;

    genvar gi;
    generate
        for (gi = 0; gi < 4; gi = gi + 1) begin : GEN_S_RAMS
            wire s1_en_wr  = s_wr_en && !s_is_s2 && (s_poly_idx == gi);
            wire s1_en_alu = (alu_mode == `ALU_MODE_NTT) && (active_s1_idx == gi);

            poly_bram_dp u_ram_s1 (
                .clk    (clk),
                .we_a   (s1_en_wr ? 1'b1 : (s1_en_alu ? alu_we_a : 1'b0)),
                .addr_a (s1_en_wr ? s_wr_addr : alu_addr_a),
                .din_a  (s1_en_wr ? {1'b0, s_coeff_modq} : {1'b0, alu_wdata_a}),
                .dout_a (s1_dout_a[gi]),
                .we_b   (s1_en_alu ? alu_we_b : 1'b0),
                .addr_b (alu_addr_b),
                .din_b  ({1'b0, alu_wdata_b}),
                .dout_b (s1_dout_b[gi])
            );

            wire s2_en_wr = s_wr_en && s_is_s2 && (s_poly_idx == gi);

            poly_bram_dp u_ram_s2 (
                .clk    (clk),
                .we_a   (s2_en_wr),
                .addr_a (s2_en_wr ? s_wr_addr : t_out_coeff_idx),
                .din_a  ({1'b0, s_coeff_modq}),
                .dout_a (s2_dout_a[gi]),
                .we_b   (1'b0),
                .addr_b (8'd0),
                .din_b  (24'd0),
                .dout_b ()
            );
        end

        for (gi = 0; gi < 2; gi = gi + 1) begin : GEN_A_PP
            wire a_en_wr = a_wr_en && (a_wr_bank == gi);

            poly_bram_dp u_ram_a_pp (
                .clk    (clk),
                .we_a   (a_en_wr),
                .addr_a (a_en_wr ? a_wr_addr : alu_addr_a),
                .din_a  ({1'b0, cand_a}),
                .dout_a (a_dout[gi]),
                .we_b   (1'b0),
                .addr_b (8'd0),
                .din_b  (24'd0),
                .dout_b ()
            );
        end
    endgenerate

    wire t_acc_we_a = (alu_mode != `ALU_MODE_NTT)  ? alu_we_a : 1'b0;
    wire t_acc_we_b = (alu_mode == `ALU_MODE_INTT) ? alu_we_b : 1'b0;

    poly_bram_dp u_ram_t_acc (
        .clk    (clk),
        .we_a   (t_acc_we_a),
        .addr_a (t_stream_en ? t_out_coeff_idx : alu_addr_a),
        .din_a  ({1'b0, alu_wdata_a}),
        .dout_a (t_dout_a),
        .we_b   (t_acc_we_b),
        .addr_b (alu_addr_b),
        .din_b  ({1'b0, alu_wdata_b}),
        .dout_b (t_dout_b)
    );

    wire [22:0] alu_rdata_a = (alu_mode == `ALU_MODE_NTT) ? s1_dout_a[active_s1_idx][22:0] :
                              (alu_mode == `ALU_MODE_MAC) ? a_dout[a_rd_bank][22:0]        :
                                                            t_dout_a[22:0];

    wire [22:0] alu_rdata_b = (alu_mode == `ALU_MODE_INTT) ? t_dout_b[22:0] :
                                                             s1_dout_b[active_s1_idx][22:0];

    butterfly_alu u_alu (
        .clk       (clk),
        .rst_n     (rst_n),
        .alu_start (alu_start),
        .alu_mode  (alu_mode),
        .mac_first (mac_first),
        .alu_done  (alu_done),
        .addr_a    (alu_addr_a),
        .addr_b    (alu_addr_b),
        .we_a      (alu_we_a),
        .we_b      (alu_we_b),
        .wdata_a   (alu_wdata_a),
        .wdata_b   (alu_wdata_b),
        .rdata_a   (alu_rdata_a),
        .rdata_b   (alu_rdata_b),
        .rdata_acc (t_dout_a[22:0])
    );

    // Cộng trực tiếp s2 tại ngõ ra streaming sang key_pack_engine
    wire [23:0] t_sum   = t_dout_a[22:0] + s2_dout_a[t_out_poly_idx][22:0];
    assign t_coeff_data = (t_sum >= Q) ? (t_sum - Q) : t_sum[22:0];

endmodule
