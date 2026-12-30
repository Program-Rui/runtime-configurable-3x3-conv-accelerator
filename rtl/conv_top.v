`timescale 1ns/1ps

// Capacity is fixed at elaboration. Each accepted start defines one dense
// HWC input and one KH-KW-CIN-COUT weight tensor within those capacities.
module conv_top #(
    parameter MAX_H = 32, MAX_W = 32, MAX_CIN = 16, MAX_COUT = 32,
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8,
    parameter DATA_WIDTH = 8, ACC_WIDTH = 32,
    parameter INPUT_AW = bit_width(MAX_H * MAX_W * MAX_CIN),
    parameter WEIGHT_AW = bit_width(9 * MAX_CIN * MAX_COUT),
    parameter H_BITS = bit_width(MAX_H + 1), W_BITS = bit_width(MAX_W + 1),
    parameter CI_BITS = bit_width(MAX_CIN + 1), CO_BITS = bit_width(MAX_COUT + 1),
    parameter Y_BITS = bit_width(MAX_H - 2), X_BITS = bit_width(MAX_W - 2),
    parameter OC_BITS = bit_width(MAX_COUT)
) (
    input clk, reset_n, start,
    input [H_BITS-1:0] cfg_height,
    input [W_BITS-1:0] cfg_width,
    input [CI_BITS-1:0] cfg_cin,
    input [CO_BITS-1:0] cfg_cout,
    input input_wr_en,
    input [INPUT_AW-1:0] input_wr_addr,
    input signed [DATA_WIDTH-1:0] input_wr_data,
    input weight_wr_en,
    input [WEIGHT_AW-1:0] weight_wr_addr,
    input signed [DATA_WIDTH-1:0] weight_wr_data,
    input result_ready,
    output busy, done, cfg_error, result_valid,
    output signed [ACC_WIDTH-1:0] result_data,
    output [Y_BITS-1:0] result_y,
    output [X_BITS-1:0] result_x,
    output [OC_BITS-1:0] result_channel,
    output result_last
);
    // Number of bits for 0..count-1. Counts including the maximum need +1.
    function integer bit_width;
        input integer count;
        integer remaining;
        begin
            bit_width = 1;
            for (remaining = count-1; remaining > 1; remaining = remaining >> 1)
                bit_width = bit_width + 1;
        end
    endfunction

    localparam MAX_REDUCE_LEN = 9 * MAX_CIN;
    localparam MAX_POSITIONS = (MAX_H - 2) * (MAX_W - 2);
    localparam INDEX_WIDTH = bit_width(MAX_REDUCE_LEN + 1);
    localparam CYCLE_WIDTH = bit_width(MAX_REDUCE_LEN + ARRAY_ROWS + ARRAY_COLS - 2);
    localparam POS_BITS = bit_width(MAX_POSITIONS + 1);
    localparam SPATIAL_TW = bit_width((MAX_POSITIONS + ARRAY_ROWS - 1) / ARRAY_ROWS + 1);
    localparam CHANNEL_TW = bit_width((MAX_COUT + ARRAY_COLS - 1) / ARRAY_COLS + 1);

    wire load_enable, accept, pe_clear, pe_enable, collect, tile_done, last_tile;
    wire [H_BITS-1:0] height, hout;
    wire [W_BITS-1:0] width, wout;
    wire [CI_BITS-1:0] cin;
    wire [CO_BITS-1:0] cout;
    wire [INDEX_WIDTH-1:0] reduce_len;
    wire [CYCLE_WIDTH-1:0] cycle_index;
    wire [POS_BITS-1:0] positions;
    wire [SPATIAL_TW-1:0] spatial_tiles, spatial_tile_index;
    wire [CHANNEL_TW-1:0] channel_tiles, channel_tile_index;
    wire [ARRAY_ROWS*Y_BITS-1:0] row_y;
    wire [ARRAY_ROWS*X_BITS-1:0] row_x;
    wire [ARRAY_COLS*OC_BITS-1:0] col_channel;
    wire [ARRAY_ROWS-1:0] row_valid;
    wire [ARRAY_COLS-1:0] col_valid;
    wire [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] sums;

    configuration_regs #(
        .MAX_H(MAX_H), .MAX_W(MAX_W), .MAX_CIN(MAX_CIN), .MAX_COUT(MAX_COUT),
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS),
        .H_BITS(H_BITS), .W_BITS(W_BITS), .CI_BITS(CI_BITS), .CO_BITS(CO_BITS),
        .INDEX_WIDTH(INDEX_WIDTH), .POS_BITS(POS_BITS),
        .SPATIAL_TW(SPATIAL_TW), .CHANNEL_TW(CHANNEL_TW)
    ) u_config (
        .clk(clk), .reset_n(reset_n), .request(start && load_enable),
        .cfg_height(cfg_height), .cfg_width(cfg_width), .cfg_cin(cfg_cin), .cfg_cout(cfg_cout),
        .accept(accept), .cfg_error(cfg_error),
        .height(height), .width(width), .cin(cin), .cout(cout),
        .hout(hout), .wout(wout), .reduce_len(reduce_len), .positions(positions),
        .spatial_tiles(spatial_tiles), .channel_tiles(channel_tiles)
    );

    controller #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS),
        .INDEX_WIDTH(INDEX_WIDTH), .CYCLE_WIDTH(CYCLE_WIDTH)
    ) u_controller (
        .clk(clk), .reset_n(reset_n), .accept(accept), .reduce_len(reduce_len),
        .tile_done(tile_done), .last_tile(last_tile),
        .busy(busy), .done(done), .load_enable(load_enable),
        .pe_clear(pe_clear), .pe_enable(pe_enable), .cycle_index(cycle_index), .collect(collect)
    );

    tile_scheduler #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS),
        .W_BITS(W_BITS), .CO_BITS(CO_BITS), .POS_BITS(POS_BITS),
        .Y_BITS(Y_BITS), .X_BITS(X_BITS), .OC_BITS(OC_BITS),
        .SPATIAL_TW(SPATIAL_TW), .CHANNEL_TW(CHANNEL_TW)
    ) u_scheduler (
        .clk(clk), .reset_n(reset_n), .accept(accept), .tile_done(tile_done),
        .wout(wout), .cout(cout), .positions(positions),
        .spatial_tiles(spatial_tiles), .channel_tiles(channel_tiles),
        .spatial_tile_index(spatial_tile_index), .channel_tile_index(channel_tile_index),
        .row_y(row_y), .row_x(row_x), .row_valid(row_valid),
        .col_channel(col_channel), .col_valid(col_valid), .last_tile(last_tile)
    );

    datapath #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH),
        .INPUT_DEPTH(MAX_H*MAX_W*MAX_CIN), .WEIGHT_DEPTH(MAX_REDUCE_LEN*MAX_COUT),
        .INPUT_AW(INPUT_AW), .WEIGHT_AW(WEIGHT_AW),
        .W_BITS(W_BITS), .CI_BITS(CI_BITS), .CO_BITS(CO_BITS),
        .Y_BITS(Y_BITS), .X_BITS(X_BITS), .OC_BITS(OC_BITS),
        .CYCLE_WIDTH(CYCLE_WIDTH), .INDEX_WIDTH(INDEX_WIDTH)
    ) u_datapath (
        .clk(clk), .reset_n(reset_n), .load_enable(load_enable),
        .input_wr_en(input_wr_en), .input_wr_addr(input_wr_addr), .input_wr_data(input_wr_data),
        .weight_wr_en(weight_wr_en), .weight_wr_addr(weight_wr_addr), .weight_wr_data(weight_wr_data),
        .pe_clear(pe_clear), .pe_enable(pe_enable), .cycle_index(cycle_index),
        .reduce_len(reduce_len), .width(width), .cin(cin), .cout(cout),
        .row_y(row_y), .row_x(row_x), .row_valid(row_valid),
        .col_channel(col_channel), .col_valid(col_valid), .sums(sums)
    );

    output_collector #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS), .ACC_WIDTH(ACC_WIDTH),
        .ROW_BITS(bit_width(ARRAY_ROWS)), .COL_BITS(bit_width(ARRAY_COLS)),
        .Y_BITS(Y_BITS), .X_BITS(X_BITS), .OC_BITS(OC_BITS)
    ) u_collector (
        .clk(clk), .reset_n(reset_n), .collect(collect), .last_tile(last_tile), .sums(sums),
        .row_y(row_y), .row_x(row_x), .row_valid(row_valid),
        .col_channel(col_channel), .col_valid(col_valid),
        .result_ready(result_ready), .result_valid(result_valid), .result_data(result_data),
        .result_y(result_y), .result_x(result_x), .result_channel(result_channel),
        .result_last(result_last), .tile_done(tile_done)
    );
endmodule
