`timescale 1ns/1ps

// One reset and one DUT for the complete list of runtime layers.
module tb_conv_top #(
    parameter ARRAY_ROWS = 8,
    parameter ARRAY_COLS = 8
);
    reg clk, reset_n, start, input_wr_en, weight_wr_en, result_ready;
    reg [5:0] cfg_height, cfg_width, cfg_cout;
    reg [4:0] cfg_cin;
    reg [13:0] input_wr_addr;
    reg [12:0] weight_wr_addr;
    reg signed [7:0] input_wr_data, weight_wr_data;
    wire busy, done, cfg_error, result_valid, result_last;
    wire signed [31:0] result_data;
    wire [4:0] result_y, result_x, result_channel;

    conv_top #(.ARRAY_ROWS(ARRAY_ROWS), .ARRAY_COLS(ARRAY_COLS)) dut (
        .clk(clk), .reset_n(reset_n), .start(start),
        .cfg_height(cfg_height), .cfg_width(cfg_width),
        .cfg_cin(cfg_cin), .cfg_cout(cfg_cout),
        .input_wr_en(input_wr_en), .input_wr_addr(input_wr_addr), .input_wr_data(input_wr_data),
        .weight_wr_en(weight_wr_en), .weight_wr_addr(weight_wr_addr), .weight_wr_data(weight_wr_data),
        .busy(busy), .done(done), .cfg_error(cfg_error),
        .result_valid(result_valid), .result_ready(result_ready), .result_data(result_data),
        .result_y(result_y), .result_x(result_x), .result_channel(result_channel),
        .result_last(result_last)
    );

    reg signed [7:0] pixels [0:32*32*16-1];
    reg signed [7:0] weights [0:9*16*32-1];
    reg signed [31:0] expected [0:30*30*32-1];
    integer manifest, fields, layer, comparisons;
    integer height, width, cin, cout, positions, outputs;
    integer cycles, limit, received, stalls;
    reg [15:0] lfsr;

    initial clk = 0;
    always #5 clk = ~clk;

    // All tasks drive at falling edges and sample before the rising-edge updates.
    task idle_cycle;
        input want_done, want_error;
        begin
            @(posedge clk);
            if ({busy,done,cfg_error,result_valid,result_last,dut.pe_enable} !==
                {1'b0,want_done,want_error,3'b000}) begin
                $display("FAIL layer=%0d idle busy/done/error/valid/last/compute=%b expected done/error=%b",
                         layer,{busy,done,cfg_error,result_valid,result_last,dut.pe_enable},
                         {want_done,want_error});
                $finish;
            end
            @(negedge clk);
        end
    endtask

    task launch;
        input integer h, w, ci, co;
        begin
            cfg_height = h;
            cfg_width = w;
            cfg_cin = ci;
            cfg_cout = co;
            start = 1;
            idle_cycle(0,0);
            start = 0;
        end
    endtask

    task reject;
        input integer h, w, ci, co;
        begin
            launch(h,w,ci,co);
            idle_cycle(0,1);
            idle_cycle(0,0);
        end
    endtask

    task load_vectors;
        integer i, inputs, taps;
        reg [8*80-1:0] path;
        begin
            inputs = height*width*cin;
            taps = 9*cin*cout;
            // A short file must not inherit data from the preceding layer.
            for (i = 0; i < inputs; i = i+1) pixels[i] = 8'bx;
            for (i = 0; i < taps; i = i+1) weights[i] = 8'bx;
            for (i = 0; i < outputs; i = i+1) expected[i] = 32'bx;
            $sformat(path, "layer_%0d/input.hex", layer);
            $readmemh(path, pixels, 0, inputs-1);
            $sformat(path, "layer_%0d/weight.hex", layer);
            $readmemh(path, weights, 0, taps-1);
            $sformat(path, "layer_%0d/expected_output.hex", layer);
            $readmemh(path, expected, 0, outputs-1);
            for (i = 0; i < inputs || i < taps; i = i+1) begin
                input_wr_en = i < inputs;
                weight_wr_en = i < taps;
                if (input_wr_en) begin
                    input_wr_addr = i;
                    input_wr_data = pixels[i];
                end
                if (weight_wr_en) begin
                    weight_wr_addr = i;
                    weight_wr_data = weights[i];
                end
                if (^{input_wr_data,weight_wr_data} === 1'bx) begin
                    $display("FAIL layer=%0d missing operand at addr=%0d",layer,i);
                    $finish;
                end
                idle_cycle(0,0);
            end
            input_wr_en = 0;
            weight_wr_en = 0;
        end
    endtask

    // The expected coordinate advances only on transfer. Comparing every valid
    // beat to this same entry also checks all payload bits throughout a stall.
    task check_result;
        input integer p, oc;
        integer y, x, idx, held;
        reg last, accepted;
        begin
            y = p / (width-2);
            x = p % (width-2);
            idx = p*cout + oc;
            last = received == outputs-1;
            held = 0;
            accepted = 0;
            while (!accepted) begin
                // Perturb all four configuration ports, try writes in CLEAR,
                // and try a second start in COMPUTE and on a stalled last beat.
                start = cycles == 1 || (last && held == 1);
                cfg_height = start ? 3 : 0;
                cfg_width = start ? 3 : 0;
                cfg_cin = start ? 1 : 0;
                cfg_cout = start ? 1 : 0;
                input_wr_en = cycles == 0;
                weight_wr_en = cycles == 0;
                input_wr_addr = 0;
                weight_wr_addr = 0;
                input_wr_data = ~pixels[0];
                weight_wr_data = ~weights[0];
                // Layer zero runs at full rate. Later layers stall at both
                // ends for at least three clocks, with repeatable gaps inside.
                result_ready = layer == 0 ||
                    ((|lfsr[1:0]) && ((received != 0 && !last) || held >= 3));
                lfsr = {lfsr[14:0],lfsr[15]^lfsr[13]^lfsr[12]^lfsr[10]};
                @(posedge clk);
                cycles = cycles + 1;
                if (cycles > limit || {busy,done,cfg_error} !== 3'b100 ||
                    (result_valid !== 1'b1 && (result_valid !== 1'b0 || held != 0 || result_last !== 1'b0))) begin
                    $display("FAIL layer=%0d cycle=%0d limit=%0d received=%0d held=%0d busy/done/error/valid/last=%b",
                             layer,cycles,limit,received,held,{busy,done,cfg_error,result_valid,result_last});
                    $finish;
                end
                if (result_valid) begin
                    if (result_y !== y || result_x !== x || result_channel !== oc ||
                        result_data !== expected[idx] || ^expected[idx] === 1'bx || result_last !== last) begin
                        $display("FAIL layer=%0d beat=%0d expected (%0d,%0d,%0d)=%0d last=%b got (%0d,%0d,%0d)=%0d last=%b",
                                 layer,received,y,x,oc,expected[idx],last,
                                 result_y,result_x,result_channel,result_data,result_last);
                        $finish;
                    end
                    if (result_ready) begin
                        accepted = 1;
                        received = received + 1;
                    end else begin
                        held = held + 1;
                        stalls = stalls + 1;
                    end
                end
                @(negedge clk);
            end
        end
    endtask

    task run_layer;
        integer base_p, base_oc, p, oc, tiles;
        begin
            if (height < 3 || height > 32 || width < 3 || width > 32 ||
                cin < 1 || cin > 16 || cout < 1 || cout > 32) begin
                $display("FAIL invalid layers.txt entry %0d",layer);
                $finish;
            end
            positions = (height-2)*(width-2);
            outputs = positions*cout;
            tiles = ((positions+ARRAY_ROWS-1)/ARRAY_ROWS)*((cout+ARRAY_COLS-1)/ARRAY_COLS);
            limit = tiles*(9*cin+ARRAY_ROWS+ARRAY_COLS+ARRAY_ROWS*ARRAY_COLS+16) + 8*outputs + 64;
            cycles = 0;
            received = 0;
            stalls = 0;
            load_vectors;
            launch(height,width,cin,cout);
            for (base_p = 0; base_p < positions; base_p = base_p+ARRAY_ROWS)
                for (base_oc = 0; base_oc < cout; base_oc = base_oc+ARRAY_COLS)
                    for (p = base_p; p < base_p+ARRAY_ROWS && p < positions; p = p+1)
                        for (oc = base_oc; oc < base_oc+ARRAY_COLS && oc < cout; oc = oc+1)
                            check_result(p,oc);
            start = 0;
            result_ready = 0;
            idle_cycle(1,0);
            idle_cycle(0,0);
            if (received != outputs ||
                cycles != tiles*(9*cin+ARRAY_ROWS+ARRAY_COLS-1) + outputs + stalls) begin
                $display("FAIL layer=%0d outputs=%0d expected=%0d cycles=%0d stalls=%0d",
                         layer,received,outputs,cycles,stalls);
                $finish;
            end
            comparisons = comparisons + received;
            $display("LAYER %0d H=%0d W=%0d CIN=%0d COUT=%0d tiles=%0d outputs=%0d stalls=%0d busy_cycles=%0d",
                     layer,height,width,cin,cout,tiles,received,stalls,cycles);
        end
    endtask

    initial begin
        if ($test$plusargs("dump")) begin
            $dumpfile("wave.vcd");
            $dumpvars(0,tb_conv_top);
        end
        reset_n = 0;
        start = 0;
        input_wr_en = 0;
        weight_wr_en = 0;
        result_ready = 0;
        layer = 0;
        comparisons = 0;
        lfsr = 16'hace1;
        repeat (2) @(negedge clk);
        reset_n = 1;
        reject(2,8,4,8);
        reject(33,8,4,8);
        reject(8,2,4,8);
        reject(8,33,4,8);
        reject(8,8,0,8);
        reject(8,8,17,8);
        reject(8,8,4,0);
        reject(8,8,4,33);
        $display("REJECT invalid_configs=8");

        manifest = $fopen("layers.txt","r");
        if (manifest == 0) begin
            $display("FAIL cannot open layers.txt");
            $finish;
        end
        fields = $fscanf(manifest,"%d %d %d %d",height,width,cin,cout);
        while (fields == 4) begin
            run_layer;
            layer = layer + 1;
            fields = $fscanf(manifest,"%d %d %d %d",height,width,cin,cout);
        end
        if (layer == 0 || fields > 0 || !$feof(manifest)) begin
            $display("FAIL empty or malformed layers.txt at layer=%0d",layer);
            $finish;
        end
        $fclose(manifest);
        $display("PASS runs=%0d comparisons=%0d",layer,comparisons);
        $finish;
    end
endmodule
