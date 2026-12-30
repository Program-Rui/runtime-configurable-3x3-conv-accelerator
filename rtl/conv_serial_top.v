`timescale 1ns/1ps
// Pre-APR top for the 8x8, 12-SRAM conv_top. Single clock, MSB first.
// Each direction transfers one bit per positive edge with valid && ready.
// RX: {1,H[5:0],W[5:0],Cin[4:0],Cout[5:0]} starts a layer.
//     {00,input_addr[13:0],input_byte[7:0]} or {01,weight_addr[13:0],weight_byte[7:0]}.
// TX: {last,y[4:0],x[4:0],channel[4:0],signed_sum[31:0]}.
module conv_serial_top (
    input  wire clk, reset_n,
    input  wire rx_valid, rx_data,
    output wire rx_ready,
    input  wire tx_ready,
    output wire tx_valid, tx_data,
    output wire busy, done, cfg_error
);
    // SIPO. Hold the completed word for one command cycle. In particular
    // the last serial bit is registered before it can drive a macro input.
    reg [23:0] rx_shift;
    reg [4:0] rx_count;
    reg pending, address_error;
    wire write_input  = pending && rx_shift[23:22] == 2'b00;
    wire write_weight = pending && rx_shift[23:22] == 2'b01;
    wire bad_weight   = rx_shift[21:8] >= 14'd4608;
    wire core_error;
    assign rx_ready = reset_n && !busy && !pending;
    assign cfg_error = address_error || core_error;

    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            rx_shift <= 0;
            rx_count <= 0;
            pending <= 0;
            address_error <= 0;
        end else begin
            pending <= 0;
            address_error <= write_weight && bad_weight;
            if (rx_valid && rx_ready) begin
                rx_shift <= {rx_shift[22:0],rx_data};
                if (rx_count == 5'd23) begin
                    rx_count <= 0;
                    pending <= 1;
                end else
                    rx_count <= rx_count + 1'b1;
            end
        end
    end

    // PISO. A parallel result is only acknowledged on its final serial
    // transfer. The collector holds the source stable for this entire time.
    wire result_valid, result_last;
    wire signed [31:0] result_data;
    wire [4:0] result_y, result_x, result_channel;
    reg [47:0] tx_shift;
    reg [5:0] bits_left;
    assign tx_valid = (bits_left != 0);
    assign tx_data = tx_shift[47];
    wire result_ready = (bits_left == 6'd1) && tx_ready;
    always @(posedge clk or negedge reset_n) begin
        if (!reset_n) begin
            bits_left <= 0;
            tx_shift <= 0;
        end else if (!tx_valid) begin
            if (result_valid) begin
                bits_left <= 6'd48;
                tx_shift <= {result_last,result_y,result_x,result_channel,result_data};
            end
        end else if (tx_ready) begin
            bits_left <= bits_left - 1'b1;
            tx_shift <= {tx_shift[46:0],1'b0};
        end
    end

    conv_top u_core (
        .clk(clk), .reset_n(reset_n), .start(pending && rx_shift[23]),
        .cfg_height(rx_shift[22:17]), .cfg_width(rx_shift[16:11]),
        .cfg_cin(rx_shift[10:6]), .cfg_cout(rx_shift[5:0]),
        .input_wr_en(write_input), .input_wr_addr(rx_shift[21:8]),
        .input_wr_data(rx_shift[7:0]),
        .weight_wr_en(write_weight && !bad_weight), .weight_wr_addr(rx_shift[20:8]),
        .weight_wr_data(rx_shift[7:0]),
        .result_ready(result_ready), .result_valid(result_valid),
        .result_data(result_data), .result_y(result_y), .result_x(result_x),
        .result_channel(result_channel), .result_last(result_last),
        .busy(busy), .done(done), .cfg_error(core_error)
    );
endmodule
