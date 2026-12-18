`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_butterfly_alu;
    reg         clk, rst_n;
    reg         alu_start;
    reg  [1:0]  alu_mode;
    reg         mac_first;
    wire        alu_done;

    wire [7:0]  addr_a, addr_b;
    wire        we_a, we_b;
    wire [22:0] wdata_a, wdata_b;
    reg  [22:0] rdata_a, rdata_b, rdata_acc;

    reg [22:0] ram_main [0:255];
    reg [22:0] ram_a    [0:255];
    reg [22:0] ram_s    [0:255];
    reg [22:0] ram_acc  [0:255];
    reg [22:0] orig_x   [0:255];

    butterfly_alu dut (
        .clk       (clk),
        .rst_n     (rst_n),
        .alu_start (alu_start),
        .alu_mode  (alu_mode),
        .mac_first (mac_first),
        .alu_done  (alu_done),
        .addr_a    (addr_a),
        .addr_b    (addr_b),
        .we_a      (we_a),
        .we_b      (we_b),
        .wdata_a   (wdata_a),
        .wdata_b   (wdata_b),
        .rdata_a   (rdata_a),
        .rdata_b   (rdata_b),
        .rdata_acc (rdata_acc)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    // Hành vi BRAM đồng bộ 1 chu kỳ cho từng chế độ
    always @(posedge clk) begin
        if (alu_mode == `ALU_MODE_MAC) begin
            if (we_a) ram_acc[addr_a] <= wdata_a;
            rdata_a   <= ram_a[addr_a];
            rdata_b   <= ram_s[addr_b];
            rdata_acc <= ram_acc[addr_a];
        end else begin
            if (we_a) ram_main[addr_a] <= wdata_a;
            if (we_b) ram_main[addr_b] <= wdata_b;
            rdata_a   <= ram_main[addr_a];
            rdata_b   <= ram_main[addr_b];
            rdata_acc <= 23'd0;
        end
    end

    localparam [63:0] Q_64        = 64'd8380417;
    localparam [63:0] QINV_NEG_64 = 64'd4236238847;
    localparam [63:0] R_MOD_Q     = 64'd4193792;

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

    integer cyc_cnt, errors = 0;
    reg     counting = 1'b0;

    always @(posedge clk) begin
        if (rst_n && counting && !alu_done)
            cyc_cnt <= cyc_cnt + 1;
    end

    task run_mode(input [1:0] mode, input m_first, input [8*16-1:0] label);
        begin
            cyc_cnt = 0;
            @(negedge clk);
            alu_mode  = mode;
            mac_first = m_first;
            counting  = 1'b1;
            alu_start = 1'b1;
            @(negedge clk);
            alu_start = 1'b0;
            wait(alu_done == 1'b1);
            @(posedge clk);
            counting = 1'b0;
            $display("[INFO][%0s] Completed in %0d cycles.", label, cyc_cnt);
        end
    endtask

    integer i;
    reg [63:0] exp_mac;

    initial begin
        rst_n = 0; alu_start = 0; alu_mode = 0; mac_first = 0;
        for (i = 0; i < 256; i = i + 1) begin
            orig_x[i]   = (i * 31337 + 42) % `DILITHIUM_Q;
            ram_main[i] = orig_x[i];
            ram_a[i]    = (i * 101 + 7) % `DILITHIUM_Q;
            ram_s[i]    = (i * 203 + 13) % `DILITHIUM_Q;
            ram_acc[i]  = 23'h7FFFFF; // Giá trị rác ban đầu để kiểm tra mac_first=1 ghi đè
        end

        repeat(5) @(posedge clk);
        rst_n = 1;
        repeat(2) @(posedge clk);

        // Test 1 & 2: NTT -> INTT (không qua MAC) phải xuất ra (x * R) mod Q
        // Vì INTT nhân hằng số INV_N_MONT = (256^-1 * R^2) mod Q để bù trước hệ số R^-1 của bước MAC
        run_mode(`ALU_MODE_NTT,  1'b0, "NTT");
        run_mode(`ALU_MODE_INTT, 1'b0, "INTT");
        for (i = 0; i < 256; i = i + 1) begin
            exp_mac = ({41'd0, orig_x[i]} * 64'd4193792) % Q_64; // R = 2^32 mod Q = 4193792
            if (ram_main[i] !== exp_mac[22:0]) begin
                $display("[FAIL][NTT->INTT] idx=%0d: got=%0d, exp=%0d", i, ram_main[i], exp_mac[22:0]);
                errors = errors + 1;
            end
        end

        // Test 3: MAC (mac_first=1 ghi đè rác, sau đó mac_first=0 cộng dồn)
        run_mode(`ALU_MODE_MAC, 1'b1, "MAC_FIRST");
        for (i = 0; i < 256; i = i + 1) begin
            exp_mac = mont_ref({41'd0, ram_a[i]} * {41'd0, ram_s[i]});
            if (ram_acc[i] !== exp_mac[22:0]) begin
                $display("[FAIL][MAC_FIRST] idx=%0d: got=%0d, exp=%0d", i, ram_acc[i], exp_mac[22:0]);
                errors = errors + 1;
            end
        end

        run_mode(`ALU_MODE_MAC, 1'b0, "MAC_ACCUM");
        for (i = 0; i < 256; i = i + 1) begin
            exp_mac = (2 * mont_ref({41'd0, ram_a[i]} * {41'd0, ram_s[i]})) % `DILITHIUM_Q;
            if (ram_acc[i] !== exp_mac[22:0]) begin
                $display("[FAIL][MAC_ACCUM] idx=%0d: got=%0d, exp=%0d", i, ram_acc[i], exp_mac[22:0]);
                errors = errors + 1;
            end
        end

        // Test 4: Mid-run Reset và chạy lại NTT->INTT
        for (i = 0; i < 256; i = i + 1)
            ram_main[i] = orig_x[i];
        @(negedge clk);
        alu_mode  = `ALU_MODE_NTT;
        alu_start = 1'b1;
        @(negedge clk);
        alu_start = 1'b0;
        repeat(100) @(posedge clk);
        @(negedge clk);
        rst_n = 1'b0;
        repeat(4) @(posedge clk);
        rst_n = 1'b1;
        repeat(2) @(posedge clk);

        for (i = 0; i < 256; i = i + 1)
            ram_main[i] = orig_x[i];
        run_mode(`ALU_MODE_NTT,  1'b0, "POST_RST_NTT");
        run_mode(`ALU_MODE_INTT, 1'b0, "POST_RST_INTT");
        for (i = 0; i < 256; i = i + 1) begin
            exp_mac = ({41'd0, orig_x[i]} * 64'd4193792) % Q_64;
            if (ram_main[i] !== exp_mac[22:0]) begin
                $display("[FAIL][POST_RST] idx=%0d: got=%0d, exp=%0d", i, ram_main[i], exp_mac[22:0]);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("[PASS] tb_butterfly_alu: All standalone mode & reset tests passed!");
        else
            $display("[FAIL] tb_butterfly_alu: %0d errors found!", errors);
        $finish;
    end
endmodule
