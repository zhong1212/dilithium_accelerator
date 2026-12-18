`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_ntt_mod_arith;
    reg         clk, rst_n;
    reg  [1:0]  alu_mode;
    reg         mac_first;
    reg         en_mul, en_mont1, en_mont2;
    reg         en_inv_mul, en_inv_mont1, en_inv_mont2;
    reg  [22:0] rdata_a, rdata_b, rdata_acc, zeta_val;
    wire [22:0] wdata_a, wdata_b;

    ntt_mod_arith dut (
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

    initial clk = 1'b0;
    always #5 clk = ~clk;

    localparam [63:0] Q_64        = 64'd8380417;
    localparam [63:0] QINV_NEG_64 = 64'd4236238847;
    localparam [63:0] INV_N_M_64  = 64'd41978;

    function [22:0] mont_ref;
        input [63:0] prod;
        reg [31:0] t;
        reg [63:0] u;
        begin
            t = (prod[31:0] * QINV_NEG_64) & 32'hFFFFFFFF;
            u = (prod + (t * Q_64)) >> 32;
            if (u >= Q_64) u = u - Q_64;
            mont_ref = u[22:0];
        end
    endfunction

    function [22:0] mod_add_ref;
        input [22:0] a, b;
        reg [23:0] s;
        begin
            s = a + b;
            mod_add_ref = (s >= `DILITHIUM_Q) ? (s - `DILITHIUM_Q) : s[22:0];
        end
    endfunction

    function [22:0] mod_sub_ref;
        input [22:0] a, b;
        begin
            mod_sub_ref = (a >= b) ? (a - b) : (a + `DILITHIUM_Q - b);
        end
    endfunction

    integer errors = 0;

    task test_one_op;
        input [1:0]  mode;
        input        m_first;
        input        use_inv;
        input [22:0] a, b, acc, z;
        reg   [22:0] m_res, t4_a, t4_b, exp_a, exp_b;
        begin
            @(negedge clk);
            alu_mode  = mode;
            mac_first = m_first;
            rdata_a   = a;
            rdata_b   = b;
            rdata_acc = acc;
            zeta_val  = z;

            // Nhịp T2: MUL
            en_mul = 1'b1;
            @(posedge clk);
            @(negedge clk);
            en_mul = 1'b0;

            // Nhịp T3: MONT1
            en_mont1 = 1'b1;
            @(posedge clk);
            @(negedge clk);
            en_mont1 = 1'b0;

            // Nhịp T4: MONT2
            en_mont2 = 1'b1;
            @(posedge clk);
            @(negedge clk);
            en_mont2 = 1'b0;

            if (!use_inv) begin
                // Nhịp T5: Đẩy kết quả thường ra wdata
                @(posedge clk);
                #1;
            end else begin
                // Nhịp T5: INV_MUL -> T6: INV_MONT1 -> T7: INV_MONT2
                en_inv_mul = 1'b1;
                @(posedge clk);
                @(negedge clk);
                en_inv_mul   = 1'b0;
                en_inv_mont1 = 1'b1;
                @(posedge clk);
                @(negedge clk);
                en_inv_mont1 = 1'b0;
                en_inv_mont2 = 1'b1;
                @(posedge clk);
                @(negedge clk);
                en_inv_mont2 = 1'b0;
                #1;
            end

            // Tính đáp án tham chiếu
            if (mode == `ALU_MODE_NTT) begin
                m_res = mont_ref({41'd0, b} * {41'd0, z});
                t4_a  = mod_add_ref(a, m_res);
                t4_b  = mod_sub_ref(a, m_res);
            end else if (mode == `ALU_MODE_MAC) begin
                m_res = mont_ref({41'd0, a} * {41'd0, b});
                t4_a  = m_first ? m_res : mod_add_ref(acc, m_res);
                t4_b  = 23'd0;
            end else begin
                m_res = mont_ref({41'd0, mod_sub_ref(b, a)} * {41'd0, z});
                t4_a  = mod_add_ref(a, b);
                t4_b  = m_res;
            end

            if (use_inv) begin
                exp_a = mont_ref({41'd0, t4_a} * INV_N_M_64);
                exp_b = mont_ref({41'd0, t4_b} * INV_N_M_64);
            end else begin
                exp_a = t4_a;
                exp_b = t4_b;
            end

            if (wdata_a !== exp_a || wdata_b !== exp_b) begin
                $display("[FAIL] mode=%0d first=%0b inv=%0b (a=%0d,b=%0d,acc=%0d,z=%0d): got=(%0d,%0d), exp=(%0d,%0d)",
                         mode, m_first, use_inv, a, b, acc, z, wdata_a, wdata_b, exp_a, exp_b);
                errors = errors + 1;
            end
        end
    endtask

    integer k;
    reg [22:0] ra, rb, racc, rz;

    initial begin
        rst_n = 0; alu_mode = 0; mac_first = 0;
        en_mul = 0; en_mont1 = 0; en_mont2 = 0;
        en_inv_mul = 0; en_inv_mont1 = 0; en_inv_mont2 = 0;
        rdata_a = 0; rdata_b = 0; rdata_acc = 0; zeta_val = 0;

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        // Các trường hợp biên
        test_one_op(`ALU_MODE_NTT,  1'b0, 1'b0, 23'd0,          23'd0,          23'd0,          23'd25847);
        test_one_op(`ALU_MODE_NTT,  1'b0, 1'b0, `DILITHIUM_Q-1, `DILITHIUM_Q-1, 23'd0,          `DILITHIUM_Q-1);
        test_one_op(`ALU_MODE_MAC,  1'b1, 1'b0, `DILITHIUM_Q-1, `DILITHIUM_Q-1, 23'd12345,      23'd0);
        test_one_op(`ALU_MODE_MAC,  1'b0, 1'b0, `DILITHIUM_Q-1, `DILITHIUM_Q-1, `DILITHIUM_Q-1, 23'd0);
        test_one_op(`ALU_MODE_INTT, 1'b0, 1'b0, 23'd0,          `DILITHIUM_Q-1, 23'd0,          23'd1976782);
        test_one_op(`ALU_MODE_INTT, 1'b0, 1'b1, `DILITHIUM_Q-1, 23'd1,          23'd0,          23'd25847);

        // 100 vector ngẫu nhiên cho mỗi nhánh
        for (k = 0; k < 100; k = k + 1) begin
            ra   = $urandom % `DILITHIUM_Q;
            rb   = $urandom % `DILITHIUM_Q;
            racc = $urandom % `DILITHIUM_Q;
            rz   = $urandom % `DILITHIUM_Q;
            test_one_op(`ALU_MODE_NTT,  1'b0, 1'b0, ra, rb, racc, rz);
            test_one_op(`ALU_MODE_MAC,  1'b1, 1'b0, ra, rb, racc, rz);
            test_one_op(`ALU_MODE_MAC,  1'b0, 1'b0, ra, rb, racc, rz);
            test_one_op(`ALU_MODE_INTT, 1'b0, 1'b0, ra, rb, racc, rz);
            test_one_op(`ALU_MODE_INTT, 1'b0, 1'b1, ra, rb, racc, rz);
        end

        if (errors == 0)
            $display("[PASS] tb_ntt_mod_arith: All boundary & 500 random arithmetic vectors matched!");
        else
            $display("[FAIL] tb_ntt_mod_arith: %0d errors found!", errors);
        $finish;
    end
endmodule
