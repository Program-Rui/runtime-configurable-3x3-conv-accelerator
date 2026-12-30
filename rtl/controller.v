`timescale 1ns/1ps

// Each tile owns the array until its last valid sum has been accepted.
module controller #(
    parameter ARRAY_ROWS = 8, ARRAY_COLS = 8,
    parameter INDEX_WIDTH = 8, CYCLE_WIDTH = 8
) (
    input clk, reset_n, accept,
    input [INDEX_WIDTH-1:0] reduce_len,
    input tile_done, last_tile,
    output busy, load_enable,
    output reg done,
    output pe_clear, pe_enable, collect,
    output reg [CYCLE_WIDTH-1:0] cycle_index
);
    localparam [1:0] IDLE = 0, CLEAR = 1, COMPUTE = 2, COLLECT = 3;
    reg [1:0] state;

    assign busy = state != IDLE;
    assign load_enable = reset_n && state == IDLE;
    assign pe_clear = state == CLEAR;
    assign pe_enable = state == COMPUTE;
    assign collect = state == COLLECT;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            state <= IDLE;
            done <= 0;
            cycle_index <= 0;
        end else begin
            done <= 0;
            case (state)
                IDLE: if (accept) state <= CLEAR;
                CLEAR: begin
                    cycle_index <= 0;
                    state <= COMPUTE;
                end
                COMPUTE: begin
                    // At t = D-1 + (R-1) + (C-1) the far PE commits its last MAC.
                    if (cycle_index == reduce_len + ARRAY_ROWS + ARRAY_COLS - 3) begin
                        state <= COLLECT;
                        cycle_index <= 0;
                    end else
                        cycle_index <= cycle_index + 1'b1;
                end
                COLLECT: if (tile_done) begin
                    state <= last_tile ? IDLE : CLEAR;
                    done <= last_tile;
                end
                default: state <= IDLE;
            endcase
        end
    end
endmodule
