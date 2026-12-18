`include "../dilithium_params.vh"

module butterfly_alu (
    input  wire        clk,
    input  wire        rst_n,
    input  wire        alu_start,
    input  wire [1:0]  alu_mode,    // 00: NTT, 01: MAC, 10: INTT
    input  wire        mac_first,   // 1: ghi đè (j==0), 0: cộng dồn vào acc
    output wire        alu_done,

    // Giao tiếp 2 cổng tới RAM đang xử lý (S1, T_ACC)
    output wire [7:0]  addr_a,
    output wire [7:0]  addr_b,
    output wire        we_a,
    output wire        we_b,
    output wire [22:0] wdata_a,
    output wire [22:0] wdata_b,
    input  wire [22:0] rdata_a,     // Trong MAC: đọc từ RAM_A
    input  wire [22:0] rdata_b,     // Trong MAC: đọc từ RAM_S1
    input  wire [22:0] rdata_acc    // Trong MAC: đọc giá trị tích lũy hiện tại từ RAM_T
);

    wire [2:0]  stage, stage_t4;
    wire [6:0]  bfly_idx;
    wire [7:0]  mac_idx;
    wire        en_mul, en_mont1, en_mont2;
    wire        en_inv_mul, en_inv_mont1, en_inv_mont2;
    wire [7:0]  gen_addr_a, gen_addr_b, gen_zeta_addr, zeta_addr_r;
    wire [22:0] zeta_val;

    ntt_addr_gen u_addr_gen (
        .alu_mode  (alu_mode),
        .stage     (stage),
        .bfly_idx  (bfly_idx),
        .mac_idx   (mac_idx),
        .addr_a    (gen_addr_a),
        .addr_b    (gen_addr_b),
        .zeta_addr (gen_zeta_addr)
    );

    ntt_zeta_rom u_zeta_rom (
        .clk      (clk),
        .addr     (zeta_addr_r),
        .zeta_out (zeta_val)
    );

    ntt_ctrl u_ctrl (
        .clk           (clk),
        .rst_n         (rst_n),
        .alu_start     (alu_start),
        .alu_mode      (alu_mode),
        .alu_done      (alu_done),
        .en_mul        (en_mul),
        .en_mont1      (en_mont1),
        .en_mont2      (en_mont2),
        .en_inv_mul    (en_inv_mul),
        .en_inv_mont1  (en_inv_mont1),
        .en_inv_mont2  (en_inv_mont2),
        .stage_t4      (stage_t4),
        .zeta_addr_r   (zeta_addr_r),
        .gen_addr_a    (gen_addr_a),
        .gen_addr_b    (gen_addr_b),
        .gen_zeta_addr (gen_zeta_addr),
        .stage         (stage),
        .bfly_idx      (bfly_idx),
        .mac_idx       (mac_idx),
        .addr_a        (addr_a),
        .addr_b        (addr_b),
        .we_a          (we_a),
        .we_b          (we_b)
    );

    ntt_mod_arith u_arith (
        .clk          (clk),
        .rst_n        (rst_n),
        .alu_mode     (alu_mode),
        .mac_first    (mac_first),
        .en_mul       (en_mul),
        .en_mont1     (en_mont1),
        .en_mont2     (en_mont2),
        .en_inv_mul   (en_inv_mul),
        .en_inv_mont1 (en_inv_mont1),
        .en_inv_mont2 (en_inv_mont2),
        .rdata_a      (rdata_a),
        .rdata_b      (rdata_b),
        .rdata_acc    (rdata_acc),
        .zeta_val     (zeta_val),
        .wdata_a      (wdata_a),
        .wdata_b      (wdata_b)
    );

endmodule

