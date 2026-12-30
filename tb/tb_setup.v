`timescale 1ns/1ps

// Check scheduling independently of operand values. tb_conv_top checks the sums.
module tb_setup;
    reg clk, reset_n, start;
    reg [5:0] h, w, co;
    reg [4:0] ci;
    wire busy, done, cfg_error, result_valid, result_last;
    wire [4:0] result_y, result_x, result_channel;
    wire signed [31:0] result_data;

    conv_top dut (
        .clk(clk), .reset_n(reset_n), .start(start),
        .cfg_height(h), .cfg_width(w), .cfg_cin(ci), .cfg_cout(co),
        .input_wr_en(1'b0), .input_wr_addr(14'd0), .input_wr_data(8'd0),
        .weight_wr_en(1'b0), .weight_wr_addr(13'd0), .weight_wr_data(8'd0),
        .result_ready(1'b1), .result_valid(result_valid), .result_last(result_last),
        .result_y(result_y), .result_x(result_x), .result_channel(result_channel),
        .result_data(result_data),
        .busy(busy), .done(done), .cfg_error(cfg_error)
    );
    initial clk = 0;
    always #5 clk = ~clk;

    integer positions, depth, spatial_tiles, channel_tiles, compute;
    integer s, c, t, tile_count, mac_count, total_tiles, total_macs;
    reg computing, collecting, last_tile;

    task fail;
        input [8*24-1:0] item;
        input integer index;
        begin
            $display("FAIL tb_setup %0s index=%0d H=%0d W=%0d CIN=%0d COUT=%0d tile=(%0d,%0d) t=%0d",
                     item,index,h,w,ci,co,s,c,t);
            $finish;
        end
    endtask

    task check_lane;
        input integer lane;
        integer p, oc, y, x, k, a, b;
        reg scheduled, row_ok, col_ok;
        begin
            p = s*8 + lane;
            oc = c*8 + lane;
            y = p / (w-2);
            x = p % (w-2);
            row_ok = p < positions;
            col_ok = oc < co;
            if (dut.row_valid[lane] !== row_ok || dut.col_valid[lane] !== col_ok ||
                dut.row_y[lane*5 +: 5] !== (row_ok ? y : 0) ||
                dut.row_x[lane*5 +: 5] !== (row_ok ? x : 0) ||
                dut.col_channel[lane*5 +: 5] !== (col_ok ? oc : 0))
                fail("tile mapping",lane);

            k = t - lane;
            scheduled = computing && k >= 0 && k < depth;
            if (dut.u_datapath.valid[lane] !== scheduled ||
                dut.u_datapath.indices[lane*8 +: 8] !== (scheduled ? k : 0))
                fail("skew",lane);
            a = scheduled && row_ok ? ((y+k/(3*ci))*w + x+(k/ci)%3)*ci + k%ci : 0;
            b = scheduled && col_ok ? k*co + oc : 0;
            if (dut.u_datapath.a_valid[lane] !== (scheduled && row_ok) ||
                dut.u_datapath.b_valid[lane] !== (scheduled && col_ok) ||
                dut.u_datapath.input_rd_addr[lane*14 +: 14] !== a ||
                dut.u_datapath.weight_rd_addr[lane*13 +: 13] !== b)
                fail("address or mask",lane);
        end
    endtask

    task check_array;
        integer r, j, k;
        reg av, bv, active;
        begin
            for (r = 0; r < 8; r = r+1)
                for (j = 0; j < 8; j = j+1) begin
                    k = t-r-j;
                    active = k >= 0 && k < depth;
                    av = dut.u_datapath.u_array.horizontal_valid[r][j];
                    bv = dut.u_datapath.u_array.vertical_valid[r][j];
                    if (av !== (active && s*8+r < positions) || bv !== (active && c*8+j < co))
                        fail("PE valid",r*8+j);
                    if (av && bv) mac_count = mac_count + 1;
                end
        end
    endtask

    task check_tile;
        integer rows, cols, lane, end_t, p, oc;
        begin
            rows = positions-s*8 < 8 ? positions-s*8 : 8;
            cols = co-c*8 < 8 ? co-c*8 : 8;
            last_tile = s == spatial_tiles-1 && c == channel_tiles-1;
            end_t = compute + rows*cols;
            // t=-1 clears, then compute includes the full 14-cycle array drain.
            for (t = -1; t < end_t; t = t+1) begin
                @(posedge clk);
                computing = t >= 0 && t < compute;
                collecting = t >= compute;
                if (dut.height !== h || dut.width !== w || dut.cin !== ci || dut.cout !== co ||
                    dut.hout !== h-2 || dut.wout !== w-2 || dut.reduce_len !== depth ||
                    dut.positions !== positions || dut.spatial_tiles !== spatial_tiles ||
                    dut.channel_tiles !== channel_tiles)
                    fail("configuration",0);
                if (dut.spatial_tile_index !== s || dut.channel_tile_index !== c ||
                    dut.last_tile !== last_tile)
                    fail("tile order",0);
                if ({busy,done,cfg_error} !== 3'b100 || dut.pe_clear !== (t == -1) ||
                    dut.pe_enable !== computing || (computing && dut.cycle_index !== t) ||
                    result_valid !== collecting || result_last !== (last_tile && t == end_t-1))
                    fail("control",0);
                if (dut.pe_clear) tile_count = tile_count + 1;
                if (collecting) begin
                    p = s*8 + (t-compute)/cols;
                    oc = c*8 + (t-compute)%cols;
                    if (result_y !== p/(w-2) || result_x !== p%(w-2) || result_channel !== oc)
                        fail("collector order",t-compute);
                end
                for (lane = 0; lane < 8; lane = lane+1) check_lane(lane);
                if (computing) check_array;
            end
        end
    endtask

    task run_layer;
        input integer height, width, cin, cout;
        begin
            h = height;
            w = width;
            ci = cin;
            co = cout;
            positions = (height-2)*(width-2);
            depth = 9*cin;
            spatial_tiles = (positions+7)/8;
            channel_tiles = (cout+7)/8;
            compute = depth+14;
            tile_count = 0;
            mac_count = 0;
            start = 1;
            @(negedge clk);
            start = 0;
            for (s = 0; s < spatial_tiles; s = s+1)
                for (c = 0; c < channel_tiles; c = c+1)
                    check_tile;
            @(posedge clk);
            if ({busy,done,cfg_error,result_valid,result_last,dut.pe_clear,dut.pe_enable} !== 7'b0100000 ||
                tile_count != spatial_tiles*channel_tiles || mac_count != positions*cout*depth)
                fail("completion",mac_count);
            total_tiles = total_tiles + tile_count;
            total_macs = total_macs + mac_count;
            @(negedge clk);
        end
    endtask

    initial begin
        reset_n = 0;
        start = 0;
        total_tiles = 0;
        total_macs = 0;
        repeat (2) @(negedge clk);
        reset_n = 1;
        run_layer(5,5,3,9);
        run_layer(3,32,16,11);
        run_layer(32,3,1,32);
        $display("PASS tb_setup tiles=%0d macs=%0d",total_tiles,total_macs);
        $finish;
    end
endmodule
