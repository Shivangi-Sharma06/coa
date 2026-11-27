// ============================================================================
// File: ras.v
// Project: Branch Prediction using 2-bit Counters, BTB, and RAS
// Description: Return Address Stack (RAS) for predicting subroutine return
//              addresses. Supports PUSH, POP, empty/full detection, and safe
//              handling of overflow/underflow conditions.
// ============================================================================

`timescale 1ns / 1ps

module ras #(
    parameter DEPTH = 8
)(
    input  wire        clk,
    input  wire        rst_n,

    // Stack operations
    input  wire        push,
    input  wire [31:0] push_data,
    input  wire        pop,

    // Status and prediction output
    output wire [31:0] tos_pc,    // Top of stack predicted return PC
    output wire        empty,
    output wire        full
);

    localparam PTR_BITS = (DEPTH > 1) ? $clog2(DEPTH) : 1;

    // Stack memory
    reg [31:0] stack_mem [0:DEPTH-1];

    // Pointers and item counter
    reg [PTR_BITS-1:0] sp;       // Points to the next free slot
    reg [PTR_BITS:0]   count;    // Range 0 to DEPTH

    // Status flags
    assign empty = (count == 0);
    assign full  = (count == DEPTH);

    // Top-of-stack index (valid when not empty)
    wire [PTR_BITS-1:0] tos_idx = (sp == 0) ? (DEPTH - 1) : (sp - 1'b1);

    // Output top of stack address; fallback to 0 when empty
    assign tos_pc = empty ? 32'h00000000 : stack_mem[tos_idx];

    // Synchronous stack operations
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            sp    <= {PTR_BITS{1'b0}};
            count <= {(PTR_BITS+1){1'b0}};
            for (i = 0; i < DEPTH; i = i + 1) begin
                stack_mem[i] <= 32'h00000000;
            end
        end else begin
            case ({push, pop})
                2'b10: begin // PUSH only
                    if (!full) begin
                        stack_mem[sp] <= push_data;
                        sp    <= (sp == DEPTH - 1) ? {PTR_BITS{1'b0}} : (sp + 1'b1);
                        count <= count + 1'b1;
                    end
                    // If full, safely saturate: keep existing stack intact, avoid overflow
                end

                2'b01: begin // POP only
                    if (!empty) begin
                        sp    <= (sp == 0) ? (DEPTH - 1) : (sp - 1'b1);
                        count <= count - 1'b1;
                    end
                    // If empty, safely ignore: avoid underflow
                end

                2'b11: begin // Simultaneous PUSH and POP
                    if (!empty) begin
                        // Replace top-of-stack without altering pointer or count
                        stack_mem[tos_idx] <= push_data;
                    end else begin
                        // Push into empty stack
                        stack_mem[sp] <= push_data;
                        sp    <= (sp == DEPTH - 1) ? {PTR_BITS{1'b0}} : (sp + 1'b1);
                        count <= 1;
                    end
                end

                default: begin
                    // No operation
                end
            endcase
        end
    end

endmodule
