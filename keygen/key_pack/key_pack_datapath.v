module key_pack_datapath (
    input  wire         clk,
    input  wire         rst_n,

    // Dữ liệu đầu vào từ t_compute_engine
    input  wire [255:0] reg_rho,
    input  wire [255:0] reg_K,
    input  wire         s_orig_valid,
    input  wire [2:0]   s_orig_3bit,
    input  wire         t_coeff_valid,
    input  wire         t_coeff_ready,
    input  wire [22:0]  t_coeff_data,

    // Điều khiển từ key_pack_ctrl
    input  wire         pk_src_is_rho,
    input  wire [1:0]   rho_word_idx,
    input  wire [1:0]   sk_src_sel,
    input  wire         sk_is_tr,
    input  wire         t1_pop,
    input  wire         t0_pop,
    input  wire         s_pop,

    output wire         t1_word_ready,
    output wire         t0_word_ready,
    output wire         s_word_ready,

    // Giao tiếp mượn u_keccak_256
    output wire [63:0]  pack_shk256_in_data,
    output wire [7:0]   pack_shk256_in_keep,
    input  wire [63:0]  pack_shk256_out_data,

    // Đầu ra pk & sk 64-bit
    output wire [63:0]  pk_wr_data,
    output wire [63:0]  sk_wr_data
);
    // 1. Khối tổ hợp Power2Round_q(r, d = 13)
    // r = r1 * 2^13 + r0, với r0 in (-4096, 4096]
    wire [12:0] r_low    = t_coeff_data[12:0];
    wire [9:0]  r_high   = t_coeff_data[22:13];
    wire        round_up = (r_low > 13'd4096);
    wire [9:0]  t1_coeff = round_up ? (r_high + 10'd1) : r_high;
    // Chuẩn hóa t0 theo FIPS 204: lưu dạng 2^(d-1) - r0 = 4096 - r0 (không âm 13-bit)
    wire [12:0] t0_packed_coeff = round_up ? (13'd4096 + (14'd8192 - r_low)) : (13'd4096 - r_low);

    // 2. t1_packer (10-bit -> 64-bit qua thanh ghi dịch 128-bit)
    reg [127:0] t1_shift;
    reg [7:0]   t1_bits;
    wire        t_take = t_coeff_valid && t_coeff_ready;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t1_shift <= 128'd0;
            t1_bits  <= 8'd0;
        end else begin
            case ({t_take, t1_pop})
                2'b10: begin
                    t1_shift <= t1_shift | ({118'd0, t1_coeff} << t1_bits);
                    t1_bits  <= t1_bits + 8'd10;
                end
                2'b01: begin
                    t1_shift <= t1_shift >> 64;
                    t1_bits  <= t1_bits - 8'd64;
                end
                2'b11: begin
                    t1_shift <= (t1_shift >> 64) | ({118'd0, t1_coeff} << (t1_bits - 8'd64));
                    t1_bits  <= t1_bits - 8'd54;
                end
                default: ;
            endcase
        end
    end
    assign t1_word_ready = (t1_bits >= 8'd64);

    // 3. t0_packer (13-bit -> 64-bit qua thanh ghi dịch 128-bit)
    reg [127:0] t0_shift;
    reg [7:0]   t0_bits;

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            t0_shift <= 128'd0;
            t0_bits  <= 8'd0;
        end else begin
            case ({t_take, t0_pop})
                2'b10: begin
                    t0_shift <= t0_shift | ({115'd0, t0_packed_coeff} << t0_bits);
                    t0_bits  <= t0_bits + 8'd13;
                end
                2'b01: begin
                    t0_shift <= t0_shift >> 64;
                    t0_bits  <= t0_bits - 8'd64;
                end
                2'b11: begin
                    t0_shift <= (t0_shift >> 64) | ({115'd0, t0_packed_coeff} << (t0_bits - 8'd64));
                    t0_bits  <= t0_bits - 8'd51;
                end
                default: ;
            endcase
        end
    end
    assign t0_word_ready = (t0_bits >= 8'd64);

    // 4. s_packer (3-bit -> 64-bit) lưu sẵn s1 || s2 vào FIFO nhỏ 96 words
    reg [127:0] s_shift;
    reg [7:0]   s_bits;
    reg [63:0]  s_fifo [0:127];
    reg [6:0]   s_wptr, s_rptr;
    wire        s_push_word = (s_bits >= 8'd64);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            s_shift <= 128'd0;
            s_bits  <= 8'd0;
            s_wptr  <= 7'd0;
            s_rptr  <= 7'd0;
        end else begin
            case ({s_orig_valid, s_push_word})
                2'b10: begin
                    s_shift <= s_shift | ({125'd0, s_orig_3bit} << s_bits);
                    s_bits  <= s_bits + 8'd3;
                end
                2'b01: begin
                    s_fifo[s_wptr] <= s_shift[63:0];
                    s_wptr         <= s_wptr + 7'd1;
                    s_shift        <= s_shift >> 64;
                    s_bits         <= s_bits - 8'd64;
                end
                2'b11: begin
                    s_fifo[s_wptr] <= s_shift[63:0];
                    s_wptr         <= s_wptr + 7'd1;
                    s_shift        <= (s_shift >> 64) | ({125'd0, s_orig_3bit} << (s_bits - 8'd64));
                    s_bits         <= s_bits - 8'd61;
                end
                default: ;
            endcase
            if (s_pop)
                s_rptr <= s_rptr + 7'd1;
        end
    end
    assign s_word_ready = (s_wptr != s_rptr);

    // 5. MUX đầu ra pk, u_keccak_256 và sk
    wire [63:0] rho_word = reg_rho[rho_word_idx*64 +: 64];
    wire [63:0] k_word   = reg_K[rho_word_idx*64 +: 64];

    assign pk_wr_data          = pk_src_is_rho ? rho_word : t1_shift[63:0];
    assign pack_shk256_in_data = pk_wr_data;
    assign pack_shk256_in_keep = 8'hFF; // 1312 bytes chia hết hoàn hảo cho 8

    assign sk_wr_data = sk_is_tr             ? pack_shk256_out_data :
                        (sk_src_sel == 2'd0) ? rho_word             :
                        (sk_src_sel == 2'd1) ? k_word               :
                        (sk_src_sel == 2'd2) ? s_fifo[s_rptr]       : t0_shift[63:0];
endmodule
