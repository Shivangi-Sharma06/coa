// ============================================================================
// File: bht.v
// Project: Branch Prediction using 2-bit Counters, BTB, and RAS
// Description: Branch History Table (BHT) using 2-bit saturating counters.
//
// Counter States:
//   2'b00: Strongly Not Taken (SNT)
//   2'b01: Weakly Not Taken   (WNT) - Default initialization state
//   2'b10: Weakly Taken       (WT)
//   2'b11: Strongly Taken     (ST)
//
// Prediction:
//   MSB of counter determines prediction (1 = Taken, 0 = Not Taken).
// ============================================================================

`timescale 1ns / 1ps

module bht #(
    parameter ENTRIES = 16
)(
    input  wire        clk,
    input  wire        rst_n,

    // Lookup interface (Combinational)
    input  wire [31:0] pc,
    output wire        predict_taken,
    output wire [1:0]  counter_state,

    // Update interface (Synchronous on posedge clk)
    input  wire        update_en,
    input  wire [31:0] update_pc,
    input  wire        actual_taken
);

    // Number of index bits based on number of entries
    localparam INDEX_BITS = (ENTRIES > 1) ? $clog2(ENTRIES) : 1;

    // 2-bit saturating counter state definitions
    localparam [1:0] SNT = 2'b00; // Strongly Not Taken
    localparam [1:0] WNT = 2'b01; // Weakly Not Taken (Reset state)
    localparam [1:0] WT  = 2'b10; // Weakly Taken
    localparam [1:0] ST  = 2'b11; // Strongly Taken

    // Counter table memory
    reg [1:0] bht_mem [0:ENTRIES-1];

    // Branch PC index: 4-byte aligned instructions (pc[1:0] are 00)
    wire [INDEX_BITS-1:0] lookup_idx = pc[INDEX_BITS+1 : 2];
    wire [INDEX_BITS-1:0] update_idx = update_pc[INDEX_BITS+1 : 2];

    // Combinational lookup
    assign counter_state = bht_mem[lookup_idx];
    assign predict_taken = counter_state[1]; // MSB determines direction

    // Synchronous update & reset
    integer i;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            for (i = 0; i < ENTRIES; i = i + 1) begin
                bht_mem[i] <= WNT; // Initialize to Weakly Not Taken (01)
            end
        end else if (update_en) begin
            case (bht_mem[update_idx])
                SNT: bht_mem[update_idx] <= actual_taken ? WNT : SNT;
                WNT: bht_mem[update_idx] <= actual_taken ? WT  : SNT;
                WT:  bht_mem[update_idx] <= actual_taken ? ST  : WNT;
                ST:  bht_mem[update_idx] <= actual_taken ? ST  : WT;
                default: bht_mem[update_idx] <= WNT;
            endcase
        end
    end

endmodule
