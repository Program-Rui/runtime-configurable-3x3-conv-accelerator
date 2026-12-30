`timescale 1ns/1ps

// Equal row and column numbers share k. The data then meet at PE(r,c)
// at cycle k+r+c, including the drain after the last boundary injection.
module data_skew #(
    parameter LANES = 8, CYCLE_WIDTH = 8, INDEX_WIDTH = 8
) (
    input pe_enable,
    input [CYCLE_WIDTH-1:0] cycle_index,
    input [INDEX_WIDTH-1:0] reduce_len,
    output [LANES*INDEX_WIDTH-1:0] indices,
    output [LANES-1:0] valid
);
    genvar lane;
    generate
        for (lane = 0; lane < LANES; lane = lane+1) begin : gen_skew
            assign valid[lane] = pe_enable && cycle_index >= lane &&
                                 cycle_index - lane < reduce_len;
            assign indices[lane*INDEX_WIDTH +: INDEX_WIDTH] =
                valid[lane] ? cycle_index - lane : 0;
        end
    endgenerate
endmodule
