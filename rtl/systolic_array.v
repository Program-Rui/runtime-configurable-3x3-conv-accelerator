`timescale 1ns/1ps

// Lane zero occupies the least significant bits. The caller skews both inputs.
module systolic_array #(
    parameter ARRAY_ROWS = 8,
    parameter ARRAY_COLS = 8,
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH = 32
) (
    input clk, reset_n, clear, enable,
    input [ARRAY_ROWS*DATA_WIDTH-1:0] a_in,
    input [ARRAY_COLS*DATA_WIDTH-1:0] b_in,
    input [ARRAY_ROWS-1:0] a_valid_in,
    input [ARRAY_COLS-1:0] b_valid_in,
    output [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] acc_out
);
    // Each link includes its own valid bit. Sums stay in row-major PE order.
    wire signed [DATA_WIDTH-1:0] horizontal [0:ARRAY_ROWS-1][0:ARRAY_COLS];
    wire signed [DATA_WIDTH-1:0] vertical [0:ARRAY_ROWS][0:ARRAY_COLS-1];
    wire horizontal_valid [0:ARRAY_ROWS-1][0:ARRAY_COLS];
    wire vertical_valid [0:ARRAY_ROWS][0:ARRAY_COLS-1];

    genvar i, j;
    generate
        for (i = 0; i < ARRAY_ROWS; i = i + 1) begin : gen_row
            assign horizontal[i][0] = a_in[i*DATA_WIDTH +: DATA_WIDTH];
            assign horizontal_valid[i][0] = a_valid_in[i];
            for (j = 0; j < ARRAY_COLS; j = j + 1) begin : gen_col
                if (i == 0) begin : gen_top
                    assign vertical[0][j] = b_in[j*DATA_WIDTH +: DATA_WIDTH];
                    assign vertical_valid[0][j] = b_valid_in[j];
                end
                pe #(DATA_WIDTH, ACC_WIDTH) u_pe (
                    .clk(clk), .reset_n(reset_n), .clear(clear), .enable(enable),
                    .a_in(horizontal[i][j]), .a_valid_in(horizontal_valid[i][j]),
                    .b_in(vertical[i][j]), .b_valid_in(vertical_valid[i][j]),
                    .a_out(horizontal[i][j+1]), .a_valid_out(horizontal_valid[i][j+1]),
                    .b_out(vertical[i+1][j]), .b_valid_out(vertical_valid[i+1][j]),
                    .acc_out(acc_out[(i*ARRAY_COLS+j)*ACC_WIDTH +: ACC_WIDTH])
                );
            end
        end
    endgenerate
endmodule
