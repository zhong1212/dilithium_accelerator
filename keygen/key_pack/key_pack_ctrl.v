`include "../../dilithium_params.vh"

module key_pack_ctrl (
    input  wire       clk,
    input  wire       rst_n,
    input  wire       shk256_free_for_pack,
    input  wire       t_coeff_valid,
    output wire       t_coeff_ready,
    output reg        done,

    // Cờ trạng thái từ Datapath
    input  wire       t1_word_ready,
    input  wire       t0_word_ready,
    input  wire       s_word_ready,
    input  wire       pack_shk256_in_ready,
    input  wire       pack_shk256_out_valid,

    // Điều khiển Datapath
    output reg        pack_shk256_init,
    output wire       pack_shk256_in_valid,
    output wire       pack_shk256_in_last,
    output wire       pack_shk256_out_ready,
    output wire       pk_src_is_rho,
    output reg  [1:0] rho_word_idx,

    output wire       pk_wr_en,
    output wire [7:0] pk_wr_addr,
    output wire       sk_wr_en,
    output wire [8:0] sk_wr_addr,
    output wire [1:0] sk_src_sel,      // 0: rho, 1: K, 2: s1/s2, 3: t0
    output wire       sk_is_tr,
    output wire       t1_pop,
    output wire       t0_pop,
    output wire       s_pop
);
    localparam KP_WAIT_FREE  = 3'd0,
               KP_INIT_TR    = 3'd1,
               KP_SEND_RHO   = 3'd2,
               KP_SEND_K     = 3'd3,
               KP_STREAM_T   = 3'd4,
               KP_SQUEEZE_TR = 3'd5,
               KP_DONE       = 3'd6,
               KP_WAIT_CLEAR = 3'd7;

    reg [2:0] state;
    reg [7:0] pk_cnt;    // 0..163
    reg [8:0] sk_s_cnt;  // 16..111 (96 words s1||s2)
    reg [8:0] sk_t0_cnt; // 112..319 (208 words t0)
    reg [2:0] tr_cnt;    // 0..7 (8 words tr -> sk[8..15])
    reg       tr_done;

    // Tín hiệu điều khiển tổ hợp (triệt tiêu trễ 1 chu kỳ & chống tràn t0_shift/t1_shift)
    assign t_coeff_ready = (state == KP_STREAM_T) && pack_shk256_in_ready && !t0_word_ready && !t1_word_ready;
    assign pk_src_is_rho = (state == KP_SEND_RHO);

    wire rho_fire = (state == KP_SEND_RHO) && pack_shk256_in_ready;
    wire t1_fire  = (state == KP_STREAM_T) && t1_word_ready && pack_shk256_in_ready;
    wire s_fire   = (state == KP_STREAM_T) && s_word_ready && (sk_s_cnt <= 9'd111);
    wire t0_fire  = ((state == KP_STREAM_T) || (state == KP_SQUEEZE_TR)) &&
                    !s_fire && t0_word_ready && (sk_t0_cnt <= 9'd319);
    wire tr_fire  = (state == KP_SQUEEZE_TR) && !t0_fire && !tr_done && pack_shk256_out_valid;

    assign t1_pop                = t1_fire;
    assign s_pop                 = s_fire;
    assign t0_pop                = t0_fire;
    assign pack_shk256_in_valid  = (state == KP_SEND_RHO) || t1_fire;
    assign pack_shk256_in_last   = t1_fire && (pk_cnt == 8'd163);
    assign pack_shk256_out_ready = (state == KP_SQUEEZE_TR) && !t0_fire && !tr_done;

    assign pk_wr_en   = rho_fire || t1_fire;
    assign pk_wr_addr = pk_cnt;

    assign sk_is_tr   = tr_fire;
    assign sk_wr_en   = rho_fire || (state == KP_SEND_K) || s_fire || t0_fire || tr_fire;
    assign sk_wr_addr = rho_fire             ? {7'd0, rho_word_idx} :
                        (state == KP_SEND_K) ? (9'd4 + {7'd0, rho_word_idx}) :
                        s_fire               ? sk_s_cnt :
                        t0_fire              ? sk_t0_cnt :
                                               (9'd8 + {6'd0, tr_cnt});
    assign sk_src_sel = rho_fire             ? 2'd0 :
                        (state == KP_SEND_K) ? 2'd1 :
                        s_fire               ? 2'd2 : 2'd3;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            state            <= KP_WAIT_FREE;
            done             <= 1'b0;
            pack_shk256_init <= 1'b0;
            rho_word_idx     <= 2'd0;
            pk_cnt           <= 8'd0;
            sk_s_cnt         <= 9'd16;
            sk_t0_cnt        <= 9'd112;
            tr_cnt           <= 3'd0;
            tr_done          <= 1'b0;
        end else begin
            done             <= 1'b0;
            pack_shk256_init <= 1'b0;

            case (state)
                KP_WAIT_FREE: begin
                    if (shk256_free_for_pack) begin
                        pk_cnt    <= 8'd0;
                        sk_s_cnt  <= 9'd16;
                        sk_t0_cnt <= 9'd112;
                        tr_done   <= 1'b0;
                        state     <= KP_INIT_TR;
                    end
                end

                KP_INIT_TR: begin
                    pack_shk256_init <= 1'b1;
                    rho_word_idx     <= 2'd0;
                    state            <= KP_SEND_RHO;
                end

                KP_SEND_RHO: begin
                    if (rho_fire) begin
                        pk_cnt <= pk_cnt + 8'd1;
                        if (rho_word_idx == 2'd3) begin
                            rho_word_idx <= 2'd0;
                            state        <= KP_SEND_K;
                        end else begin
                            rho_word_idx <= rho_word_idx + 2'd1;
                        end
                    end
                end

                KP_SEND_K: begin
                    if (rho_word_idx == 2'd3) begin
                        state <= KP_STREAM_T;
                    end else begin
                        rho_word_idx <= rho_word_idx + 2'd1;
                    end
                end

                KP_STREAM_T: begin
                    if (s_fire)  sk_s_cnt  <= sk_s_cnt + 9'd1;
                    if (t0_fire) sk_t0_cnt <= sk_t0_cnt + 9'd1;
                    if (t1_fire) begin
                        if (pk_cnt == 8'd163) begin
                            tr_cnt <= 3'd0;
                            state  <= KP_SQUEEZE_TR;
                        end else begin
                            pk_cnt <= pk_cnt + 8'd1;
                        end
                    end
                end

                KP_SQUEEZE_TR: begin
                    if (t0_fire) begin
                        sk_t0_cnt <= sk_t0_cnt + 9'd1;
                        if (tr_done && (sk_t0_cnt == 9'd319))
                            state <= KP_DONE;
                    end else if (tr_fire) begin
                        if (tr_cnt == 3'd7) begin
                            tr_done <= 1'b1;
                            if (sk_t0_cnt == 9'd320)
                                state <= KP_DONE;
                        end else begin
                            tr_cnt <= tr_cnt + 3'd1;
                        end
                    end else if (tr_done && (sk_t0_cnt == 9'd320)) begin
                        state <= KP_DONE;
                    end
                end

                KP_DONE: begin
                    done  <= 1'b1;
                    state <= KP_WAIT_CLEAR;
                end

                KP_WAIT_CLEAR: begin
                    if (!shk256_free_for_pack)
                        state <= KP_WAIT_FREE;
                end
            endcase
        end
    end
endmodule
