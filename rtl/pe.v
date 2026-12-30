`timescale 1ns/1ps

// Output-stationary MAC with independent horizontal and vertical links.
module pe #(
    parameter DATA_WIDTH = 8,
    parameter ACC_WIDTH = 32
) (
    input clk,
    input reset_n,
    input clear,
    input enable,
    input signed [DATA_WIDTH-1:0] a_in,
    input signed [DATA_WIDTH-1:0] b_in,
    input a_valid_in,
    input b_valid_in,
    output reg signed [DATA_WIDTH-1:0] a_out,
    output reg signed [DATA_WIDTH-1:0] b_out,
    output reg a_valid_out,
    output reg b_valid_out,
    output reg signed [ACC_WIDTH-1:0] acc_out
);
    // Preserve the full product and sign-extend it before addition.
    wire signed [2*DATA_WIDTH-1:0] product;
    wire signed [ACC_WIDTH-1:0] addend;
    assign product = a_in * b_in;
    assign addend = product;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            a_out <= 0;
            b_out <= 0;
            a_valid_out <= 1'b0;
            b_valid_out <= 1'b0;
            acc_out <= 0;
        end else if (clear) begin
            a_out <= 0;
            b_out <= 0;
            a_valid_out <= 1'b0;
            b_valid_out <= 1'b0;
            acc_out <= 0;
        end else if (enable) begin
            // A bubble in one stream must not stall the other stream.
            a_valid_out <= a_valid_in;
            b_valid_out <= b_valid_in;
            a_out <= a_in;
            b_out <= b_in;
            if (a_valid_in && b_valid_in)
                acc_out <= acc_out + addend;
        end
    end
endmodule
