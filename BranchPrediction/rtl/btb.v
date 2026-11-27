// ============================================================================
// File: btb.v
// Project: Branch Prediction using 2-bit Counters, BTB, and RAS
// Description: Branch Target Buffer (BTB) storing valid bits, PC tags, and
//              branch target addresses. Handles collisions via tag comparison.
// ============================================================================

`timescale 1ns / 1ps

module btb #(
    parameter ENTRIES = 16
)(
    input  wire        clk,
    input  wire        rst_n,

    // Lookup interface (Combinational)
    input  wire [31:0] pc,
    output wire        hit,
    output wire [31:0] target_pc,

    // Update interface (Synchronous on posedge clk)
    input  wire        update_en,
    input  wire [31:0] update_pc,
    input  wire [31:0] update_target
);

    // Index bits and tag bits calculation
    localparam INDEX_BITS = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;
    localparam TAG_BITS   = 32 - INDEX_BITS - 2;

    // Storage arrays
    reg                  valid_mem  [0:ENTRIES-1];
    reg [TAG_BITS-1:0]   tag_mem    [0:ENTRIES-1];
    reg [31:0]           target_mem [0:ENTRIES-1];

    // Branch PC index and tag decoding
    wire [INDEX_BITS-1:0] lookup_idx = pc[INDEX_BITS+1 : 2];
    wire [TAG_BITS-1:0]   lookup_tag = pc[31 : INDEX_BITS+2];

    wire [INDEX_BITS-1:0] update_idx = update_pc[INDEX_BITS+1 : 2];
    wire [TAG_BITS-1:0]   update_tag = update_pc[31 : INDEX_BITS+2];

    // Combinational lookup with tag comparison
    assign hit = valid_mem[lookup_idx] && (tag_mem[lookup_idx] == lookup_tag);
    assign target_pc = hit ? target_mem[lookup_idx] : 32'h00000000;

    // Synchronous update & reset
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < ENTRIES; i = i + 1) begin
                valid_mem[i]  <= 1'b0;
                tag_mem[i]    <= {TAG_BITS{1'b0}};
                target_mem[i] <= 32'h00000000;
            end
        end else if (update_en) begin
            valid_mem[update_idx]  <= 1'b1;
            tag_mem[update_idx]    <= update_tag;
            target_mem[update_idx] <= update_target;
        end
    end

endmodule
