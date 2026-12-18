`include "../dilithium_params.vh"

module ntt_mod_arith (
    input  wire        clk,
    input  wire        rst_n,
    input  wire [1:0]  alu_mode,
    input  wire        mac_first,
    input  wire        en_mul,
    input  wire        en_mont1,
    input  wire        en_mont2,
    input  wire        en_inv_mul,
    input  wire        en_inv_mont1,
    input  wire        en_inv_mont2,
    input  wire [22:0] rdata_a,
    input  wire [22:0] rdata_b,
    input  wire [22:0] rdata_acc,
    input  wire [22:0] zeta_val,
    output reg  [22:0] wdata_a,
    output reg  [22:0] wdata_b
);

    localparam [22:0] Q          = `DILITHIUM_Q;
    localparam [31:0] QINV_NEG   = 32'd4236238847; // (-Q^-1) mod 2^32
    localparam [22:0] INV_N_MONT = 23'd41978;      // (256^-1 * R^2) mod Q

    function [22:0] mod_add;
        input [22:0] a, b;
        reg   [23:0] sum;
        begin
            sum     = a + b;
            mod_add = (sum >= Q) ? (sum - Q) : sum[22:0];
        end
    endfunction

    function [22:0] mod_sub;
        input [22:0] a, b;
        begin
            mod_sub = (a >= b) ? (a - b) : (a + Q - b);
        end
    endfunction

    // Tầng T2 (MUL) -> T3 (MONT1) -> T4 (MONT2)
    reg [22:0] op_a_t2, op_acc_t2, sum_ab_t2;
    reg [45:0] prod_t2;
    reg [22:0] op_a_t3, op_acc_t3, sum_ab_t3;
    reg [45:0] prod_t3;
    reg [31:0] mont_t_t3;
    reg [22:0] res_a_t4, res_b_t4;

    // Nhánh riêng cho INTT stage 7: T5 (INV_MUL) -> T6 (INV_MONT1) -> T7 (INV_MONT2)
    reg [45:0] inv_pa_t5, inv_pb_t5;
    reg [45:0] inv_pa_t6, inv_pb_t6;
    reg [31:0] inv_ta_t6, inv_tb_t6;

    wire [22:0] mul_a = (alu_mode == `ALU_MODE_NTT)  ? rdata_b :
                        (alu_mode == `ALU_MODE_INTT) ? mod_sub(rdata_b, rdata_a) :
                                                       rdata_a;
    wire [22:0] mul_b = (alu_mode == `ALU_MODE_MAC)  ? rdata_b : zeta_val;

    wire [55:0] mont_u   = {10'd0, prod_t3} + (mont_t_t3 * Q);
    wire [23:0] mont_raw = mont_u[55:32];
    wire [22:0] mont_res = (mont_raw >= Q) ? (mont_raw - Q) : mont_raw[22:0];

    wire [55:0] inv_ua   = {10'd0, inv_pa_t6} + (inv_ta_t6 * Q);
    wire [23:0] inv_rawa = inv_ua[55:32];
    wire [22:0] inv_resa = (inv_rawa >= Q) ? (inv_rawa - Q) : inv_rawa[22:0];

    wire [55:0] inv_ub   = {10'd0, inv_pb_t6} + (inv_tb_t6 * Q);
    wire [23:0] inv_rawb = inv_ub[55:32];
    wire [22:0] inv_resb = (inv_rawb >= Q) ? (inv_rawb - Q) : inv_rawb[22:0];

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            op_a_t2   <= 23'd0;
            op_acc_t2 <= 23'd0;
            sum_ab_t2 <= 23'd0;
            prod_t2   <= 46'd0;
            op_a_t3   <= 23'd0;
            op_acc_t3 <= 23'd0;
            sum_ab_t3 <= 23'd0;
            prod_t3   <= 46'd0;
            mont_t_t3 <= 32'd0;
            res_a_t4  <= 23'd0;
            res_b_t4  <= 23'd0;
            inv_pa_t5 <= 46'd0;
            inv_pb_t5 <= 46'd0;
            inv_pa_t6 <= 46'd0;
            inv_pb_t6 <= 46'd0;
            inv_ta_t6 <= 32'd0;
            inv_tb_t6 <= 32'd0;
            wdata_a   <= 23'd0;
            wdata_b   <= 23'd0;
        end else begin
            // Tầng T2: MUL (Nhịp chẵn)
            if (en_mul) begin
                op_a_t2   <= rdata_a;
                op_acc_t2 <= rdata_acc;
                sum_ab_t2 <= mod_add(rdata_a, rdata_b);
                prod_t2   <= mul_a * mul_b;
            end

            // Tầng T3: MONT1 (Nhịp lẻ)
            if (en_mont1) begin
                op_a_t3   <= op_a_t2;
                op_acc_t3 <= op_acc_t2;
                sum_ab_t3 <= sum_ab_t2;
                prod_t3   <= prod_t2;
                mont_t_t3 <= prod_t2[31:0] * QINV_NEG;
            end

            // Tầng T4: MONT2 (Nhịp chẵn)
            if (en_mont2) begin
                if (alu_mode == `ALU_MODE_NTT) begin
                    res_a_t4 <= mod_add(op_a_t3, mont_res);
                    res_b_t4 <= mod_sub(op_a_t3, mont_res);
                end else if (alu_mode == `ALU_MODE_MAC) begin
                    res_a_t4 <= mac_first ? mont_res : mod_add(op_acc_t3, mont_res);
                    res_b_t4 <= 23'd0;
                end else begin
                    res_a_t4 <= sum_ab_t3;
                    res_b_t4 <= mont_res;
                end
            end

            // Tầng T5 (Nhịp lẻ): Đẩy kết quả thường ra wdata HOẶC nhân INV_N_MONT (INTT stage 7)
            if (en_inv_mul) begin
                inv_pa_t5 <= res_a_t4 * INV_N_MONT;
                inv_pb_t5 <= res_b_t4 * INV_N_MONT;
            end else if (!en_inv_mont2) begin
                wdata_a <= res_a_t4;
                wdata_b <= res_b_t4;
            end

            // Tầng T6: INV_MONT1 (Nhịp chẵn)
            if (en_inv_mont1) begin
                inv_pa_t6 <= inv_pa_t5;
                inv_pb_t6 <= inv_pb_t5;
                inv_ta_t6 <= inv_pa_t5[31:0] * QINV_NEG;
                inv_tb_t6 <= inv_pb_t5[31:0] * QINV_NEG;
            end

            // Tầng T7: INV_MONT2 (Nhịp lẻ) -> Xuất ra wdata
            if (en_inv_mont2) begin
                wdata_a <= inv_resa;
                wdata_b <= inv_resb;
            end
        end
    end

endmodule
