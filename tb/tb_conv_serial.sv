`timescale 1ns/1ps
module tb_conv_serial;
    reg clk=0, reset_n=0, rx_valid=0, rx_data=0, tx_ready=0;
    wire rx_ready, tx_valid, tx_data, busy, done, cfg_error;
    conv_serial_top dut (.*);
    always #5 clk = ~clk;

    reg [7:0] pixels [0:16383], weights [0:4607];
    reg [31:0] golden [0:28799];
    integer frames=0, total=0, beats, stalls, cycles;

    task fail(input [8*64-1:0] why);
        $fatal(1,"FAIL %s time=%0t frames=%0d outputs=%0d rx_ready/busy/tx_valid/done/error=%b",
               why,$time,frames,total,{rx_ready,busy,tx_valid,done,cfg_error});
    endtask

    // Drive at falling edges, sample at rising edges before state updates.
    task idle(input bit want_done, input bit want_error);
        @(posedge clk);
        if ({rx_ready,busy,tx_valid,done,cfg_error} !== {3'b100,want_done,want_error})
            fail("idle or completion");
        @(negedge clk);
    endtask

    task send_frame(input [23:0] word);
        integer i;
        for (i=23; i>=0; i=i-1) begin
            rx_data=word[i];
            rx_valid=0;
            if ((frames%37)==0 && (i==12 || i==0)) repeat (2) idle(0,0);
            rx_valid=1;
            idle(0,0);
        end
        rx_valid=0;
        @(posedge clk);
        if ({rx_ready,tx_valid,done,cfg_error} !== 4'b0000) fail("pending command");
        @(negedge clk);
        frames=frames+1;
    endtask

    task active_cycle(input bit valid, input bit value);
        @(posedge clk);
        if ({rx_ready,busy,tx_valid,done,cfg_error} !== {2'b01,valid,2'b00})
            fail("busy or serial timing");
        if (valid && tx_data !== value) begin
            $display("expected tx_data=%b got=%b ready=%b",value,tx_data,tx_ready);
            fail("serial payload");
        end
        cycles=cycles+1;
        @(negedge clk);
    endtask

    task receive_word(input [47:0] word);
        integer i;
        if (^word === 1'bx) fail("unknown reference");
        active_cycle(0,0); // load stationary sum
        for (i=47; i>=0; i=i-1) begin
            if ((beats%17==0 && (i==47 || i==19)) || (word[47] && i==0)) begin
                tx_ready=0;
                repeat (3) begin
                    active_cycle(1,word[i]);
                    stalls=stalls+1;
                end
            end
            tx_ready=1;
            active_cycle(1,word[i]);
        end
        beats=beats+1;
        total=total+1;
    endtask

    task layer(input [8*16-1:0] name, input integer h,w,ci,co);
        integer n, p0, c0, p, c, y, x, tiles;
        n=(h-2)*(w-2);
        $readmemh($sformatf("vectors/%0s/input.hex",name),pixels,0,h*w*ci-1);
        $readmemh($sformatf("vectors/%0s/weight.hex",name),weights,0,9*ci*co-1);
        $readmemh($sformatf("vectors/%0s/expected_output.hex",name),golden,0,n*co-1);
        for (p=0; p<h*w*ci; p=p+1) send_frame({2'b00,p[13:0],pixels[p]});
        for (c=0; c<9*ci*co; c=c+1) send_frame({2'b01,c[13:0],weights[c]});
        send_frame({1'b1,h[5:0],w[5:0],ci[4:0],co[5:0]});
        beats=0; stalls=0; cycles=0; tx_ready=1;
        for (p0=0; p0<n; p0=p0+8)
            for (c0=0; c0<co; c0=c0+8) begin
                repeat (9*ci+15) active_cycle(0,0); // CLEAR + COMPUTE
                for (p=p0; p<n && p<p0+8; p=p+1)
                    for (c=c0; c<co && c<c0+8; c=c+1) begin
                        y=p/(w-2); x=p%(w-2);
                        receive_word({beats==n*co-1,y[4:0],x[4:0],c[4:0],golden[p*co+c]});
                    end
            end
        idle(1,0);
        idle(0,0);
        tiles=((n+7)/8)*((co+7)/8);
        if (beats!=n*co || cycles!=tiles*(9*ci+15)+49*n*co+stalls) fail("count");
        $display("LAYER %0s outputs=%0d busy=%0d stalls=%0d",name,beats,cycles,stalls);
    endtask

    initial begin
        repeat (2) @(negedge clk);
        reset_n=1;
        rx_valid=1; rx_data=1;
        repeat (11) idle(0,0);
        reset_n=0; rx_valid=0; // discard a partial command
        repeat (2) @(negedge clk);
        reset_n=1;
        send_frame({1'b1,6'd2,6'd5,5'd3,6'd9});
        idle(0,1);
        send_frame({2'b01,14'd4608,8'haa});
        idle(0,1);
        send_frame({2'b01,14'd8192,8'h55});
        idle(0,1);
        layer("min",3,3,1,1);
        layer("A",5,5,4,8);
        layer("C",5,5,3,9);
        layer("full16",4,6,16,8);
        if ($test$plusargs("MAX")) layer("max",32,32,16,32);
        $display("PASS tb_conv_serial outputs=%0d frames=%0d",total,frames);
        $finish;
    end
endmodule
