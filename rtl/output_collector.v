`timescale 1ns/1ps

// The scheduler issues prefix masks. Scan only the valid rectangle of
// stationary sums, column first. A stall freezes both counters and the tile.
module output_collector #(
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8, ACC_WIDTH = 32,
    parameter Y_BITS = 5, X_BITS = 5, OC_BITS = 5,
    parameter ROW_BITS = 3, COL_BITS = 3
) (
    input clk, reset_n, collect, last_tile,
    input [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] sums,
    input [ARRAY_ROWS*Y_BITS-1:0] row_y,
    input [ARRAY_ROWS*X_BITS-1:0] row_x,
    input [ARRAY_ROWS-1:0] row_valid,
    input [ARRAY_COLS*OC_BITS-1:0] col_channel,
    input [ARRAY_COLS-1:0] col_valid,
    input result_ready,
    output result_valid,
    output signed [ACC_WIDTH-1:0] result_data,
    output [Y_BITS-1:0] result_y,
    output [X_BITS-1:0] result_x,
    output [OC_BITS-1:0] result_channel,
    output result_last, tile_done
);
    reg [ROW_BITS-1:0] row;
    reg [COL_BITS-1:0] col;
    // A sentinel bit gives the last physical lane a valid look-ahead index.
    wire [ARRAY_ROWS:0] rows;
    wire [ARRAY_COLS:0] cols;
    wire end_row, end_tile;
    assign rows = {1'b0, row_valid};
    assign cols = {1'b0, col_valid};
    assign end_row = !cols[col + 1];
    assign end_tile = end_row && !rows[row + 1];

    assign result_valid = collect && rows[row] && cols[col];
    assign result_y = row_y[row*Y_BITS +: Y_BITS];
    assign result_x = row_x[row*X_BITS +: X_BITS];
    assign result_channel = col_channel[col*OC_BITS +: OC_BITS];
    assign result_data = sums[(row*ARRAY_COLS + col)*ACC_WIDTH +: ACC_WIDTH];
    assign result_last = result_valid && last_tile && end_tile;
    assign tile_done = result_valid && result_ready && end_tile;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            row <= 0;
            col <= 0;
        end else if (result_valid && result_ready) begin
            if (end_row) begin
                col <= 0;
                row <= end_tile ? 0 : row + 1'b1;
            end else
                col <= col + 1'b1;
        end
    end
endmodule
