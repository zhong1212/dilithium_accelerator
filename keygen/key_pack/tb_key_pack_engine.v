`timescale 1ns/1ps
`include "../../dilithium_params.vh"

module tb_key_pack_engine;
    reg          clk, rst_n;
    reg          shk256_free_for_pack;
    reg  [255:0] reg_rho, reg_K;
    reg          s_orig_valid;
    reg  [2:0]   s_orig_3bit;
    reg          t_coeff_valid;
    wire         t_coeff_ready;
    reg  [22:0]  t_coeff_data;

    wire         pack_shk256_init, pack_shk256_in_valid, pack_shk256_in_last, pack_shk256_out_ready;
    wire [63:0]  pack_shk256_in_data, pack_shk256_out_data;
    wire [7:0]   pack_shk256_in_keep;
    wire         pack_shk256_out_valid, pack_shk256_in_ready;

    wire         pk_wr_en, sk_wr_en, done;
    wire [7:0]   pk_wr_addr;
    wire [63:0]  pk_wr_data;
    wire [8:0]   sk_wr_addr;
    wire [63:0]  sk_wr_data;

    reg [63:0] pk_mem  [0:163];
    reg [63:0] sk_mem  [0:319];
    reg        pk_seen [0:163];
    reg        sk_seen [0:319];

    integer i, errors = 0;

    keccak_top u_shk256_ref (
        .clk       (clk),
        .rst_n     (rst_n),
        .mode      (`KECCAK_MODE_SHAKE256),
        .init      (pack_shk256_init),
        .in_data   (pack_shk256_in_data),
        .in_keep   (pack_shk256_in_keep),
        .in_valid  (pack_shk256_in_valid),
        .in_last   (pack_shk256_in_last),
        .in_ready  (pack_shk256_in_ready),
        .out_data  (pack_shk256_out_data),
        .out_valid (pack_shk256_out_valid),
        .out_ready (pack_shk256_out_ready),
        .done      ()
    );

    key_pack_engine dut (
        .clk                   (clk),
        .rst_n                 (rst_n),
        .shk256_free_for_pack  (shk256_free_for_pack),
        .reg_rho               (reg_rho),
        .reg_K                 (reg_K),
        .s_orig_valid          (s_orig_valid),
        .s_orig_3bit           (s_orig_3bit),
        .t_coeff_valid         (t_coeff_valid),
        .t_coeff_ready         (t_coeff_ready),
        .t_coeff_data          (t_coeff_data),
        .pack_shk256_init      (pack_shk256_init),
        .pack_shk256_in_data   (pack_shk256_in_data),
        .pack_shk256_in_keep   (pack_shk256_in_keep),
        .pack_shk256_in_valid  (pack_shk256_in_valid),
        .pack_shk256_in_last   (pack_shk256_in_last),
        .pack_shk256_out_ready (pack_shk256_out_ready),
        .pack_shk256_out_data  (pack_shk256_out_data),
        .pack_shk256_out_valid (pack_shk256_out_valid),
        .pack_shk256_in_ready  (pack_shk256_in_ready),
        .pk_wr_en              (pk_wr_en),
        .pk_wr_addr            (pk_wr_addr),
        .pk_wr_data            (pk_wr_data),
        .sk_wr_en              (sk_wr_en),
        .sk_wr_addr            (sk_wr_addr),
        .sk_wr_data            (sk_wr_data),
        .done                  (done)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    always @(posedge clk) begin
        if (pk_wr_en) begin
            pk_mem[pk_wr_addr]  <= pk_wr_data;
            pk_seen[pk_wr_addr] <= 1'b1;
        end
        if (sk_wr_en) begin
            sk_mem[sk_wr_addr]  <= sk_wr_data;
            sk_seen[sk_wr_addr] <= 1'b1;
        end
    end

    initial begin
        rst_n = 0; shk256_free_for_pack = 0;
        s_orig_valid = 0; s_orig_3bit = 0;
        t_coeff_valid = 0; t_coeff_data = 0;
        reg_rho = 256'h111122223333444455556666777788889999aaaabbbbccccddddeeeeffff0000;
        reg_K   = 256'hdeadbeefcafebabe0123456789abcdef00112233445566778899aabbccddeeff;
        for (i = 0; i < 164; i = i + 1) pk_seen[i] = 1'b0;
        for (i = 0; i < 320; i = i + 1) sk_seen[i] = 1'b0;

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        // 1. Giả lập đẩy 2048 hệ số s1, s2 (3-bit) từ cuối Bước 2
        for (i = 0; i < 2048; i = i + 1) begin
            @(negedge clk);
            s_orig_valid = 1'b1;
            s_orig_3bit  = i % 5;
        end
        @(negedge clk);
        s_orig_valid = 1'b0;

        // 2. Nhượng quyền u_keccak_256 cho key_pack_engine
        shk256_free_for_pack = 1'b1;

        // 3. Chờ key_pack_engine sẵn sàng nhận t (sau khi gửi xong rho & K)
        wait(t_coeff_ready == 1'b1);
        for (i = 0; i < 1024; i = i + 1) begin
            @(negedge clk);
            t_coeff_valid = 1'b1;
            // Chèn các điểm biên Power2Round ở 4 hệ số đầu: r_low = 4096, 4097, 0, Q-1
            if (i == 0)      t_coeff_data = 23'd4096;
            else if (i == 1) t_coeff_data = 23'd4097;
            else if (i == 2) t_coeff_data = 23'd0;
            else if (i == 3) t_coeff_data = `DILITHIUM_Q - 23'd1;
            else             t_coeff_data = (i * 8191) % `DILITHIUM_Q;
            @(posedge clk);
            while (!t_coeff_ready) @(posedge clk);
        end
        @(negedge clk);
        t_coeff_valid = 1'b0;

        wait(done == 1'b1);
        @(posedge clk);

        for (i = 0; i < 164; i = i + 1) begin
            if (!pk_seen[i]) begin
                $display("[FAIL] Missing pk word %0d", i);
                errors = errors + 1;
            end
        end
        for (i = 0; i < 320; i = i + 1) begin
            if (!sk_seen[i]) begin
                $display("[FAIL] Missing sk word %0d", i);
                errors = errors + 1;
            end
        end

        // Kiểm tra rho trong pk[0..3] và sk[0..3]
        for (i = 0; i < 4; i = i + 1) begin
            if (pk_mem[i] !== reg_rho[i*64 +: 64] || sk_mem[i] !== reg_rho[i*64 +: 64]) begin
                $display("[FAIL] rho mismatch at word %0d", i);
                errors = errors + 1;
            end
            if (sk_mem[4 + i] !== reg_K[i*64 +: 64]) begin
                $display("[FAIL] K mismatch at word %0d", i);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("[PASS] tb_key_pack_engine: 164 pk words & 320 sk words packed cleanly!");
        else
            $display("[FAIL] tb_key_pack_engine: %0d errors!", errors);
        $finish;
    end
endmodule
