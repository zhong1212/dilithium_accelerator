`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_keygen_top;
    localparam NUM_RAND_TESTS = 10; // Có thể tăng lên 20, 50 tùy ý

    reg          clk, rst_n, start;
    reg  [255:0] zeta;

    wire         pk_wr_en, sk_wr_en, done;
    wire [7:0]   pk_wr_addr;
    wire [63:0]  pk_wr_data;
    wire [8:0]   sk_wr_addr;
    wire [63:0]  sk_wr_data;

    reg [63:0] pk_mem [0:`PK_WORDS-1];
    reg [63:0] sk_mem [0:`SK_WORDS-1];

    integer fd_seed, fd_pk, fd_sk;
    integer cyc_cnt, pk_cnt, sk_cnt;
    integer errors = 0;
    integer test_idx = 0;
    integer min_cyc = 999999, max_cyc = 0, sum_cyc = 0;
    reg     run_active = 1'b0;

    keygen_top dut (
        .clk        (clk),
        .rst_n      (rst_n),
        .start      (start),
        .zeta       (zeta),
        .pk_wr_en   (pk_wr_en),
        .pk_wr_addr (pk_wr_addr),
        .pk_wr_data (pk_wr_data),
        .sk_wr_en   (sk_wr_en),
        .sk_wr_addr (sk_wr_addr),
        .sk_wr_data (sk_wr_data),
        .done       (done)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Giám sát giao thức, đếm chu kỳ và bắt lỗi tràn địa chỉ
    always @(posedge clk) begin
        if (rst_n && run_active && !done) begin
            cyc_cnt <= cyc_cnt + 1;
            if (cyc_cnt >= 500000) begin
                $display("[TIMEOUT] Test #%0d stalled after %0d cycles!", test_idx, cyc_cnt);
                $finish;
            end
        end

        if (rst_n && pk_wr_en) begin
            if (!run_active) begin
                $display("[FAIL] Test #%0d: pk_wr_en active while idle/done!", test_idx);
                errors = errors + 1;
            end else if (pk_wr_addr >= `PK_WORDS) begin
                $display("[FAIL] Test #%0d: pk_wr_addr out of range (%0d)!", test_idx, pk_wr_addr);
                errors = errors + 1;
            end else begin
                pk_mem[pk_wr_addr] <= pk_wr_data;
                pk_cnt <= pk_cnt + 1;
            end
        end

        if (rst_n && sk_wr_en) begin
            if (!run_active) begin
                $display("[FAIL] Test #%0d: sk_wr_en active while idle/done!", test_idx);
                errors = errors + 1;
            end else if (sk_wr_addr >= `SK_WORDS) begin
                $display("[FAIL] Test #%0d: sk_wr_addr out of range (%0d)!", test_idx, sk_wr_addr);
                errors = errors + 1;
            end else begin
                sk_mem[sk_wr_addr] <= sk_wr_data;
                sk_cnt <= sk_cnt + 1;
            end
        end
    end

    // Hàm sinh seed 256-bit ngẫu nhiên
    function [255:0] gen_random_256;
        input integer seed_dummy;
        begin
            gen_random_256 = {
                $urandom, $urandom, $urandom, $urandom,
                $urandom, $urandom, $urandom, $urandom
            };
        end
    endfunction

    // Task reset hệ thống
    task do_reset;
        begin
            @(negedge clk);
            rst_n      = 1'b0;
            start      = 1'b0;
            run_active = 1'b0;
            repeat(5) @(posedge clk);
            @(negedge clk);
            rst_n      = 1'b1;
            repeat(2) @(posedge clk);
        end
    endtask

    // Task chạy 1 lần KeyGen đầy đủ, kiểm tra giao thức và ghi file đối chiếu
    task run_one_keygen;
        input [255:0] seed_in;
        input [8*24-1:0] tag;
        integer i;
        begin
            test_idx = test_idx + 1;
            pk_cnt   = 0;
            sk_cnt   = 0;
            cyc_cnt  = 0;

            @(negedge clk);
            zeta       = seed_in;
            run_active = 1'b1;
            start      = 1'b1;
            @(negedge clk);
            start      = 1'b0;

            wait(done == 1'b1);
            @(posedge clk);
            run_active = 1'b0;

            // Kiểm tra số lượng word và tính nhất quán rho
            if (pk_cnt !== `PK_WORDS || sk_cnt !== `SK_WORDS) begin
                $display("[FAIL] #%0d (%0s): word count pk=%0d, sk=%0d", test_idx, tag, pk_cnt, sk_cnt);
                errors = errors + 1;
            end
            for (i = 0; i < 4; i = i + 1) begin
                if (pk_mem[i] !== sk_mem[i]) begin
                    $display("[FAIL] #%0d (%0s): rho mismatch at word %0d", test_idx, tag, i);
                    errors = errors + 1;
                end
            end

            // Cập nhật thống kê chu kỳ
            if (cyc_cnt < min_cyc) min_cyc = cyc_cnt;
            if (cyc_cnt > max_cyc) max_cyc = cyc_cnt;
            sum_cyc = sum_cyc + cyc_cnt;

            $display("[OK] Test #%02d (%0s): %0d cycles", test_idx, tag, cyc_cnt);

            // Ghi nối tiếp ra file để Python kiểm tra bit-exact
            $fwrite(fd_seed, "%064h\n", seed_in);
            for (i = 0; i < `PK_WORDS; i = i + 1)
                $fwrite(fd_pk, "%016h\n", pk_mem[i]);
            for (i = 0; i < `SK_WORDS; i = i + 1)
                $fwrite(fd_sk, "%016h\n", sk_mem[i]);
        end
    endtask

    // Task kiểm tra Reset giữa chừng (Mid-run Reset)
    task test_midrun_reset;
        begin
            $display("--- Running Mid-Run Reset Test ---");
            @(negedge clk);
            zeta       = 256'h0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef;
            run_active = 1'b1;
            start      = 1'b1;
            @(negedge clk);
            start      = 1'b0;

            // Cho chạy dở 2500 chu kỳ rồi giật reset
            repeat(2500) @(posedge clk);
            do_reset();
            $display("[OK] Mid-run reset recovered cleanly.");
        end
    endtask

    integer r;
    initial begin
        rst_n = 1'b0; start = 1'b0; zeta = 256'd0;

        fd_seed = $fopen("used_seeds.hex", "w");
        fd_pk   = $fopen("pk_all.hex", "w");
        fd_sk   = $fopen("sk_all.hex", "w");

        do_reset();

        // 1. Seed mẫu ban đầu
        run_one_keygen(256'h7c9935a0b07694aa0c6d10e4db6b1add2fd81a25ccb148032dcd739936737f2d, "STD_SEED_0");

        // 2. Chạy liên tiếp ngay (Back-to-back, KHÔNG reset) với seed toàn 0
        run_one_keygen(256'h0000000000000000000000000000000000000000000000000000000000000000, "ALL_ZERO_B2B");

        // 3. Chạy liên tiếp ngay (KHÔNG reset) với seed toàn F
        run_one_keygen(256'hffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffffff, "ALL_ONES_B2B");

        // 4. Giật Reset giữa chừng rồi chạy lại bình thường
        test_midrun_reset();
        run_one_keygen(256'hdeadbeefcafebabe112233445566778899aabbccddeeff001020304050607080, "POST_RESET");

        // 5. Chạy N seed ngẫu nhiên bằng $urandom (không reset giữa các lần)
        for (r = 0; r < NUM_RAND_TESTS; r = r + 1) begin
            run_one_keygen(gen_random_256(r), "RANDOM_SEED");
        end

        $fclose(fd_seed);
        $fclose(fd_pk);
        $fclose(fd_sk);

        $display("=========================================================");
        $display("Total tests : %0d | Hardware protocol errors : %0d", test_idx, errors);
        $display("Cycle stats : Min=%0d | Max=%0d | Avg=%0d", min_cyc, max_cyc, sum_cyc / test_idx);
        $display("Outputs saved to used_seeds.hex, pk_all.hex, sk_all.hex");
        $display("=========================================================");
        $finish;
    end
endmodule
