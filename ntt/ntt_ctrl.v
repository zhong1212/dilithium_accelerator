`include "../dilithium_params.vh"

module ntt_ctrl (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       alu_start,
    input  wire [1:0] alu_mode,      // 00: NTT, 01: MAC, 10: INTT
    output reg        alu_done,

    // Xuất tín hiệu điều khiển đường ống sang ntt_mod_arith & ntt_zeta_rom
    output wire       en_mul,
    output wire       en_mont1,
    output wire       en_mont2,
    output wire       en_inv_mul,
    output wire       en_inv_mont1,
    output wire       en_inv_mont2,
    output reg  [2:0] stage_t4,
    output reg  [7:0] zeta_addr_r,

    // Điều khiển ghi/đọc BRAM
    input  wire [7:0] gen_addr_a,
    input  wire [7:0] gen_addr_b,
    input  wire [7:0] gen_zeta_addr,
    output reg  [2:0] stage,
    output reg  [6:0] bfly_idx,
    output reg  [7:0] mac_idx,
    output reg  [7:0] addr_a,
    output reg  [7:0] addr_b,
    output reg        we_a,
    output reg        we_b
);

    reg running;
    reg phase;     // 0: Nhịp chẵn (Đọc & MUL/MONT2), 1: Nhịp lẻ (Ghi & MONT1/INV)
    reg draining;  // 1: Đã phát hết lệnh đọc của stage hiện tại, chờ xả sạch ống

    // Thanh ghi dịch theo dõi trạng thái hợp lệ và địa chỉ ghi trả kết quả
    reg       v_t1, v_t2, v_t3, v_t4, v_t5_inv, v_t6_inv;
    reg [7:0] addr_a_t1, addr_a_t2, addr_a_t3, addr_a_t4, addr_a_t5_inv, addr_a_t6_inv;
    reg [7:0] addr_b_t1, addr_b_t2, addr_b_t3, addr_b_t4, addr_b_t5_inv, addr_b_t6_inv;
    reg [2:0] stage_t1, stage_t2, stage_t3;

    wire is_intt_st7_t4 = (alu_mode == `ALU_MODE_INTT) && (stage_t4 == 3'd7);

    assign en_mul       = running && (phase == 1'b0) && v_t1;
    assign en_mont1     = running && (phase == 1'b1) && v_t2;
    assign en_mont2     = running && (phase == 1'b0) && v_t3;
    assign en_inv_mul   = running && (phase == 1'b1) && v_t4 && is_intt_st7_t4;
    assign en_inv_mont1 = running && (phase == 1'b0) && v_t5_inv;
    assign en_inv_mont2 = running && (phase == 1'b1) && v_t6_inv;

    wire pipe_empty = !(v_t1 || v_t2 || v_t3 || v_t4 || v_t5_inv || v_t6_inv || we_a || we_b);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            running       <= 1'b0;
            alu_done      <= 1'b0;
            phase         <= 1'b0;
            draining      <= 1'b0;
            stage         <= 3'd0;
            bfly_idx      <= 7'd0;
            mac_idx       <= 8'd0;
            addr_a        <= 8'd0;
            addr_b        <= 8'd0;
            we_a          <= 1'b0;
            we_b          <= 1'b0;
            zeta_addr_r   <= 8'd0;
            v_t1          <= 1'b0;
            v_t2          <= 1'b0;
            v_t3          <= 1'b0;
            v_t4          <= 1'b0;
            v_t5_inv      <= 1'b0;
            v_t6_inv      <= 1'b0;
            addr_a_t1     <= 8'd0;
            addr_b_t1     <= 8'd0;
            stage_t1      <= 3'd0;
            addr_a_t2     <= 8'd0;
            addr_b_t2     <= 8'd0;
            stage_t2      <= 3'd0;
            addr_a_t3     <= 8'd0;
            addr_b_t3     <= 8'd0;
            stage_t3      <= 3'd0;
            addr_a_t4     <= 8'd0;
            addr_b_t4     <= 8'd0;
            stage_t4      <= 3'd0;
            addr_a_t5_inv <= 8'd0;
            addr_b_t5_inv <= 8'd0;
            addr_a_t6_inv <= 8'd0;
            addr_b_t6_inv <= 8'd0;
        end else begin
            alu_done <= 1'b0;
            we_a     <= 1'b0;
            we_b     <= 1'b0;

            if (!running) begin
                if (alu_start) begin
                    running  <= 1'b1;
                    phase    <= 1'b0;
                    draining <= 1'b0;
                    stage    <= 3'd0;
                    bfly_idx <= 7'd0;
                    mac_idx  <= 8'd0;
                    v_t1     <= 1'b0;
                    v_t2     <= 1'b0;
                    v_t3     <= 1'b0;
                    v_t4     <= 1'b0;
                    v_t5_inv <= 1'b0;
                    v_t6_inv <= 1'b0;
                end
            end else begin
                if (phase == 1'b0) begin
                    // ---------------------------------------------------------
                    // NHỊP CHẴN: Phát lệnh ĐỌC & đẩy các tầng T2 (MUL), T4 (MONT2), T6 (INV_MONT1)
                    // ---------------------------------------------------------
                    if (draining && pipe_empty) begin
                        if (alu_mode == `ALU_MODE_MAC || stage == 3'd7) begin
                            running  <= 1'b0;
                            alu_done <= 1'b1;
                        end else begin
                            stage    <= stage + 3'd1;
                            bfly_idx <= 7'd0;
                            draining <= 1'b0;
                            phase    <= 1'b0;
                        end
                    end else begin
                        if (!draining) begin
                            addr_a      <= gen_addr_a;
                            addr_b      <= gen_addr_b;
                            zeta_addr_r <= gen_zeta_addr;
                            v_t1        <= 1'b1;
                            addr_a_t1   <= gen_addr_a;
                            addr_b_t1   <= gen_addr_b;
                            stage_t1    <= stage;

                            if (alu_mode == `ALU_MODE_MAC) begin
                                if (mac_idx == 8'd255)
                                    draining <= 1'b1;
                                else
                                    mac_idx  <= mac_idx + 8'd1;
                            end else begin
                                if (bfly_idx == 7'd127)
                                    draining <= 1'b1;
                                else
                                    bfly_idx <= bfly_idx + 7'd1;
                            end
                        end else begin
                            v_t1 <= 1'b0;
                        end

                        // T2 (từ T1)
                        v_t2      <= v_t1;
                        addr_a_t2 <= addr_a_t1;
                        addr_b_t2 <= addr_b_t1;
                        stage_t2  <= stage_t1;

                        // T4 (từ T3)
                        v_t4      <= v_t3;
                        addr_a_t4 <= addr_a_t3;
                        addr_b_t4 <= addr_b_t3;
                        stage_t4  <= stage_t3;

                        // T6 (từ T5_inv)
                        v_t6_inv      <= v_t5_inv;
                        addr_a_t6_inv <= addr_a_t5_inv;
                        addr_b_t6_inv <= addr_b_t5_inv;

                        phase <= 1'b1;
                    end
                end else begin
                    // ---------------------------------------------------------
                    // NHỊP LẺ: Phát lệnh GHI & đẩy các tầng T3 (MONT1), T5 (INV_MUL)
                    // ---------------------------------------------------------
                    // T3 (từ T2)
                    v_t3      <= v_t2;
                    addr_a_t3 <= addr_a_t2;
                    addr_b_t3 <= addr_b_t2;
                    stage_t3  <= stage_t2;

                    // T5: Ghi bình thường hoặc rẽ vào nhánh INV_MUL (INTT stage 7)
                    if (v_t4) begin
                        if (is_intt_st7_t4) begin
                            v_t5_inv      <= 1'b1;
                            addr_a_t5_inv <= addr_a_t4;
                            addr_b_t5_inv <= addr_b_t4;
                        end else begin
                            v_t5_inv <= 1'b0;
                            we_a     <= 1'b1;
                            we_b     <= (alu_mode != `ALU_MODE_MAC);
                            addr_a   <= addr_a_t4;
                            addr_b   <= addr_b_t4;
                        end
                    end else begin
                        v_t5_inv <= 1'b0;
                    end

                    // T7: Ghi kết quả sau khi nhân INV_N_MONT (INTT stage 7)
                    if (v_t6_inv) begin
                        we_a   <= 1'b1;
                        we_b   <= 1'b1;
                        addr_a <= addr_a_t6_inv;
                        addr_b <= addr_b_t6_inv;
                    end

                    phase <= 1'b0;
                end
            end
        end
    end

endmodule
