module poly_bram_dp #(
    parameter DATA_W = 24,
    parameter ADDR_W = 8
)(
    input  wire              clk,

    // Cổng A
    input  wire              we_a,
    input  wire [ADDR_W-1:0] addr_a,
    input  wire [DATA_W-1:0] din_a,
    output reg  [DATA_W-1:0] dout_a,

    // Cổng B
    input  wire              we_b,
    input  wire [ADDR_W-1:0] addr_b,
    input  wire [DATA_W-1:0] din_b,
    output reg  [DATA_W-1:0] dout_b
);

    (* ramstyle = "M9K" *) reg [DATA_W-1:0] mem [0:(1<<ADDR_W)-1];

    // Cổng A (read-during-write: old data)
    always @(posedge clk) begin
        if (we_a) begin
            mem[addr_a] <= din_a;
        end
        dout_a <= mem[addr_a];
    end

    // Cổng B (read-during-write: old data)
    always @(posedge clk) begin
        if (we_b) begin
            mem[addr_b] <= din_b;
        end
        dout_b <= mem[addr_b];
    end

endmodule
