`include "../../dilithium_params.vh"

module t_compute_ctrl (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       start,
    output reg        done,

    // Điều khiển u_keccak_256 (Bước 1 & Bước 2)
    output reg        shk256_init,
    output wire       shk256_in_valid,
    output wire       shk256_in_last,
    output wire       shk256_out_ready,
    output reg  [2:0] shk256_in_sel,
    output reg  [3:0] shk256_word_idx,
    input  wire       shk256_in_ready,
    input  wire       shk256_out_valid,

    output wire       rho_wr_en,
    output wire       rhop_wr_en,
    output wire       k_wr_en,
    output wire [2:0] seed_wr_idx,

    // Cờ nhượng quyền u_keccak_256 cho key_pack_engine
    output reg        shk256_free_for_pack,

    // Điều khiển lấy mẫu s1, s2 (64-bit -> 16 nibble)
    output wire       gear256_load,
    output wire       gear256_step,
    input  wire       gear256_empty,
    input  wire       rej_bounded_ok,
    output wire       s_wr_en,
    output reg        s_is_s2,
    output reg  [1:0] s_poly_idx,
    output wire [7:0] s_wr_addr,

    // Điều khiển u_keccak_128 (Bước 3)
    output reg        shk128_init,
    output wire       shk128_in_valid,
    output wire       shk128_in_last,
    output wire       shk128_out_ready,
    output wire [2:0] shk128_in_sel,
    output reg  [1:0] a_i_idx,
    output reg  [1:0] a_j_idx,
    input  wire       shk128_in_ready,
    input  wire       shk128_out_valid,

    // Điều khiển lấy mẫu A (Gearbox 64b -> 24b)
    output wire       gear128_load,
    output wire       gear128_step,
    input  wire       gear128_has_24b,
    input  wire       rej_ntt_ok,
    output wire       a_wr_en,
    output reg        a_wr_bank,
    output wire [7:0] a_wr_addr,

    // Điều khiển Unified ALU & Streaming sang key_pack_engine
    output reg        alu_start,
    output reg  [1:0] alu_mode,
    output reg        mac_first,
    output reg  [1:0] active_s1_idx,
    output reg        a_rd_bank,
    input  wire       alu_done,

    // Streaming t_i[m] sang key_pack_engine
    output reg  [1:0] t_out_poly_idx,
    output reg  [7:0] t_out_coeff_idx,
    output reg        t_stream_en,
    output reg        t_coeff_valid,
    input  wire       t_coeff_ready
);

    // =========================================================================
    // 1. FSM_256: Bước 1 (Mở rộng Seed) & Bước 2 (ExpandS)
    // =========================================================================
    localparam F256_IDLE      = 3'd0,
               F256_SEED_INIT = 3'd1,
               F256_SEED_ABS  = 3'd2,
               F256_SEED_SQZ  = 3'd3,
               F256_S_INIT    = 3'd4,
               F256_S_ABS     = 3'd5,
               F256_S_SQZ     = 3'd6,
               F256_DONE      = 3'd7;

    reg [2:0] st256;
    reg [3:0] abs_cnt256;
    reg [3:0] sqz_cnt256;
    reg [2:0] poly_cnt_s;  // 0..7 (0..3: s1, 4..7: s2)
    reg [7:0] coeff_cnt_s; // 0..255
    reg       rho_ready;
    reg       s1_all_done;
    reg       s2_all_done;

    // Xuất tín hiệu tổ hợp trực tiếp từ trạng thái & bộ đếm (triệt tiêu trễ 1 nhịp)
    assign shk256_in_valid  = (st256 == F256_SEED_ABS) || (st256 == F256_S_ABS);
    assign shk256_in_last   = ((st256 == F256_SEED_ABS) && (abs_cnt256 == 4'd4)) ||
                              ((st256 == F256_S_ABS)    && (abs_cnt256 == 4'd8));
    assign shk256_out_ready = (st256 == F256_SEED_SQZ) ||
                              ((st256 == F256_S_SQZ) && gear256_empty);

    wire seed_sqz_fire = (st256 == F256_SEED_SQZ) && shk256_out_valid && shk256_out_ready;
    assign rho_wr_en   = seed_sqz_fire && (sqz_cnt256 < 4'd4);
    assign rhop_wr_en  = seed_sqz_fire && (sqz_cnt256 >= 4'd4) && (sqz_cnt256 < 4'd12);
    assign k_wr_en     = seed_sqz_fire && (sqz_cnt256 >= 4'd12);
    assign seed_wr_idx = (sqz_cnt256 < 4'd4)  ? {1'b0, sqz_cnt256[1:0]} :
                         (sqz_cnt256 < 4'd12) ? (sqz_cnt256[2:0] - 3'd4) :
                                                {1'b0, sqz_cnt256[1:0]};

    assign gear256_load = (st256 == F256_S_SQZ) && gear256_empty && shk256_out_valid;
    assign gear256_step = (st256 == F256_S_SQZ) && !gear256_empty;
    assign s_wr_en      = (st256 == F256_S_SQZ) && !gear256_empty && rej_bounded_ok;
    assign s_wr_addr    = coeff_cnt_s;

    always @(*) begin
        if (st256 == F256_SEED_ABS) begin
            shk256_in_sel   = (abs_cnt256 < 4'd4) ? 3'd0 : 3'd1;
            shk256_word_idx = abs_cnt256;
        end else if (st256 == F256_S_ABS) begin
            shk256_in_sel   = (abs_cnt256 < 4'd8) ? 3'd2 : 3'd3;
            shk256_word_idx = abs_cnt256;
        end else begin
            shk256_in_sel   = 3'd0;
            shk256_word_idx = 4'd0;
        end
    end

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st256                <= F256_IDLE;
            shk256_init          <= 1'b0;
            shk256_free_for_pack <= 1'b0;
            s_is_s2              <= 1'b0;
            s_poly_idx           <= 2'd0;
            abs_cnt256           <= 4'd0;
            sqz_cnt256           <= 4'd0;
            poly_cnt_s           <= 3'd0;
            coeff_cnt_s          <= 8'd0;
            rho_ready            <= 1'b0;
            s1_all_done          <= 1'b0;
            s2_all_done          <= 1'b0;
        end else begin
            shk256_init <= 1'b0;
            case (st256)
                F256_IDLE: begin
                    if (start) begin
                        shk256_free_for_pack <= 1'b0;
                        rho_ready            <= 1'b0;
                        s1_all_done          <= 1'b0;
                        s2_all_done          <= 1'b0;
                        st256                <= F256_SEED_INIT;
                    end
                end

                F256_SEED_INIT: begin
                    shk256_init <= 1'b1;
                    abs_cnt256  <= 4'd0;
                    st256       <= F256_SEED_ABS;
                end

                F256_SEED_ABS: begin
                    if (shk256_in_valid && shk256_in_ready) begin
                        if (abs_cnt256 == 4'd4) begin
                            sqz_cnt256 <= 4'd0;
                            st256      <= F256_SEED_SQZ;
                        end else begin
                            abs_cnt256 <= abs_cnt256 + 4'd1;
                        end
                    end
                end

                F256_SEED_SQZ: begin
                    if (shk256_out_valid && shk256_out_ready) begin
                        if (sqz_cnt256 == 4'd15) begin
                            rho_ready  <= 1'b1;
                            poly_cnt_s <= 3'd0;
                            st256      <= F256_S_INIT;
                        end else begin
                            sqz_cnt256 <= sqz_cnt256 + 4'd1;
                        end
                    end
                end

                F256_S_INIT: begin
                    shk256_init <= 1'b1;
                    abs_cnt256  <= 4'd0;
                    coeff_cnt_s <= 8'd0;
                    s_is_s2     <= poly_cnt_s[2];
                    s_poly_idx  <= poly_cnt_s[1:0];
                    st256       <= F256_S_ABS;
                end

                F256_S_ABS: begin
                    if (shk256_in_valid && shk256_in_ready) begin
                        if (abs_cnt256 == 4'd8) begin
                            st256 <= F256_S_SQZ;
                        end else begin
                            abs_cnt256 <= abs_cnt256 + 4'd1;
                        end
                    end
                end

                F256_S_SQZ: begin
                    if (!gear256_empty && rej_bounded_ok) begin
                        if (coeff_cnt_s == 8'd255) begin
                            if (poly_cnt_s == 3'd3)
                                s1_all_done <= 1'b1;
                            if (poly_cnt_s == 3'd7) begin
                                s2_all_done <= 1'b1;
                                st256       <= F256_DONE;
                            end else begin
                                poly_cnt_s <= poly_cnt_s + 3'd1;
                                st256      <= F256_S_INIT;
                            end
                        end else begin
                            coeff_cnt_s <= coeff_cnt_s + 8'd1;
                        end
                    end
                end

                F256_DONE: begin
                    shk256_free_for_pack <= 1'b1;
                    if (start) begin
                        shk256_free_for_pack <= 1'b0;
                        rho_ready            <= 1'b0;
                        s1_all_done          <= 1'b0;
                        s2_all_done          <= 1'b0;
                        st256                <= F256_SEED_INIT;
                    end
                end
            endcase
        end
    end

    // =========================================================================
    // 2. Scoreboard & FSM_128: Bước 3 (ExpandA với 2 bank Ping-Pong)
    // =========================================================================
    reg [1:0] bank_full;     // 1: bank đang giữ đa thức A_{i,j} chờ MAC
    reg [1:0] bank_consumed; // Xung từ FSM_ARITH báo đã đọc xong bank
    reg       cur_wr_bank;

    localparam F128_IDLE = 2'd0,
               F128_INIT = 2'd1,
               F128_ABS  = 2'd2,
               F128_SQZ  = 2'd3;

    reg [1:0] st128;
    reg [2:0] abs_cnt128;
    reg [7:0] coeff_cnt_a;
    reg [4:0] a_poly_seq; // 0..15 (i*4 + j)

    assign shk128_in_valid  = (st128 == F128_ABS);
    assign shk128_in_sel    = abs_cnt128;
    assign shk128_in_last   = (st128 == F128_ABS) && (abs_cnt128 == 3'd4);
    assign shk128_out_ready = (st128 == F128_SQZ) && !gear128_has_24b;

    assign gear128_load = (st128 == F128_SQZ) && !gear128_has_24b && shk128_out_valid;
    assign gear128_step = (st128 == F128_SQZ) && gear128_has_24b;
    assign a_wr_en      = (st128 == F128_SQZ) && gear128_has_24b && rej_ntt_ok;
    assign a_wr_addr    = coeff_cnt_a;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st128       <= F128_IDLE;
            shk128_init <= 1'b0;
            a_i_idx     <= 2'd0;
            a_j_idx     <= 2'd0;
            a_wr_bank   <= 1'b0;
            abs_cnt128  <= 3'd0;
            coeff_cnt_a <= 8'd0;
            a_poly_seq  <= 5'd0;
            cur_wr_bank <= 1'b0;
            bank_full   <= 2'b00;
        end else begin
            shk128_init <= 1'b0;

            // Xóa cờ bank_full khi FSM_ARITH báo đã dùng xong
            if (bank_consumed[0]) bank_full[0] <= 1'b0;
            if (bank_consumed[1]) bank_full[1] <= 1'b0;

            case (st128)
                F128_IDLE: begin
                    if (rho_ready && !shk256_free_for_pack && !start) begin
                        a_poly_seq  <= 5'd0;
                        cur_wr_bank <= 1'b0;
                        st128       <= F128_INIT;
                    end
                end

                F128_INIT: begin
                    // Chỉ bắt đầu sinh đa thức mới nếu bank ghi hiện tại đang rảnh
                    if (!bank_full[cur_wr_bank]) begin
                        shk128_init <= 1'b1;
                        abs_cnt128  <= 3'd0;
                        coeff_cnt_a <= 8'd0;
                        a_i_idx     <= a_poly_seq[3:2];
                        a_j_idx     <= a_poly_seq[1:0];
                        a_wr_bank   <= cur_wr_bank;
                        st128       <= F128_ABS;
                    end
                end

                F128_ABS: begin
                    if (shk128_in_valid && shk128_in_ready) begin
                        if (abs_cnt128 == 3'd4)
                            st128 <= F128_SQZ;
                        else
                            abs_cnt128 <= abs_cnt128 + 3'd1;
                    end
                end

                F128_SQZ: begin
                    if (gear128_has_24b && rej_ntt_ok) begin
                        if (coeff_cnt_a == 8'd255) begin
                            bank_full[cur_wr_bank] <= 1'b1;
                            cur_wr_bank            <= ~cur_wr_bank;
                            if (a_poly_seq == 5'd15)
                                st128 <= F128_IDLE;
                            else begin
                                a_poly_seq <= a_poly_seq + 5'd1;
                                st128      <= F128_INIT;
                            end
                        end else begin
                            coeff_cnt_a <= coeff_cnt_a + 8'd1;
                        end
                    end
                end
            endcase
        end
    end

    // =========================================================================
    // 3. FSM_ARITH: Bước 4 (NTT(s1) -> MAC(A, s1_hat) -> INTT -> Stream t + s2)
    // =========================================================================
    localparam FA_IDLE       = 4'd0,
               FA_NTT_S1     = 4'd1,
               FA_MAC_WAIT   = 4'd2,
               FA_MAC_RUN    = 4'd3,
               FA_INTT_RUN   = 4'd4,
               FA_WAIT_S2    = 4'd5,
               FA_STREAM_PRE = 4'd6,
               FA_STREAM_T   = 4'd7,
               FA_DONE       = 4'd8;

    reg [3:0] st_arith;
    reg [1:0] row_i, col_j;
    reg       cur_rd_bank;
    reg       alu_busy;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            st_arith        <= FA_IDLE;
            done            <= 1'b0;
            alu_start       <= 1'b0;
            alu_mode        <= `ALU_MODE_NTT;
            mac_first       <= 1'b0;
            active_s1_idx   <= 2'd0;
            a_rd_bank       <= 1'b0;
            bank_consumed   <= 2'b00;
            row_i           <= 2'd0;
            col_j           <= 2'd0;
            cur_rd_bank     <= 1'b0;
            alu_busy        <= 1'b0;
            t_out_poly_idx  <= 2'd0;
            t_out_coeff_idx <= 8'd0;
            t_stream_en     <= 1'b0;
            t_coeff_valid   <= 1'b0;
        end else begin
            done          <= 1'b0;
            alu_start     <= 1'b0;
            bank_consumed <= 2'b00;

            case (st_arith)
                FA_IDLE: begin
                    if (s1_all_done && !shk256_free_for_pack && !start) begin
                        active_s1_idx <= 2'd0;
                        alu_busy      <= 1'b0;
                        st_arith      <= FA_NTT_S1;
                    end
                end

                FA_NTT_S1: begin
                    if (!alu_busy) begin
                        alu_mode  <= `ALU_MODE_NTT;
                        alu_start <= 1'b1;
                        alu_busy  <= 1'b1;
                    end else if (alu_done) begin
                        alu_busy <= 1'b0;
                        if (active_s1_idx == 2'd3) begin
                            row_i       <= 2'd0;
                            col_j       <= 2'd0;
                            cur_rd_bank <= 1'b0;
                            st_arith    <= FA_MAC_WAIT;
                        end else begin
                            active_s1_idx <= active_s1_idx + 2'd1;
                        end
                    end
                end

                FA_MAC_WAIT: begin
                    if (bank_full[cur_rd_bank]) begin
                        alu_mode      <= `ALU_MODE_MAC;
                        mac_first     <= (col_j == 2'd0);
                        active_s1_idx <= col_j;
                        a_rd_bank     <= cur_rd_bank;
                        alu_start     <= 1'b1;
                        alu_busy      <= 1'b1;
                        st_arith      <= FA_MAC_RUN;
                    end
                end

                FA_MAC_RUN: begin
                    if (alu_done) begin
                        alu_busy                   <= 1'b0;
                        bank_consumed[cur_rd_bank] <= 1'b1;
                        cur_rd_bank                <= ~cur_rd_bank;
                        if (col_j == 2'd3) begin
                            st_arith <= FA_INTT_RUN;
                        end else begin
                            col_j    <= col_j + 2'd1;
                            st_arith <= FA_MAC_WAIT;
                        end
                    end
                end

                FA_INTT_RUN: begin
                    if (!alu_busy) begin
                        alu_mode  <= `ALU_MODE_INTT;
                        alu_start <= 1'b1;
                        alu_busy  <= 1'b1;
                    end else if (alu_done) begin
                        alu_busy <= 1'b0;
                        if (s2_all_done) begin
                            t_out_poly_idx  <= row_i;
                            t_out_coeff_idx <= 8'd0;
                            t_stream_en     <= 1'b1;
                            t_coeff_valid   <= 1'b0;
                            st_arith        <= FA_STREAM_PRE;
                        end else begin
                            st_arith <= FA_WAIT_S2;
                        end
                    end
                end

                FA_WAIT_S2: begin
                    if (s2_all_done) begin
                        t_out_poly_idx  <= row_i;
                        t_out_coeff_idx <= 8'd0;
                        t_stream_en     <= 1'b1;
                        t_coeff_valid   <= 1'b0;
                        st_arith        <= FA_STREAM_PRE;
                    end
                end

                FA_STREAM_PRE: begin
                    // Đợi 1 nhịp BRAM đồng bộ xuất dữ liệu hợp lệ tại t_out_coeff_idx
                    t_coeff_valid <= 1'b1;
                    st_arith      <= FA_STREAM_T;
                end

                FA_STREAM_T: begin
                    if (t_coeff_valid && t_coeff_ready) begin
                        t_coeff_valid <= 1'b0;
                        if (t_out_coeff_idx == 8'd255) begin
                            t_stream_en <= 1'b0;
                            if (row_i == 2'd3) begin
                                st_arith <= FA_DONE;
                            end else begin
                                row_i    <= row_i + 2'd1;
                                col_j    <= 2'd0;
                                st_arith <= FA_MAC_WAIT;
                            end
                        end else begin
                            t_out_coeff_idx <= t_out_coeff_idx + 8'd1;
                            st_arith        <= FA_STREAM_PRE;
                        end
                    end
                end

                FA_DONE: begin
                    done     <= 1'b1;
                    st_arith <= FA_IDLE;
                end
            endcase
        end
    end

endmodule
