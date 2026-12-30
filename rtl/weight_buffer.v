`timescale 1ns/1ps

// Four single-port banks, four signed INT8 values in bits 31:0 of each word.
// Linear byte address = {word[8:0], bank[1:0], byte_offset[1:0]}.
module weight_buffer #(
    parameter DATA_WIDTH = 8,
    parameter DEPTH = 4608,
    parameter ADDR_WIDTH = 13,
    parameter LANES = 8
) (
    input clk, reset_n, we,
    input [ADDR_WIDTH-1:0] wr_addr,
    input signed [DATA_WIDTH-1:0] wr_data,
    input [ADDR_WIDTH-1:0] burst_addr,
    input burst_en,
    input [LANES-1:0] col_valid,
    output [LANES*DATA_WIDTH-1:0] rd_data
);
    wire [12:0] wa = wr_addr;
    wire [12:0] base = burst_addr;
    wire [31:0] mask = 32'hff << {wa[1:0],3'b000};
    wire [3:0] bank_wr_en = reset_n && we && wr_addr < DEPTH ?
                            4'b0001 << wa[3:2] : 4'b0000;

    // Up to eight bytes touch at most three consecutive words. Shift the
    // lane mask by the starting byte, then rotate the words onto the banks.
    wire [LANES-1:0] fetch;
    genvar c, j;
    generate
        for (c=0; c<LANES; c=c+1) begin : gen_fetch
            assign fetch[c] = reset_n && !we && burst_en && col_valid[c] &&
                              ({1'b0,base} + c < DEPTH);
        end
    endgenerate
    wire [10:0] byte_mask = {3'b0,fetch} << base[1:0];
    wire [2:0] words = {|byte_mask[10:8], |byte_mask[7:4], |byte_mask[3:0]};
    wire [6:0] rotated = {4'b0,words} << base[3:2];
    wire [3:0] bank_rd_en = rotated[3:0] | {1'b0,rotated[6:4]};
    wire [127:0] banks;
    generate
        for (j=0; j<4; j=j+1) begin : g_bank
            // A burst wrapping past bank 3 continues at the next word.
            wire [8:0] row = base[12:4] + (j < base[3:2]);
            sram_512x32 u_mem (
                .clk(clk), .enable(bank_wr_en[j] || bank_rd_en[j]),
                .write(bank_wr_en[j]), .addr(bank_wr_en[j] ? wa[12:4] : row),
                .wdata({4{wr_data}}), .wmask(mask),
                .rdata(banks[j*32 +: 32])
            );
        end
    endgenerate

    // The SRAM returns the sampled burst after the rising edge. Select bytes
    // with the corresponding offset and mask, even if the next request changes.
    reg [3:0] offset_q;
    reg [LANES-1:0] fetch_q;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            offset_q <= 0;
            fetch_q <= 0;
        end else begin
            offset_q <= base[3:0];
            fetch_q <= fetch;
        end
    end
    wire [255:0] ring = {banks,banks};
    wire [63:0] aligned = ring[{offset_q,3'b000} +: 64];
    generate
        for (c=0; c<LANES; c=c+1) begin : g_col
            wire [7:0] sample = fetch_q[c] ? aligned[c*8 +: 8] : 8'd0;
            if (c==0) begin : first
                assign rd_data[c*8 +: 8] = sample;
            end else begin : delayed
                // Shift bubbles as well, so the last seven columns drain.
                reg [c*8-1:0] pipe;
                always @(posedge clk or negedge reset_n)
                    if (!reset_n) pipe <= 0;
                    else pipe <= (pipe << 8) | sample;
                assign rd_data[c*8 +: 8] = pipe[(c-1)*8 +: 8];
            end
        end
    endgenerate
endmodule
