`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_ntt_ctrl;
    reg        clk, rst_n, alu_start;
    reg  [1:0] alu_mode;
    wire       alu_done;

    wire       en_mul, en_mont1, en_mont2;
    wire       en_inv_mul, en_inv_mont1, en_inv_mont2;
    wire [2:0] stage_t4;
    wire [7:0] zeta_addr_r;

    wire [2:0] stage;
    wire [6:0] bfly_idx;
    wire [7:0] mac_idx;
    wire [7:0] addr_a, addr_b;
    wire       we_a, we_b;

    // Tạo địa chỉ giả lập đơn giản để cô lập hoàn toàn ntt_ctrl
    wire [7:0] gen_addr_a    = (alu_mode == `ALU_MODE_MAC) ? mac_idx : {1'b0, bfly_idx};
    wire [7:0] gen_addr_b    = (alu_mode == `ALU_MODE_MAC) ? mac_idx : (8'd128 + {1'b0, bfly_idx});
    wire [7:0] gen_zeta_addr = {stage, bfly_idx[4:0]};

    ntt_ctrl dut (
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

    initial clk = 1'b0;
    always #5 clk = ~clk;

    integer cyc_cnt, we_a_cnt, we_b_cnt, inv_mul_cnt, inv_m1_cnt, inv_m2_cnt;
    integer errors = 0;
    reg     monitoring = 1'b0;

    // Giám sát bất biến phần cứng ở từng chu kỳ
    always @(posedge clk) begin
        if (rst_n && monitoring) begin
            cyc_cnt <= cyc_cnt + 1;
            if (cyc_cnt > 10000) begin
                $display("[TIMEOUT] ntt_ctrl stalled at mode=%0d!", alu_mode);
                $finish;
            end

            // Không được phép kích hoạt đọc (en_mul) và ghi (we_a/we_b) cùng 1 nhịp
            if (en_mul && (we_a || we_b)) begin
                $display("[FAIL] Read/Write conflict (en_mul & we) at cycle %0d!", cyc_cnt);
                errors = errors + 1;
            end
            // Không được kích hoạt 2 tầng liên tiếp cùng lúc
            if ((en_mul && en_mont1) || (en_mont1 && en_mont2)) begin
                $display("[FAIL] Pipeline phase overlap at cycle %0d!", cyc_cnt);
                errors = errors + 1;
            end

            if (we_a) begin
                we_a_cnt <= we_a_cnt + 1;
                if (alu_mode != `ALU_MODE_MAC && (addr_b !== (addr_a + 8'd128))) begin
                    $display("[FAIL] Writeback addr_a/b mismatch: a=%0d, b=%0d", addr_a, addr_b);
                    errors = errors + 1;
                end
            end
            if (we_b)         we_b_cnt    <= we_b_cnt + 1;
            if (en_inv_mul)   inv_mul_cnt <= inv_mul_cnt + 1;
            if (en_inv_mont1) inv_m1_cnt  <= inv_m1_cnt + 1;
            if (en_inv_mont2) inv_m2_cnt  <= inv_m2_cnt + 1;
        end
    end

    task run_ctrl_check(input [1:0] mode, input integer exp_we_a, input integer exp_we_b, input integer exp_inv, input [8*16-1:0] label);
        begin
            cyc_cnt     = 0;
            we_a_cnt    = 0;
            we_b_cnt    = 0;
            inv_mul_cnt = 0;
            inv_m1_cnt  = 0;
            inv_m2_cnt  = 0;

            @(negedge clk);
            alu_mode   = mode;
            monitoring = 1'b1;
            alu_start  = 1'b1;
            @(negedge clk);
            alu_start  = 1'b0;

            wait(alu_done == 1'b1);
            @(posedge clk);
            monitoring = 1'b0;

            if (we_a_cnt !== exp_we_a || we_b_cnt !== exp_we_b ||
                inv_mul_cnt !== exp_inv || inv_m1_cnt !== exp_inv || inv_m2_cnt !== exp_inv) begin
                $display("[FAIL][%0s] we_a=%0d(exp %0d), we_b=%0d(exp %0d), inv=%0d/%0d/%0d(exp %0d)",
                         label, we_a_cnt, exp_we_a, we_b_cnt, exp_we_b,
                         inv_mul_cnt, inv_m1_cnt, inv_m2_cnt, exp_inv);
                errors = errors + 1;
            end else begin
                $display("[PASS][%0s] cycles=%0d, we_a=%0d, we_b=%0d, inv_branch=%0d",
                         label, cyc_cnt, we_a_cnt, we_b_cnt, inv_mul_cnt);
            end
        end
    endtask

    initial begin
        rst_n = 0; alu_start = 0; alu_mode = 0;
        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        run_ctrl_check(`ALU_MODE_NTT,  1024, 1024, 0,   "NTT");
        run_ctrl_check(`ALU_MODE_MAC,  256,  0,    0,   "MAC");
        run_ctrl_check(`ALU_MODE_INTT, 1024, 1024, 128, "INTT");

        // Kiểm tra Mid-run Reset
        @(negedge clk);
        alu_mode  = `ALU_MODE_NTT;
        alu_start = 1'b1;
        @(negedge clk);
        alu_start = 1'b0;
        repeat(50) @(posedge clk);
        @(negedge clk);
        rst_n = 0;
        repeat(3) @(posedge clk);
        if (we_a !== 1'b0 || we_b !== 1'b0 || alu_done !== 1'b0) begin
            $display("[FAIL] Mid-run reset did not clear control outputs!");
            errors = errors + 1;
        end
        rst_n = 1;
        repeat(2) @(posedge clk);

        // Chạy lại sau khi phục hồi reset
        run_ctrl_check(`ALU_MODE_NTT, 1024, 1024, 0, "POST_RST_NTT");

        if (errors == 0)
            $display("[PASS] tb_ntt_ctrl: All control FSM & pipeline timing checks passed!");
        else
            $display("[FAIL] tb_ntt_ctrl: %0d errors found!", errors);
        $finish;
    end
endmodule
