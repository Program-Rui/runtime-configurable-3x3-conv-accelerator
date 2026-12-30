`timescale 1ns/1ps

// Only a request while idle can change the layer geometry. All derived
// quantities are functions of the registered inputs, including the strides.
module configuration_regs #(
    parameter MAX_H = 32, MAX_W = 32, MAX_CIN = 16, MAX_COUT = 32,
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8,
    parameter H_BITS = 6, W_BITS = 6, CI_BITS = 5, CO_BITS = 6,
    parameter INDEX_WIDTH = 8, POS_BITS = 10,
    parameter SPATIAL_TW = 7, CHANNEL_TW = 3
) (
    input clk, reset_n, request,
    input [H_BITS-1:0] cfg_height,
    input [W_BITS-1:0] cfg_width,
    input [CI_BITS-1:0] cfg_cin,
    input [CO_BITS-1:0] cfg_cout,
    output accept,
    output reg cfg_error,
    output reg [H_BITS-1:0] height,
    output reg [W_BITS-1:0] width,
    output reg [CI_BITS-1:0] cin,
    output reg [CO_BITS-1:0] cout,
    output [H_BITS-1:0] hout,
    output [W_BITS-1:0] wout,
    output [INDEX_WIDTH-1:0] reduce_len,
    output [POS_BITS-1:0] positions,
    output [SPATIAL_TW-1:0] spatial_tiles,
    output [CHANNEL_TW-1:0] channel_tiles
);
    wire legal;
    assign legal = cfg_height >= 3 && cfg_height <= MAX_H &&
                   cfg_width  >= 3 && cfg_width  <= MAX_W &&
                   cfg_cin    >= 1 && cfg_cin    <= MAX_CIN &&
                   cfg_cout   >= 1 && cfg_cout   <= MAX_COUT;
    assign accept = request && legal;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            height <= 0;
            width <= 0;
            cin <= 0;
            cout <= 0;
            cfg_error <= 0;
        end else begin
            cfg_error <= request && !legal;
            if (accept) begin
                height <= cfg_height;
                width <= cfg_width;
                cin <= cfg_cin;
                cout <= cfg_cout;
            end
        end
    end

    assign hout = height >= 3 ? height - 2 : 0;
    assign wout = width  >= 3 ? width  - 2 : 0;
    assign reduce_len = 9 * cin;
    assign positions = hout * wout;
    assign spatial_tiles = (positions + ARRAY_ROWS - 1) / ARRAY_ROWS;
    assign channel_tiles = (cout + ARRAY_COLS - 1) / ARRAY_COLS;
endmodule
