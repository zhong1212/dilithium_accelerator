`include "../dilithium_params.vh"

module ntt_addr_gen (
    input  wire [1:0] alu_mode,  // 00: NTT, 01: MAC, 10: INTT
    input  wire [2:0] stage,     // 0..7
    input  wire [6:0] bfly_idx,  // 0..127
    input  wire [7:0] mac_idx,   // 0..255
    output wire [7:0] addr_a,
    output wire [7:0] addr_b,
    output wire [7:0] zeta_addr
);

    wire [7:0] half_len   = (alu_mode == `ALU_MODE_INTT) ? (8'd1 << stage) : (8'd128 >> stage);
    wire [7:0] mask       = half_len - 8'd1;
    wire [7:0] group_base = ({1'b0, bfly_idx} & ~mask) << 1;
    wire [7:0] offset     = {1'b0, bfly_idx} & mask;
    wire [7:0] ntt_idx_a  = group_base | offset;
    wire [7:0] ntt_idx_b  = ntt_idx_a + half_len;

    // NTT: k chạy 1..255 | INTT (Gentleman-Sande): k chạy ngược 255..1
    wire [8:0] zeta_ntt  = (9'd1 << stage) + ({2'd0, bfly_idx} >> (3'd7 - stage));
    wire [8:0] zeta_intt = (9'd256 >> stage) - 9'd1 - ({2'd0, bfly_idx} >> stage);

    assign addr_a    = (alu_mode == `ALU_MODE_MAC)  ? mac_idx        : ntt_idx_a;
    assign addr_b    = (alu_mode == `ALU_MODE_MAC)  ? mac_idx        : ntt_idx_b;
    assign zeta_addr = (alu_mode == `ALU_MODE_INTT) ? zeta_intt[7:0] : zeta_ntt[7:0];

endmodule
