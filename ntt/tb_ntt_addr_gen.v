`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_ntt_addr_gen;
    reg  [1:0] alu_mode;
    reg  [2:0] stage;
    reg  [6:0] bfly_idx;
    reg  [7:0] mac_idx;
    wire [7:0] addr_a, addr_b, zeta_addr;

    ntt_addr_gen dut (
        .alu_mode  (alu_mode),
        .stage     (stage),
        .bfly_idx  (bfly_idx),
        .mac_idx   (mac_idx),
        .addr_a    (addr_a),
        .addr_b    (addr_b),
        .zeta_addr (zeta_addr)
    );

    integer s, b, m, errors = 0;
    reg [255:0] seen;
    reg [8:0]   exp_half_len, exp_zeta;
    reg [7:0]   exp_mask, exp_base, exp_off, exp_a, exp_b;

    initial begin
        alu_mode = 2'd0; stage = 3'd0; bfly_idx = 7'd0; mac_idx = 8'd0;
        #1;

        // -------------------------------------------------------------
        // 1. Kiểm tra ALU_MODE_NTT (8 stages x 128 butterflies)
        // -------------------------------------------------------------
        alu_mode = `ALU_MODE_NTT;
        for (s = 0; s < 8; s = s + 1) begin
            seen = 256'd0;
            exp_half_len = 9'd128 >> s;
            exp_mask     = exp_half_len[7:0] - 8'd1;
            for (b = 0; b < 128; b = b + 1) begin
                stage    = s[2:0];
                bfly_idx = b[6:0];
                #1;
                exp_base = ({1'b0, b[6:0]} & ~exp_mask) << 1;
                exp_off  = {1'b0, b[6:0]} & exp_mask;
                exp_a    = exp_base | exp_off;
                exp_b    = exp_a + exp_half_len[7:0];
                exp_zeta = (9'd1 << s) + ({2'd0, b[6:0]} >> (7 - s));

                if (addr_a !== exp_a || addr_b !== exp_b || zeta_addr !== exp_zeta[7:0]) begin
                    $display("[FAIL][NTT] st=%0d bf=%0d: got=(%0d,%0d,z=%0d), exp=(%0d,%0d,z=%0d)",
                             s, b, addr_a, addr_b, zeta_addr, exp_a, exp_b, exp_zeta[7:0]);
                    errors = errors + 1;
                end
                if (seen[addr_a] || seen[addr_b] || addr_a >= addr_b) begin
                    $display("[FAIL][NTT] Overlap/order error at st=%0d bf=%0d (%0d, %0d)",
                             s, b, addr_a, addr_b);
                    errors = errors + 1;
                end
                seen[addr_a] = 1'b1;
                seen[addr_b] = 1'b1;
            end
            if (seen !== {256{1'b1}}) begin
                $display("[FAIL][NTT] Stage %0d did not cover all 256 indices!", s);
                errors = errors + 1;
            end
        end

        // -------------------------------------------------------------
        // 2. Kiểm tra ALU_MODE_MAC (256 hệ số)
        // -------------------------------------------------------------
        alu_mode = `ALU_MODE_MAC;
        for (m = 0; m < 256; m = m + 1) begin
            mac_idx = m[7:0];
            #1;
            if (addr_a !== m[7:0] || addr_b !== m[7:0]) begin
                $display("[FAIL][MAC] mac_idx=%0d: got=(%0d,%0d)", m, addr_a, addr_b);
                errors = errors + 1;
            end
        end

        // -------------------------------------------------------------
        // 3. Kiểm tra ALU_MODE_INTT (8 stages x 128 butterflies)
        // -------------------------------------------------------------
        alu_mode = `ALU_MODE_INTT;
        for (s = 0; s < 8; s = s + 1) begin
            seen = 256'd0;
            exp_half_len = 9'd1 << s;
            exp_mask     = exp_half_len[7:0] - 8'd1;
            for (b = 0; b < 128; b = b + 1) begin
                stage    = s[2:0];
                bfly_idx = b[6:0];
                #1;
                exp_base = ({1'b0, b[6:0]} & ~exp_mask) << 1;
                exp_off  = {1'b0, b[6:0]} & exp_mask;
                exp_a    = exp_base | exp_off;
                exp_b    = exp_a + exp_half_len[7:0];
                exp_zeta = (9'd256 >> s) - 9'd1 - ({2'd0, b[6:0]} >> s);

                if (addr_a !== exp_a || addr_b !== exp_b || zeta_addr !== exp_zeta[7:0]) begin
                    $display("[FAIL][INTT] st=%0d bf=%0d: got=(%0d,%0d,z=%0d), exp=(%0d,%0d,z=%0d)",
                             s, b, addr_a, addr_b, zeta_addr, exp_a, exp_b, exp_zeta[7:0]);
                    errors = errors + 1;
                end
                if (seen[addr_a] || seen[addr_b] || addr_a >= addr_b) begin
                    $display("[FAIL][INTT] Overlap/order error at st=%0d bf=%0d (%0d, %0d)",
                             s, b, addr_a, addr_b);
                    errors = errors + 1;
                end
                seen[addr_a] = 1'b1;
                seen[addr_b] = 1'b1;
            end
            if (seen !== {256{1'b1}}) begin
                $display("[FAIL][INTT] Stage %0d did not cover all 256 indices!", s);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("[PASS] tb_ntt_addr_gen: All NTT/MAC/INTT address & zeta mappings verified!");
        else
            $display("[FAIL] tb_ntt_addr_gen: %0d errors found!", errors);
        $finish;
    end
endmodule
