`timescale 1ns/1ps

// HWC windows, k = (kh*3 + kw)*cin + ic. The array never consumes an
// invalid lane, and its memory address stays at zero during bubbles.
module input_setup_engine #(
    parameter ARRAY_ROWS = 8, INDEX_WIDTH = 8, INPUT_AW = 14,
    parameter W_BITS = 6, CI_BITS = 5, Y_BITS = 5, X_BITS = 5
) (
    input [W_BITS-1:0] width,
    input [CI_BITS-1:0] cin,
    input [ARRAY_ROWS*Y_BITS-1:0] row_y,
    input [ARRAY_ROWS*X_BITS-1:0] row_x,
    input [ARRAY_ROWS-1:0] row_valid,
    input [ARRAY_ROWS*INDEX_WIDTH-1:0] indices,
    input [ARRAY_ROWS-1:0] valid_in,
    output [ARRAY_ROWS*INPUT_AW-1:0] rd_addr,
    output [ARRAY_ROWS-1:0] valid_out,
    output [INPUT_AW-1:0] burst_addr,
    output burst_en, grouped,
    output [2:0] first_lane,
    output [3:0] offset1,offset2
);
    // One unskewed request per cycle. A row of the filter walks 3*CIN
    // contiguous HWC bytes. No runtime divider is needed to find kh.
    wire [INDEX_WIDTH-1:0] t = indices[0+:INDEX_WIDTH];
    wire [INDEX_WIDTH-1:0] len = cin * 3;
    wire [1:0] kh = t < len ? 0 : (t < (len << 1) ? 1 : 2);
    wire [INDEX_WIDTH-1:0] phase = kh==0 ? t : (kh==1 ? t-len : t-(len<<1));
    wire [INDEX_WIDTH-1:0] block_start = (phase >> 3) << 3;
    assign grouped = cin < 3;
    wire [2:0] packet = phase[2:0];
    // Regular mode: one packet per row lane every 8 steps. Fold any
    // remainder (0..7) into the last full packet, making it 8..15 bytes.
    // Narrow mode: share a packet between up to three neighbouring lanes.
    assign first_lane = grouped ? packet*3 : packet;
    wire [5:0] y0 = row_y >> (first_lane*Y_BITS) & ((1<<Y_BITS)-1);
    wire [5:0] x0 = row_x >> (first_lane*X_BITS) & ((1<<X_BITS)-1);
    wire [5:0] y1 = row_y >> ((first_lane+1)*Y_BITS) & ((1<<Y_BITS)-1);
    wire [5:0] y2 = row_y >> ((first_lane+2)*Y_BITS) & ((1<<Y_BITS)-1);
    // At a wrap the HWC row has two more pixels than the output row.
    // For offsets 1 and 2, the maximum displacement is 6 pixels / 12 bytes.
    wire [3:0] dx1 = 1 + ((y1-y0)<<1);
    wire [3:0] dx2 = 2 + ((y2-y0)<<1);
    assign offset1 = cin==2 ? dx1<<1 : dx1;
    assign offset2 = cin==2 ? dx2<<1 : dx2;
    wire [INPUT_AW-1:0] pixel = (y0+kh)*width + x0;
    wire [INPUT_AW-1:0] base = pixel * cin + (grouped ? 0 : block_start);
    assign burst_en = valid_in[0] && row_valid[first_lane] &&
                      (grouped ? phase < 3 : block_start + 8 <= len);
    assign burst_addr = burst_en ? base : 0;

    // Per-lane tags for waveform/scoreboard comparison only. They are not
    // used to drive physical SRAM ports and are pruned by synthesis.
    // cin is zero after reset, until the first legal start.
    wire [CI_BITS-1:0] divisor;
    assign divisor = cin == 0 ? 1 : cin;
    genvar r;
    generate
        for (r = 0; r < ARRAY_ROWS; r = r+1) begin : gen_addr
            wire [INDEX_WIDTH-1:0] k;
            wire [3:0] tap;
            wire [31:0] iy, ix, addr;
            assign k = indices[r*INDEX_WIDTH +: INDEX_WIDTH];
            assign tap = k / divisor;
            assign iy = row_y[r*Y_BITS +: Y_BITS] + tap / 3;
            assign ix = row_x[r*X_BITS +: X_BITS] + tap % 3;
            assign addr = (iy * width + ix) * cin + k % divisor;
            assign valid_out[r] = valid_in[r] && row_valid[r];
            assign rd_addr[r*INPUT_AW +: INPUT_AW] = valid_out[r] ? addr : 0;
        end
    endgenerate
endmodule
