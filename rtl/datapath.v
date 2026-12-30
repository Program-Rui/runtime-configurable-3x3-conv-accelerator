`timescale 1ns/1ps

// Prefetch t=0 in CLEAR, then t+1. Delay tags with synchronous SRAM data.
module datapath #(
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8,
    parameter DATA_WIDTH = 8, ACC_WIDTH = 32,
    parameter INPUT_DEPTH = 16384, WEIGHT_DEPTH = 4608,
    parameter INPUT_AW = 14, WEIGHT_AW = 13,
    parameter W_BITS = 6, CI_BITS = 5, CO_BITS = 6,
    parameter Y_BITS = 5, X_BITS = 5, OC_BITS = 5,
    parameter CYCLE_WIDTH = 8, INDEX_WIDTH = 8
) (
    input clk, reset_n, load_enable,
    input input_wr_en,
    input [INPUT_AW-1:0] input_wr_addr,
    input signed [DATA_WIDTH-1:0] input_wr_data,
    input weight_wr_en,
    input [WEIGHT_AW-1:0] weight_wr_addr,
    input signed [DATA_WIDTH-1:0] weight_wr_data,
    input pe_clear, pe_enable,
    input [CYCLE_WIDTH-1:0] cycle_index,
    input [INDEX_WIDTH-1:0] reduce_len,
    input [W_BITS-1:0] width,
    input [CI_BITS-1:0] cin,
    input [CO_BITS-1:0] cout,
    input [ARRAY_ROWS*Y_BITS-1:0] row_y,
    input [ARRAY_ROWS*X_BITS-1:0] row_x,
    input [ARRAY_ROWS-1:0] row_valid,
    input [ARRAY_COLS*OC_BITS-1:0] col_channel,
    input [ARRAY_COLS-1:0] col_valid,
    output [ARRAY_ROWS*ARRAY_COLS*ACC_WIDTH-1:0] sums
);
    localparam LANES = ARRAY_ROWS > ARRAY_COLS ? ARRAY_ROWS : ARRAY_COLS;
    wire [LANES*INDEX_WIDTH-1:0] req_indices;
    reg [LANES*INDEX_WIDTH-1:0] indices;
    wire [LANES-1:0] req_valid;
    reg [LANES-1:0] valid;
    wire [ARRAY_ROWS*INPUT_AW-1:0] req_input_rd_addr;
    reg [ARRAY_ROWS*INPUT_AW-1:0] input_rd_addr;
    wire [ARRAY_COLS*WEIGHT_AW-1:0] req_weight_rd_addr;
    reg [ARRAY_COLS*WEIGHT_AW-1:0] weight_rd_addr;
    wire [ARRAY_ROWS*DATA_WIDTH-1:0] a;
    wire [ARRAY_COLS*DATA_WIDTH-1:0] b;
    wire [ARRAY_ROWS-1:0] req_a_valid;
    reg [ARRAY_ROWS-1:0] a_valid;
    wire [ARRAY_COLS-1:0] req_b_valid;
    reg [ARRAY_COLS-1:0] b_valid;

    wire [INPUT_AW-1:0] input_burst_addr;
    wire [WEIGHT_AW-1:0] weight_burst_addr;
    wire input_burst_en, weight_burst_en, grouped;
    wire [2:0] first_lane;
    wire [3:0] offset1, offset2;
    wire [ARRAY_ROWS*DATA_WIDTH-1:0] raw_a;
    wire [ARRAY_COLS*DATA_WIDTH-1:0] raw_b;
    genvar ar,bc;
    generate
        for (ar=0;ar<ARRAY_ROWS;ar=ar+1) begin:g_a
            assign a[ar*DATA_WIDTH+:DATA_WIDTH] = a_valid[ar] ? raw_a[ar*DATA_WIDTH+:DATA_WIDTH] : 0;
        end
        for (bc=0;bc<ARRAY_COLS;bc=bc+1) begin:g_b
            assign b[bc*DATA_WIDTH+:DATA_WIDTH] = b_valid[bc] ? raw_b[bc*DATA_WIDTH+:DATA_WIDTH] : 0;
        end
    endgenerate

    wire issue = pe_clear || (pe_enable && cycle_index < reduce_len + LANES - 2);
    wire [CYCLE_WIDTH-1:0] issue_t = pe_clear ? 0 : cycle_index + 1'b1;

    always @(posedge clk or negedge reset_n)
        if (!reset_n)
            {indices, valid, input_rd_addr, weight_rd_addr, a_valid, b_valid} <= 0;
        else
            {indices, valid, input_rd_addr, weight_rd_addr, a_valid, b_valid} <=
                {req_indices, req_valid, req_input_rd_addr, req_weight_rd_addr, req_a_valid, req_b_valid};

    data_skew #(
        .LANES(LANES), .CYCLE_WIDTH(CYCLE_WIDTH), .INDEX_WIDTH(INDEX_WIDTH)
    ) u_skew (
        .pe_enable(issue), .cycle_index(issue_t), .reduce_len(reduce_len),
        .indices(req_indices), .valid(req_valid)
    );

    input_setup_engine #(
        .ARRAY_ROWS(ARRAY_ROWS), .INDEX_WIDTH(INDEX_WIDTH), .INPUT_AW(INPUT_AW),
        .W_BITS(W_BITS), .CI_BITS(CI_BITS), .Y_BITS(Y_BITS), .X_BITS(X_BITS)
    ) u_input_setup (
        .width(width), .cin(cin), .row_y(row_y), .row_x(row_x), .row_valid(row_valid),
        .indices(req_indices[ARRAY_ROWS*INDEX_WIDTH-1:0]), .valid_in(req_valid[ARRAY_ROWS-1:0]),
        .rd_addr(req_input_rd_addr), .valid_out(req_a_valid),
        .burst_addr(input_burst_addr), .burst_en(input_burst_en),
        .grouped(grouped), .first_lane(first_lane), .offset1(offset1), .offset2(offset2)
    );

    input_buffer #(
        .DATA_WIDTH(DATA_WIDTH), .DEPTH(INPUT_DEPTH), .ADDR_WIDTH(INPUT_AW), .LANES(ARRAY_ROWS)
    ) u_input (
        .clk(clk), .we(load_enable && input_wr_en),
        .wr_addr(input_wr_addr), .wr_data(input_wr_data),
        .reset_n(reset_n), .burst_addr(input_burst_addr), .burst_en(input_burst_en),
        .grouped(grouped), .first_lane(first_lane), .offset1(offset1), .offset2(offset2),
        .rd_data(raw_a)
    );

    weight_setup_engine #(
        .ARRAY_COLS(ARRAY_COLS), .INDEX_WIDTH(INDEX_WIDTH), .WEIGHT_AW(WEIGHT_AW),
        .CO_BITS(CO_BITS), .OC_BITS(OC_BITS)
    ) u_weight_setup (
        .cout(cout), .col_channel(col_channel), .col_valid(col_valid),
        .indices(req_indices[ARRAY_COLS*INDEX_WIDTH-1:0]), .valid_in(req_valid[ARRAY_COLS-1:0]),
        .rd_addr(req_weight_rd_addr), .valid_out(req_b_valid),
        .burst_addr(weight_burst_addr), .burst_en(weight_burst_en)
    );

    weight_buffer #(
        .DATA_WIDTH(DATA_WIDTH), .DEPTH(WEIGHT_DEPTH), .ADDR_WIDTH(WEIGHT_AW), .LANES(ARRAY_COLS)
    ) u_weight (
        .clk(clk), .we(load_enable && weight_wr_en),
        .wr_addr(weight_wr_addr), .wr_data(weight_wr_data),
        .reset_n(reset_n), .burst_addr(weight_burst_addr), .burst_en(weight_burst_en),
        .col_valid(col_valid), .rd_data(raw_b)
    );

    systolic_array #(
        .ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS),
        .DATA_WIDTH(DATA_WIDTH), .ACC_WIDTH(ACC_WIDTH)
    ) u_array (
        .clk(clk), .reset_n(reset_n), .clear(pe_clear), .enable(pe_enable),
        .a_in(a), .b_in(b), .a_valid_in(a_valid), .b_valid_in(b_valid), .acc_out(sums)
    );
endmodule
