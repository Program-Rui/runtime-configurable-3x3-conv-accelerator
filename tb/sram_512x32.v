`timescale 1ns/1ps

// Functional single-port SRAM. A set mask bit writes the corresponding bit.
// The read register holds during writes and idle cycles. Reset preserves memory.
module sram_512x32 (
    input clk, enable, write,
    input [8:0] addr,
    input [31:0] wdata, wmask,
    output reg [31:0] rdata
);
    reg [31:0] mem [0:511];
    always @(posedge clk) begin
        if (enable) begin
            if (^addr === 1'bx || write === 1'bx || (write && ^wmask === 1'bx))
                $fatal(1, "Unknown SRAM control at %m");
            if (write)
                mem[addr] <= (mem[addr] & ~wmask) | (wdata & wmask);
            else
                rdata <= mem[addr];
        end
    end
endmodule
