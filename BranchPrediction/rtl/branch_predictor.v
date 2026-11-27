// ============================================================================
// File: branch_predictor.v
// Project: Branch Prediction using 2-bit Counters, BTB, and RAS
// Description: Top-level integrated branch predictor supporting 2-bit saturating
//              counter BHT, Branch Target Buffer (BTB), and Return Address
//              Stack (RAS).
//
// Configurations:
//   2'b00: CFG_STATIC_NT - Always Not-Taken baseline
//   2'b01: CFG_BHT_ONLY  - 2-bit BHT direction prediction only (no target buffer)
//   2'b10: CFG_BHT_BTB   - 2-bit BHT + BTB (returns use BTB)
//   2'b11: CFG_FULL      - 2-bit BHT + BTB + RAS (full integration)
//
// Instruction Types:
//   2'b00: BR_COND - Conditional branch
//   2'b01: BR_JUMP - Direct unconditional jump
//   2'b10: BR_CALL - Function call
//   2'b11: BR_RET  - Function return
// ============================================================================

`timescale 1ns / 1ps

module branch_predictor #(
    parameter BHT_ENTRIES = 16,
    parameter BTB_ENTRIES = 16,
    parameter RAS_DEPTH   = 8
)(
    input  wire        clk,
    input  wire        rst_n,

    // Configuration Mode
    input  wire [1:0]  cfg_mode,

    // Instruction / Fetch Interface (Combinational Lookup)
    input  wire [31:0] pc,
    input  wire [1:0]  inst_type,

    // Prediction Outputs
    output reg         pred_taken,
    output reg  [31:0] pred_next_pc,
    output reg         pred_hit,       // High if target was found in BTB/RAS
    output wire        btb_hit,        // Direct BTB hit indicator
    output wire        ras_hit,        // Direct RAS hit indicator (!empty on RET)
    output wire        ras_empty,
    output wire        ras_full,
    output wire [1:0]  bht_state,

    // Resolution / Update Interface (Synchronous on posedge clk)
    input  wire        update_en,
    input  wire [31:0] update_pc,
    input  wire [1:0]  update_inst_type,
    input  wire        actual_taken,
    input  wire [31:0] actual_target_pc
);

    // Instruction Type Encodings
    localparam [1:0] BR_COND = 2'b00;
    localparam [1:0] BR_JUMP = 2'b01;
    localparam [1:0] BR_CALL = 2'b10;
    localparam [1:0] BR_RET  = 2'b11;

    // Configuration Modes
    localparam [1:0] CFG_STATIC_NT = 2'b00;
    localparam [1:0] CFG_BHT_ONLY  = 2'b01;
    localparam [1:0] CFG_BHT_BTB   = 2'b10;
    localparam [1:0] CFG_FULL      = 2'b11;

    // Fallback sequential PC (PC + 4 for 32-bit instructions)
    wire [31:0] seq_pc = pc + 32'd4;

    // ========================================================================
    // Component 1: 2-bit Saturating Counter Predictor (BHT)
    // ========================================================================
    wire bht_predict_taken;
    wire bht_update_en = update_en && (update_inst_type == BR_COND) && (cfg_mode != CFG_STATIC_NT);

    bht #(
        .ENTRIES(BHT_ENTRIES)
    ) u_bht (
        .clk           (clk),
        .rst_n         (rst_n),
        .pc            (pc),
        .predict_taken (bht_predict_taken),
        .counter_state (bht_state),
        .update_en     (bht_update_en),
        .update_pc     (update_pc),
        .actual_taken  (actual_taken)
    );

    // ========================================================================
    // Component 2: Branch Target Buffer (BTB)
    // ========================================================================
    wire        raw_btb_hit;
    wire [31:0] btb_target;

    // BTB updates on taken branches when BTB is enabled.
    // In CFG_BHT_BTB mode, returns also update BTB. In CFG_FULL mode, returns use RAS.
    wire btb_update_en = update_en && actual_taken &&
        ((cfg_mode == CFG_BHT_BTB) || (cfg_mode == CFG_FULL && update_inst_type != BR_RET));

    btb #(
        .ENTRIES(BTB_ENTRIES)
    ) u_btb (
        .clk           (clk),
        .rst_n         (rst_n),
        .pc            (pc),
        .hit           (raw_btb_hit),
        .target_pc     (btb_target),
        .update_en     (btb_update_en),
        .update_pc     (update_pc),
        .update_target (actual_target_pc)
    );

    // ========================================================================
    // Component 3: Return Address Stack (RAS)
    // ========================================================================
    wire [31:0] ras_tos;
    wire        ras_push = update_en && (update_inst_type == BR_CALL) && (cfg_mode == CFG_FULL);
    wire [31:0] ras_push_data = update_pc + 32'd4; // Return address is call PC + 4
    wire        ras_pop  = update_en && (update_inst_type == BR_RET)  && (cfg_mode == CFG_FULL);

    ras #(
        .DEPTH(RAS_DEPTH)
    ) u_ras (
        .clk       (clk),
        .rst_n     (rst_n),
        .push      (ras_push),
        .push_data (ras_push_data),
        .pop       (ras_pop),
        .tos_pc    (ras_tos),
        .empty     (ras_empty),
        .full      (ras_full)
    );

    // Active status signals based on configuration mode
    assign btb_hit = ((cfg_mode == CFG_BHT_BTB) || (cfg_mode == CFG_FULL)) ? raw_btb_hit : 1'b0;
    assign ras_hit = (cfg_mode == CFG_FULL) && (inst_type == BR_RET) && !ras_empty;

    // ========================================================================
    // Prediction and Next-PC Selection Logic
    // ========================================================================
    always @(*) begin
        case (cfg_mode)
            // ----------------------------------------------------------------
            // Mode 0: Always-Not-Taken Static Baseline
            // ----------------------------------------------------------------
            CFG_STATIC_NT: begin
                pred_taken   = 1'b0;
                pred_next_pc = seq_pc;
                pred_hit     = 1'b0;
            end

            // ----------------------------------------------------------------
            // Mode 1: 2-bit BHT Only (No target buffer)
            // ----------------------------------------------------------------
            CFG_BHT_ONLY: begin
                case (inst_type)
                    BR_COND: begin
                        pred_taken   = bht_predict_taken;
                        pred_next_pc = seq_pc; // Without BTB, target is unknown
                        pred_hit     = 1'b0;
                    end
                    BR_JUMP, BR_CALL, BR_RET: begin
                        pred_taken   = 1'b1;
                        pred_next_pc = seq_pc; // Without BTB/RAS, target is unknown
                        pred_hit     = 1'b0;
                    end
                endcase
            end

            // ----------------------------------------------------------------
            // Mode 2: 2-bit BHT + BTB (Returns rely on BTB)
            // ----------------------------------------------------------------
            CFG_BHT_BTB: begin
                case (inst_type)
                    BR_COND: begin
                        pred_taken = bht_predict_taken;
                        if (pred_taken && raw_btb_hit) begin
                            pred_next_pc = btb_target;
                            pred_hit     = 1'b1;
                        end else begin
                            pred_next_pc = seq_pc;
                            pred_hit     = 1'b0;
                        end
                    end
                    BR_JUMP, BR_CALL, BR_RET: begin
                        pred_taken = 1'b1;
                        if (raw_btb_hit) begin
                            pred_next_pc = btb_target;
                            pred_hit     = 1'b1;
                        end else begin
                            pred_next_pc = seq_pc;
                            pred_hit     = 1'b0;
                        end
                    end
                endcase
            end

            // ----------------------------------------------------------------
            // Mode 3: 2-bit BHT + BTB + RAS (Complete Predictor)
            // ----------------------------------------------------------------
            CFG_FULL: begin
                case (inst_type)
                    BR_COND: begin
                        pred_taken = bht_predict_taken;
                        if (pred_taken && raw_btb_hit) begin
                            pred_next_pc = btb_target;
                            pred_hit     = 1'b1;
                        end else begin
                            pred_next_pc = seq_pc;
                            pred_hit     = 1'b0;
                        end
                    end
                    BR_JUMP, BR_CALL: begin
                        pred_taken = 1'b1;
                        if (raw_btb_hit) begin
                            pred_next_pc = btb_target;
                            pred_hit     = 1'b1;
                        end else begin
                            pred_next_pc = seq_pc;
                            pred_hit     = 1'b0;
                        end
                    end
                    BR_RET: begin
                        pred_taken = 1'b1;
                        if (!ras_empty) begin
                            pred_next_pc = ras_tos;
                            pred_hit     = 1'b1;
                        end else begin
                            pred_next_pc = seq_pc; // Fallback on empty RAS
                            pred_hit     = 1'b0;
                        end
                    end
                endcase
            end
        endcase
    end

endmodule
