`timescale 1ns/1ps

// Row and column masks are contiguous low-bit prefixes. Keep the row origin
// across channel tiles. Carry x into y to avoid dividing by runtime WOUT.
module tile_scheduler #(
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8,
    parameter W_BITS = 6, CO_BITS = 6, POS_BITS = 10,
    parameter Y_BITS = 5, X_BITS = 5, OC_BITS = 5,
    parameter SPATIAL_TW = 7, CHANNEL_TW = 3
) (
    input clk, reset_n, accept, tile_done,
    input [W_BITS-1:0] wout,
    input [CO_BITS-1:0] cout,
    input [POS_BITS-1:0] positions,
    input [SPATIAL_TW-1:0] spatial_tiles,
    input [CHANNEL_TW-1:0] channel_tiles,
    output [ARRAY_ROWS*Y_BITS-1:0] row_y,
    output [ARRAY_ROWS*X_BITS-1:0] row_x,
    output [ARRAY_ROWS-1:0] row_valid,
    output [ARRAY_COLS*OC_BITS-1:0] col_channel,
    output [ARRAY_COLS-1:0] col_valid,
    output reg [SPATIAL_TW-1:0] spatial_tile_index,
    output reg [CHANNEL_TW-1:0] channel_tile_index,
    output last_tile
);
    wire last_channel;
    assign last_channel = channel_tile_index + 1 == channel_tiles;
    assign last_tile = last_channel && spatial_tile_index + 1 == spatial_tiles;

    reg [Y_BITS-1:0] base_y;
    reg [X_BITS-1:0] base_x;
    wire [Y_BITS-1:0] y [0:ARRAY_ROWS];
    wire [X_BITS-1:0] x [0:ARRAY_ROWS];
    assign y[0] = base_y;
    assign x[0] = base_x;

    genvar r, c;
    generate
        for (r = 0; r < ARRAY_ROWS; r = r+1) begin : gen_row
            wire wrap;
            assign wrap = x[r] + 1 == wout;
            assign x[r+1] = wrap ? 0 : x[r] + 1'b1;
            assign y[r+1] = y[r] + wrap;
            assign row_valid[r] = spatial_tile_index * ARRAY_ROWS + r < positions;
            assign row_y[r*Y_BITS +: Y_BITS] = row_valid[r] ? y[r] : 0;
            assign row_x[r*X_BITS +: X_BITS] = row_valid[r] ? x[r] : 0;
        end
        for (c = 0; c < ARRAY_COLS; c = c+1) begin : gen_col
            wire [31:0] oc;
            assign oc = channel_tile_index * ARRAY_COLS + c;
            assign col_valid[c] = oc < cout;
            assign col_channel[c*OC_BITS +: OC_BITS] = col_valid[c] ? oc : 0;
        end
    endgenerate

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            spatial_tile_index <= 0;
            channel_tile_index <= 0;
            base_y <= 0;
            base_x <= 0;
        end else if (accept) begin
            spatial_tile_index <= 0;
            channel_tile_index <= 0;
            base_y <= 0;
            base_x <= 0;
        end else if (tile_done && !last_tile) begin
            if (last_channel) begin
                channel_tile_index <= 0;
                spatial_tile_index <= spatial_tile_index + 1'b1;
                base_y <= y[ARRAY_ROWS];
                base_x <= x[ARRAY_ROWS];
            end else
                channel_tile_index <= channel_tile_index + 1'b1;
        end
    end
endmodule
