`timescale 1ns/1ps
`include "../dilithium_params.vh"

module tb_ntt_zeta_rom;
    reg         clk;
    reg  [7:0]  addr;
    wire [22:0] zeta_out;

    ntt_zeta_rom dut (
        .clk      (clk),
        .addr     (addr),
        .zeta_out (zeta_out)
    );

    initial clk = 1'b0;
    always #5 clk = ~clk;

    localparam [63:0] Q_64     = 64'd8380417;
    localparam [63:0] ROOT_64  = 64'd1753;
    localparam [63:0] R_MOD_Q  = 64'd4193792; // (2^32) mod 8380417

    function [7:0] bit_rev8;
        input [7:0] x;
        integer k;
        begin
            for (k = 0; k < 8; k = k + 1)
                bit_rev8[k] = x[7 - k];
        end
    endfunction

    function [22:0] calc_zeta_mont;
        input [7:0] idx;
        reg [7:0]  br;
        reg [63:0] base_p, res;
        integer k;
        begin
            if (idx == 8'd0) begin
                calc_zeta_mont = 23'd0;
            end else begin
                br     = bit_rev8(idx);
                res    = 64'd1;
                base_p = ROOT_64;
                for (k = 0; k < 8; k = k + 1) begin
                    if (br[k])
                        res = (res * base_p) % Q_64;
                    base_p = (base_p * base_p) % Q_64;
                end
                res = (res * R_MOD_Q) % Q_64;
                calc_zeta_mont = res[22:0];
            end
        end
    endfunction

    integer i, errors = 0;
    reg [22:0] exp_val;

    initial begin
        addr = 8'd0;
        repeat(2) @(posedge clk);

        for (i = 0; i < 256; i = i + 1) begin
            @(negedge clk);
            addr = i[7:0];
            @(posedge clk);
            #1;
            exp_val = calc_zeta_mont(i[7:0]);
            if (zeta_out !== exp_val) begin
                $display("[FAIL] addr=%0d: got=%0d, exp=%0d", i, zeta_out, exp_val);
                errors = errors + 1;
            end
        end

        if (errors == 0)
            $display("[PASS] tb_ntt_zeta_rom: All 256 Montgomery zeta constants verified!");
        else
            $display("[FAIL] tb_ntt_zeta_rom: %0d errors found!", errors);
        $finish;
    end
endmodule
