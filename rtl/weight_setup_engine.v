`timescale 1ns/1ps

// Dense KH-KW-CIN-COUT layout. One physical burst supplies all columns.
module weight_setup_engine #(
    parameter ARRAY_COLS = 8, INDEX_WIDTH = 8, WEIGHT_AW = 13,
    parameter CO_BITS = 6, OC_BITS = 5
) (
    input [CO_BITS-1:0] cout,
    input [ARRAY_COLS*OC_BITS-1:0] col_channel,
    input [ARRAY_COLS-1:0] col_valid,
    input [ARRAY_COLS*INDEX_WIDTH-1:0] indices,
    input [ARRAY_COLS-1:0] valid_in,
    output [ARRAY_COLS*WEIGHT_AW-1:0] rd_addr,
    output [ARRAY_COLS-1:0] valid_out,
    output [WEIGHT_AW-1:0] burst_addr,
    output burst_en
);
    // Lane zero supplies t before skew. The column delays are in weight_buffer.
    assign burst_en = valid_in[0];
    assign burst_addr = burst_en ?
        indices[0 +: INDEX_WIDTH] * cout + col_channel[0 +: OC_BITS] : 0;

    // Logical tags and validity at the array boundary still use k = t - c.
    genvar c;
    generate
        for (c = 0; c < ARRAY_COLS; c = c+1) begin : gen_addr
            wire [INDEX_WIDTH-1:0] k;
            wire [WEIGHT_AW-1:0] addr;
            assign k = indices[c*INDEX_WIDTH +: INDEX_WIDTH];
            assign addr = k * cout + col_channel[c*OC_BITS +: OC_BITS];
            assign valid_out[c] = valid_in[c] && col_valid[c];
            assign rd_addr[c*WEIGHT_AW +: WEIGHT_AW] = valid_out[c] ? addr : 0;
        end
    endgenerate
endmodule
