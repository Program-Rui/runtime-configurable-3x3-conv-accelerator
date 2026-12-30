`timescale 1ns/1ps
// Supplemental protocol checks using the minimum legal layer (one result).
module tb_serial_reset;
    reg clk=0, reset_n=0, rx_valid=0, rx_data=0, tx_ready=0;
    wire rx_ready, tx_valid, tx_data, busy, done, cfg_error;
    reg [7:0] pixels[0:8], weights[0:8];
    reg [31:0] golden[0:0];
    reg [47:0] expected;
    localparam [23:0] START={1'b1,6'd3,6'd3,5'd1,6'd1};
    integer i;
    conv_serial_top dut (.*);
    always #5 clk=~clk;
    always @(posedge clk) begin
        if (busy && rx_ready) $fatal(1,"command accepted during busy");
        if (cfg_error) $fatal(1,"unexpected error");
    end
    task send(input [23:0] word);
        integer j;
        for (j=23; j>=0; j=j-1) begin
            rx_valid=1;
            rx_data=word[j];
            @(posedge clk);
            if (rx_ready!==1) $fatal(1,"unexpected RX stall");
            @(negedge clk);
        end
        rx_valid=0;
        @(posedge clk);
        if (rx_ready!==0) $fatal(1,"missing pending cycle");
        @(negedge clk);
    endtask
    task check_bit(input integer j);
        @(posedge clk);
        if ({busy,tx_valid,tx_data,done} !== {2'b11,expected[j],1'b0})
            $fatal(1,"incorrect serial beat %d",j);
        @(negedge clk);
    endtask
    task await_piso;
        while (!tx_valid) begin
            if ({busy,done}!==2'b10) $fatal(1,"early completion");
            @(negedge clk);
        end
    endtask
    initial begin
        $readmemh("vectors/min/input.hex",pixels);
        $readmemh("vectors/min/weight.hex",weights);
        $readmemh("vectors/min/expected_output.hex",golden);
        expected={1'b1,15'b0,golden[0]};
        repeat (2) @(negedge clk);
        reset_n=1;
        for (i=0;i<9;i=i+1) begin
            send({2'b00,i[13:0],pixels[i]});
            send({2'b01,i[13:0],weights[i]});
        end
        send(START);
        // Exercise valid while blocked. Reset cancels this pending offer.
        rx_valid=1; rx_data=1;
        await_piso();
        tx_ready=1;
        for (i=47;i>=8;i=i-1) check_bit(i);
        tx_ready=0;
        repeat(5) check_bit(7);
        #2 reset_n=0; rx_valid=0;
        #1 if ({busy,done,tx_valid,rx_ready}!==0) $fatal(1,"async reset");
        repeat (2) @(negedge clk);
        // SRAM contents survive reset. No reloading between runs.
        reset_n=1;
        send(START);
        await_piso();
        tx_ready=1;
        for (i=47;i>=0;i=i-1) check_bit(i);
        if ({busy,done,rx_ready}!==3'b011) $fatal(1,"missing done");
        // Start the very next frame in the done cycle.
        send(START);
        await_piso();
        for (i=47;i>=0;i=i-1) check_bit(i);
        if ({busy,done,rx_ready}!==3'b011) $fatal(1,"second completion");
        @(negedge clk);
        if ({done,tx_valid}!==0) $fatal(1,"invalid ending");
        $display("PASS tb_serial_reset abort, retained SRAM, immediate restart");
        $finish;
    end
    initial #30000 $fatal(1,"timeout");
endmodule
