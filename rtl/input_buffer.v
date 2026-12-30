`timescale 1ns/1ps

// A single 16 KiB HWC image, striped across eight single-port SRAMs.
// Grouping, window alignment and serialization are independent of pe_enable:
// the caller issues the first request on CLEAR, one cycle before the first MAC.
module input_buffer #(
    parameter DATA_WIDTH=8, DEPTH=16384, ADDR_WIDTH=14, LANES=8
) (
    input clk, reset_n, we,
    input [ADDR_WIDTH-1:0] wr_addr,
    input signed [DATA_WIDTH-1:0] wr_data,
    input [ADDR_WIDTH-1:0] burst_addr,
    input burst_en, grouped,
    input [2:0] first_lane,
    input [3:0] offset1, offset2,
    output [LANES*DATA_WIDTH-1:0] rd_data
);
    wire [13:0] wa=wr_addr, ra=burst_addr;
    wire [31:0] write_mask = 32'hff << {wa[1:0],3'b000};
    wire [7:0] bank_wr_en = we && wa<DEPTH ? (8'b1 << wa[4:2]) : 0;
    wire [7:0] bank_rd_en;
    wire [255:0] words;
    genvar b,r;
    generate for (b=0;b<8;b=b+1) begin:g_bank
        // An 18-byte span starting at byte 3 needs at most six words.
        wire [2:0] dist_mod8 = b - ra[4:2];
        wire [8:0] word_idx = ra[13:5]+(b<ra[4:2]);
        assign bank_rd_en[b] = burst_en && !we && dist_mod8<6;
        sram_512x32 u_mem (
            .clk(clk), .enable(bank_wr_en[b] || bank_rd_en[b]),
            .write(bank_wr_en[b]), .addr(we ? wa[13:5] : word_idx),
            .wdata({4{wr_data}}), .wmask(write_mask),
            .rdata(words[32*b+:32])
        );
    end endgenerate

    reg [4:0] start_q;
    reg [3:0] off1_q,off2_q;
    reg [2:0] lane_q;
    reg grouped_q, packet_q;
    always @(posedge clk) begin
        start_q <= ra[4:0];
        off1_q <= offset1;
        off2_q <= offset2;
        lane_q <= first_lane;
        packet_q <= burst_en && !we;
        grouped_q <= grouped;
    end

    wire [143:0] window = {words,words} >> {start_q,3'b000};
    wire [47:0] neighbour1 = window >> {off1_q,3'b000};
    wire [47:0] neighbour2 = window >> {off2_q,3'b000};
    generate for (r=0;r<LANES;r=r+1) begin:g_stream
        localparam G = r/3;
        localparam DELAY = r-G;
        // Only the first 3*CIN bytes are used in grouped mode. The next
        // packet overwrites the unused tail; data outside valid are masked.
        wire [47:0] part = r%3==0 ? window[47:0] :
                           (r%3==1 ? neighbour1 : neighbour2);
        wire take = packet_q && (grouped_q ? lane_q==3*G : lane_q==r);
        wire [119:0] packet_data = grouped_q ? {72'b0,part} : window[119:0];
        reg [111:0] tail;
        wire [7:0] head = take ? packet_data[7:0] : tail[7:0];
        always @(posedge clk)
            tail <= take ? packet_data[119:8] : {8'b0,tail[111:8]};
        if (DELAY==0) begin:g_no_delay
            assign rd_data[r*8+:8] = head;
        end else begin:g_delay
            reg [8*DELAY-1:0] align_pipe;
            always @(posedge clk) align_pipe <= (align_pipe<<8) | head;
            assign rd_data[r*8+:8] = grouped_q ? align_pipe[8*DELAY-1-:8] : head;
        end
    end endgenerate
endmodule
