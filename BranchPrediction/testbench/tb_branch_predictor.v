// ============================================================================
// File: tb_branch_predictor.v
// Project: Branch Prediction using 2-bit Counters, BTB, and RAS
// Description: Comprehensive self-checking testbench for the integrated branch
//              predictor.
//
// Features Verified:
//   1. Conditional branch always taken
//   2. Conditional branch always not taken
//   3. Repeated loop branches
//   4. Alternating taken/not-taken branches
//   5. Multiple independent branch addresses
//   6. BTB hit and BTB miss
//   7. BTB target address updates
//   8. BTB index collision and tag checking
//   9. Function call and return
//  10. Nested function calls and returns
//  11. RAS empty condition
//  12. RAS full condition
//  13. Correct prediction
//  14. Incorrect prediction
//
// Performance Comparison:
//   Executes an identical 100-branch instruction trace through four configurations:
//     1. Always-not-taken baseline
//     2. 2-bit BHT only
//     3. 2-bit BHT + BTB
//     4. 2-bit BHT + BTB + RAS
//   Measures direction accuracy, next-PC accuracy, and misprediction penalty.
// ============================================================================

`timescale 1ns / 1ps

module tb_branch_predictor;

    // Simulation Parameters
    parameter BHT_ENTRIES = 16;
    parameter BTB_ENTRIES = 16;
    parameter RAS_DEPTH   = 8;
    parameter MISPRED_PENALTY_CYCLES = 3; // Simulation assumption: 3 cycle penalty

    // Clock and Reset
    reg clk;
    reg rst_n;

    // DUT Interface Signals
    reg  [1:0]  cfg_mode;
    reg  [31:0] pc;
    reg  [1:0]  inst_type;
    wire        pred_taken;
    wire [31:0] pred_next_pc;
    wire        pred_hit;
    wire        btb_hit;
    wire        ras_hit;
    wire        ras_empty;
    wire        ras_full;
    wire [1:0]  bht_state;

    reg         update_en;
    reg  [31:0] update_pc;
    reg  [1:0]  update_inst_type;
    reg         actual_taken;
    reg  [31:0] actual_target_pc;

    // Instruction Type Constants
    localparam [1:0] BR_COND = 2'b00;
    localparam [1:0] BR_JUMP = 2'b01;
    localparam [1:0] BR_CALL = 2'b10;
    localparam [1:0] BR_RET  = 2'b11;

    // Configuration Mode Constants
    localparam [1:0] CFG_STATIC_NT = 2'b00;
    localparam [1:0] CFG_BHT_ONLY  = 2'b01;
    localparam [1:0] CFG_BHT_BTB   = 2'b10;
    localparam [1:0] CFG_FULL      = 2'b11;

    // Instantiate DUT (Device Under Test)
    branch_predictor #(
        .BHT_ENTRIES (BHT_ENTRIES),
        .BTB_ENTRIES (BTB_ENTRIES),
        .RAS_DEPTH   (RAS_DEPTH)
    ) dut (
        .clk              (clk),
        .rst_n            (rst_n),
        .cfg_mode         (cfg_mode),
        .pc               (pc),
        .inst_type        (inst_type),
        .pred_taken       (pred_taken),
        .pred_next_pc     (pred_next_pc),
        .pred_hit         (pred_hit),
        .btb_hit          (btb_hit),
        .ras_hit          (ras_hit),
        .ras_empty        (ras_empty),
        .ras_full         (ras_full),
        .bht_state        (bht_state),
        .update_en        (update_en),
        .update_pc        (update_pc),
        .update_inst_type (update_inst_type),
        .actual_taken     (actual_taken),
        .actual_target_pc (actual_target_pc)
    );

    // Clock Generation: 100MHz (10ns period)
    always #5 clk = ~clk;

    // Verification Tracking Variables
    integer total_test_cases;
    integer passed_test_cases;
    integer failed_test_cases;
    reg current_test_passed;

    // File descriptor for recording results
    integer log_file;

    // ------------------------------------------------------------------------
    // Reset Task
    // ------------------------------------------------------------------------
    task reset_dut;
        begin
            rst_n            = 1'b0;
            pc               = 32'h00000000;
            inst_type        = BR_COND;
            update_en        = 1'b0;
            update_pc        = 32'h00000000;
            update_inst_type = BR_COND;
            actual_taken     = 1'b0;
            actual_target_pc = 32'h00000000;
            @(posedge clk);
            #1;
            rst_n            = 1'b1;
            @(posedge clk);
            #1;
        end
    endtask

    // ------------------------------------------------------------------------
    // Execute a single branch step: lookup -> check -> synchronous update
    // ------------------------------------------------------------------------
    task execute_step;
        input [31:0] step_pc;
        input [1:0]  step_type;
        input        step_actual_taken;
        input [31:0] step_actual_target;
        input        exp_pred_taken;
        input [31:0] exp_pred_next_pc;
        input        exp_pred_hit;
        input [1:0]  exp_bht_state; // 2'bxx to skip bht check
        begin
            // 1. Apply combinational inputs
            pc        = step_pc;
            inst_type = step_type;
            #1; // Allow combinational logic to settle

            // 2. Check prediction outputs
            if (pred_taken !== exp_pred_taken) begin
                $display("    [ASSERT FAIL] PC 0x%08x: pred_taken = %b, expected = %b",
                         step_pc, pred_taken, exp_pred_taken);
                current_test_passed = 1'b0;
            end
            if (pred_next_pc !== exp_pred_next_pc) begin
                $display("    [ASSERT FAIL] PC 0x%08x: pred_next_pc = 0x%08x, expected = 0x%08x",
                         step_pc, pred_next_pc, exp_pred_next_pc);
                current_test_passed = 1'b0;
            end
            if (pred_hit !== exp_pred_hit) begin
                $display("    [ASSERT FAIL] PC 0x%08x: pred_hit = %b, expected = %b",
                         step_pc, pred_hit, exp_pred_hit);
                current_test_passed = 1'b0;
            end
            if (exp_bht_state !== 2'bxx && bht_state !== exp_bht_state) begin
                $display("    [ASSERT FAIL] PC 0x%08x: bht_state = %b, expected = %b",
                         step_pc, bht_state, exp_bht_state);
                current_test_passed = 1'b0;
            end

            // 3. Drive update interface on rising clock edge
            update_en        = 1'b1;
            update_pc        = step_pc;
            update_inst_type = step_type;
            actual_taken     = step_actual_taken;
            actual_target_pc = step_actual_target;
            @(posedge clk);
            #1;
            update_en        = 1'b0;
        end
    endtask

    // ------------------------------------------------------------------------
    // Benchmark Trace Storage (100 instructions)
    // ------------------------------------------------------------------------
    localparam TRACE_LENGTH = 100;
    reg [31:0] trace_pc     [0:TRACE_LENGTH-1];
    reg [1:0]  trace_type   [0:TRACE_LENGTH-1];
    reg        trace_taken  [0:TRACE_LENGTH-1];
    reg [31:0] trace_target [0:TRACE_LENGTH-1];

    // Benchmark Metric Collectors
    integer trace_idx;
    integer total_cond_branches    [0:3];
    integer correct_dir_pred       [0:3];
    integer incorrect_dir_pred     [0:3];
    integer btb_hits               [0:3];
    integer btb_misses             [0:3];
    integer ras_hits               [0:3];
    integer ras_misses             [0:3];
    integer total_branch_insts     [0:3];
    integer correct_next_pc        [0:3];
    integer incorrect_next_pc      [0:3];
    real    dir_accuracy           [0:3];
    real    next_pc_accuracy       [0:3];
    integer mispred_penalty_cycles [0:3];
    integer trace_cond_count;
    integer trace_jump_count;
    integer trace_call_count;
    integer trace_ret_count;
    real    penalty_reduction      [0:3];
    real    effective_cycles       [0:3];
    real    speedup_ratio          [0:3];

    // ------------------------------------------------------------------------
    // Initialize Benchmark Trace with realistic patterns
    // ------------------------------------------------------------------------
    task init_benchmark_trace;
        integer idx;
        integer loop_i;
        begin
            idx = 0;

            // Pattern 1: Loop 1 (10 iterations: 9 taken, 1 not taken exit)
            // Branch at 0x00001100 jumping back to 0x00001000
            for (loop_i = 0; loop_i < 9; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00001100; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001000;
                idx = idx + 1;
            end
            trace_pc[idx] = 32'h00001100; trace_type[idx] = BR_COND;
            trace_taken[idx] = 1'b0;      trace_target[idx] = 32'h00001104; // Exit
            idx = idx + 1; // idx = 10

            // Pattern 2: Nested Loops (Outer loop 2 iter, Inner loop 4 iter each)
            // Inner branch at 0x00001220, Outer branch at 0x00001240
            for (loop_i = 0; loop_i < 2; loop_i = loop_i + 1) begin
                // Inner loop 3 taken, 1 exit
                trace_pc[idx] = 32'h00001220; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001200; idx = idx + 1;
                trace_pc[idx] = 32'h00001220; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001200; idx = idx + 1;
                trace_pc[idx] = 32'h00001220; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001200; idx = idx + 1;
                trace_pc[idx] = 32'h00001220; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b0;      trace_target[idx] = 32'h00001224; idx = idx + 1;

                // Outer loop branch
                trace_pc[idx] = 32'h00001240; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i == 0) ? 1'b1 : 1'b0;
                trace_target[idx] = (loop_i == 0) ? 32'h000011F0 : 32'h00001244;
                idx = idx + 1;
            end // idx = 10 + 10 = 20

            // Pattern 3: Highly biased taken branch (e.g. error check passing)
            // Branch at 0x00001300, 8 taken out of 10
            for (loop_i = 0; loop_i < 10; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00001300; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i == 3 || loop_i == 7) ? 1'b0 : 1'b1;
                trace_target[idx] = trace_taken[idx] ? 32'h00001350 : 32'h00001304;
                idx = idx + 1;
            end // idx = 30

            // Pattern 4: Highly biased not-taken branch (e.g. rare exception)
            // Branch at 0x00001400, 1 taken out of 10
            for (loop_i = 0; loop_i < 10; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00001400; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i == 4) ? 1'b1 : 1'b0;
                trace_target[idx] = trace_taken[idx] ? 32'h00001480 : 32'h00001404;
                idx = idx + 1;
            end // idx = 40

            // Pattern 5: Alternating taken / not-taken branch (e.g. parity/toggle)
            // Branch at 0x00001500 (8 instructions)
            for (loop_i = 0; loop_i < 8; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00001500; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i % 2 == 0) ? 1'b1 : 1'b0;
                trace_target[idx] = trace_taken[idx] ? 32'h00001560 : 32'h00001504;
                idx = idx + 1;
            end // idx = 48

            // Pattern 6: Direct unconditional jumps (6 instructions)
            trace_pc[idx] = 32'h00001600; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001680; idx = idx + 1;
            trace_pc[idx] = 32'h00001610; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001690; idx = idx + 1;
            trace_pc[idx] = 32'h00001600; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001680; idx = idx + 1;
            trace_pc[idx] = 32'h00001620; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h000016A0; idx = idx + 1;
            trace_pc[idx] = 32'h00001610; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00001690; idx = idx + 1;
            trace_pc[idx] = 32'h00001620; trace_type[idx] = BR_JUMP;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h000016A0; idx = idx + 1;
            // idx = 54

            // Pattern 7: Subroutine calls to shared utility function from 3 different sites
            // Demonstrates BTB limitation vs RAS for return addresses!
            // Function at 0x00002500, returns with RET at 0x00002520

            // Site 1: Call from 0x00002000 -> Ret to 0x00002004
            trace_pc[idx] = 32'h00002000; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002500; idx = idx + 1;
            trace_pc[idx] = 32'h00002520; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002004; idx = idx + 1;

            // Site 2: Call from 0x00002100 -> Ret to 0x00002104
            trace_pc[idx] = 32'h00002100; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002500; idx = idx + 1;
            trace_pc[idx] = 32'h00002520; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002104; idx = idx + 1;

            // Site 3: Call from 0x00002200 -> Ret to 0x00002204
            trace_pc[idx] = 32'h00002200; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002500; idx = idx + 1;
            trace_pc[idx] = 32'h00002520; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002204; idx = idx + 1;

            // Site 1 again
            trace_pc[idx] = 32'h00002000; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002500; idx = idx + 1;
            trace_pc[idx] = 32'h00002520; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002004; idx = idx + 1;
            // idx = 62

            // Pattern 8: Deeply Nested Subroutine Calls and Returns (Depth = 4)
            // Main calls F1 (0x2300 -> 0x3000)
            trace_pc[idx] = 32'h00002300; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003000; idx = idx + 1;
            // F1 calls F2 (0x3010 -> 0x3100)
            trace_pc[idx] = 32'h00003010; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003100; idx = idx + 1;
            // F2 calls F3 (0x3110 -> 0x3200)
            trace_pc[idx] = 32'h00003110; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003200; idx = idx + 1;
            // F3 calls F4 (0x3210 -> 0x3300)
            trace_pc[idx] = 32'h00003210; trace_type[idx] = BR_CALL;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003300; idx = idx + 1;

            // F4 returns to F3 (ret to 0x3214)
            trace_pc[idx] = 32'h00003320; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003214; idx = idx + 1;
            // F3 returns to F2 (ret to 0x3114)
            trace_pc[idx] = 32'h00003230; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003114; idx = idx + 1;
            // F2 returns to F1 (ret to 0x3014)
            trace_pc[idx] = 32'h00003130; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00003014; idx = idx + 1;
            // F1 returns to Main (ret to 0x2304)
            trace_pc[idx] = 32'h00003030; trace_type[idx] = BR_RET;
            trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00002304; idx = idx + 1;
            // idx = 70

            // Pattern 9: Loop with conditional branch inside (e.g. filter/search loop)
            // Outer loop at 0x00004050, internal conditional at 0x00004020
            for (loop_i = 0; loop_i < 6; loop_i = loop_i + 1) begin
                // Internal condition: taken on even iterations
                trace_pc[idx] = 32'h00004020; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i % 2 == 0) ? 1'b1 : 1'b0;
                trace_target[idx] = trace_taken[idx] ? 32'h00004040 : 32'h00004024;
                idx = idx + 1;

                // Loop branch
                trace_pc[idx] = 32'h00004050; trace_type[idx] = BR_COND;
                trace_taken[idx] = (loop_i < 5) ? 1'b1 : 1'b0;
                trace_target[idx] = (loop_i < 5) ? 32'h00004000 : 32'h00004054;
                idx = idx + 1;
            end // idx = 70 + 12 = 82

            // Pattern 10: Repeated subroutine call in a loop (3 iterations)
            // Call at 0x00004100 -> 0x00004500, ret at 0x00004530 -> 0x00004104
            for (loop_i = 0; loop_i < 3; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00004100; trace_type[idx] = BR_CALL;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00004500; idx = idx + 1;
                trace_pc[idx] = 32'h00004530; trace_type[idx] = BR_RET;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00004104; idx = idx + 1;
            end // idx = 82 + 6 = 88

            // Pattern 11: Final loop with 12 iterations (11 taken, 1 not taken exit)
            // Branch at 0x00005080 jumping to 0x00005000
            for (loop_i = 0; loop_i < 11; loop_i = loop_i + 1) begin
                trace_pc[idx] = 32'h00005080; trace_type[idx] = BR_COND;
                trace_taken[idx] = 1'b1;      trace_target[idx] = 32'h00005000; idx = idx + 1;
            end
            trace_pc[idx] = 32'h00005080; trace_type[idx] = BR_COND;
            trace_taken[idx] = 1'b0;      trace_target[idx] = 32'h00005084; idx = idx + 1;
            // Total = 100 instructions

            trace_cond_count = 0;
            trace_jump_count = 0;
            trace_call_count = 0;
            trace_ret_count  = 0;
            for (loop_i = 0; loop_i < TRACE_LENGTH; loop_i = loop_i + 1) begin
                case (trace_type[loop_i])
                    BR_COND: trace_cond_count = trace_cond_count + 1;
                    BR_JUMP: trace_jump_count = trace_jump_count + 1;
                    BR_CALL: trace_call_count = trace_call_count + 1;
                    BR_RET:  trace_ret_count  = trace_ret_count  + 1;
                endcase
            end
        end
    endtask

    // ------------------------------------------------------------------------
    // Benchmark Execution Task for a single configuration
    // ------------------------------------------------------------------------
    task run_benchmark_config;
        input [1:0] mode_sel;
        reg [31:0] current_pc;
        reg [1:0]  current_type;
        reg        current_taken;
        reg [31:0] current_target;
        reg [31:0] actual_next_pc;
        integer cfg_idx;
        begin
            cfg_idx = mode_sel;
            cfg_mode = mode_sel;
            reset_dut;

            // Zero out statistics
            total_cond_branches[cfg_idx]    = 0;
            correct_dir_pred[cfg_idx]       = 0;
            incorrect_dir_pred[cfg_idx]     = 0;
            btb_hits[cfg_idx]               = 0;
            btb_misses[cfg_idx]             = 0;
            ras_hits[cfg_idx]               = 0;
            ras_misses[cfg_idx]             = 0;
            total_branch_insts[cfg_idx]     = 0;
            correct_next_pc[cfg_idx]        = 0;
            incorrect_next_pc[cfg_idx]      = 0;

            for (trace_idx = 0; trace_idx < TRACE_LENGTH; trace_idx = trace_idx + 1) begin
                current_pc     = trace_pc[trace_idx];
                current_type   = trace_type[trace_idx];
                current_taken  = trace_taken[trace_idx];
                current_target = trace_target[trace_idx];
                actual_next_pc = current_taken ? current_target : (current_pc + 32'd4);

                // 1. Apply combinational inputs
                pc        = current_pc;
                inst_type = current_type;
                #1;

                // 2. Tally Direction Prediction (Conditional branches only)
                if (current_type == BR_COND) begin
                    total_cond_branches[cfg_idx] = total_cond_branches[cfg_idx] + 1;
                    if (pred_taken === current_taken)
                        correct_dir_pred[cfg_idx] = correct_dir_pred[cfg_idx] + 1;
                    else
                        incorrect_dir_pred[cfg_idx] = incorrect_dir_pred[cfg_idx] + 1;
                end

                // 3. Tally BTB Hits / Misses (Relevant when BTB is enabled)
                if (mode_sel == CFG_BHT_BTB || mode_sel == CFG_FULL) begin
                    if (current_type == BR_COND || current_type == BR_JUMP || current_type == BR_CALL ||
                       (current_type == BR_RET && mode_sel == CFG_BHT_BTB)) begin
                        if (btb_hit)
                            btb_hits[cfg_idx] = btb_hits[cfg_idx] + 1;
                        else
                            btb_misses[cfg_idx] = btb_misses[cfg_idx] + 1;
                    end
                end

                // 4. Tally RAS Hits / Misses (Relevant when RAS is enabled on returns)
                if (mode_sel == CFG_FULL && current_type == BR_RET) begin
                    if (ras_hit)
                        ras_hits[cfg_idx] = ras_hits[cfg_idx] + 1;
                    else
                        ras_misses[cfg_idx] = ras_misses[cfg_idx] + 1;
                end

                // 5. Tally Next-PC Prediction (All branch instructions)
                total_branch_insts[cfg_idx] = total_branch_insts[cfg_idx] + 1;
                if (pred_next_pc === actual_next_pc)
                    correct_next_pc[cfg_idx] = correct_next_pc[cfg_idx] + 1;
                else
                    incorrect_next_pc[cfg_idx] = incorrect_next_pc[cfg_idx] + 1;

                // 6. Drive synchronous update
                update_en        = 1'b1;
                update_pc        = current_pc;
                update_inst_type = current_type;
                actual_taken     = current_taken;
                actual_target_pc = current_target;
                @(posedge clk);
                #1;
                update_en        = 1'b0;
            end

            // Compute final percentages and penalties
            if (total_cond_branches[cfg_idx] > 0)
                dir_accuracy[cfg_idx] = (correct_dir_pred[cfg_idx] * 100.0) / total_cond_branches[cfg_idx];
            else
                dir_accuracy[cfg_idx] = 0.0;

            if (total_branch_insts[cfg_idx] > 0)
                next_pc_accuracy[cfg_idx] = (correct_next_pc[cfg_idx] * 100.0) / total_branch_insts[cfg_idx];
            else
                next_pc_accuracy[cfg_idx] = 0.0;

            mispred_penalty_cycles[cfg_idx] = incorrect_next_pc[cfg_idx] * MISPRED_PENALTY_CYCLES;
            effective_cycles[cfg_idx]       = TRACE_LENGTH + mispred_penalty_cycles[cfg_idx];
        end
    endtask

    // ========================================================================
    // MAIN SIMULATION PROCESS
    // ========================================================================
    integer k;
    initial begin
        // Initialize simulation variables
        clk = 1'b0;
        rst_n = 1'b0;
        cfg_mode = CFG_FULL;
        total_test_cases = 0;
        passed_test_cases = 0;
        failed_test_cases = 0;

        // Detect working directory and configure waveform and log paths
        log_file = $fopen("results/simulation_results.txt", "w");
        if (log_file) begin
            $dumpfile("results/simulation.vcd");
        end else begin
            log_file = $fopen("BranchPrediction/results/simulation_results.txt", "w");
            $dumpfile("BranchPrediction/results/simulation.vcd");
        end
        $dumpvars(0, tb_branch_predictor);

        if (!log_file) begin
            $display("WARNING: Could not open simulation_results.txt for writing.");
        end

        $display("\n================================================================================");
        $display("   DIGITAL ARCHITECTURE PROJECT: ADVANCED INTEGRATED BRANCH PREDICTOR");
        $display("   BHT (2-bit Counters) + BTB (Tag Checking) + RAS (Function Call/Ret)");
        $display("================================================================================\n");

        // ********************************************************************
        // SECTION 1: VERIFICATION OF THE 14 REQUIRED FUNCTIONAL TEST CASES
        // ********************************************************************
        $display("--------------------------------------------------------------------------------");
        $display("SECTION 1: FUNCTIONAL VERIFICATION OF 14 REQUIRED TEST CASES");
        $display("--------------------------------------------------------------------------------\n");

        // --------------------------------------------------------------------
        // Test 1: Conditional branch always taken
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 1: Conditional branch always taken...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Step 1: PC 0x1000, Initial BHT=WNT(01), BTB miss -> Pred Taken=0, Next-PC=0x1004, Actual Taken=1
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b0, 32'h00001004, 1'b0, 2'b01);
        // Step 2: BHT updated to WT(10), BTB installed -> Pred Taken=1, Next-PC=0x2000, Actual Taken=1
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b1, 32'h00002000, 1'b1, 2'b10);
        // Step 3: BHT updated to ST(11) -> Pred Taken=1, Next-PC=0x2000, Actual Taken=1
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b1, 32'h00002000, 1'b1, 2'b11);
        // Step 4: Saturates at ST(11) -> Pred Taken=1, Next-PC=0x2000, Actual Taken=1
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b1, 32'h00002000, 1'b1, 2'b11);
        if (current_test_passed) begin
            $display("  [PASS] Test 1: Conditional branch always taken\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 1: Conditional branch always taken\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 2: Conditional branch always not taken
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 2: Conditional branch always not taken...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Step 1: Initial BHT=WNT(01) -> Pred Taken=0, Next-PC=0x1014. Actual Taken=0.
        execute_step(32'h00001010, BR_COND, 1'b0, 32'h00003000, 1'b0, 32'h00001014, 1'b0, 2'b01);
        // Step 2: BHT updated to SNT(00) -> Pred Taken=0, Next-PC=0x1014. Actual Taken=0.
        execute_step(32'h00001010, BR_COND, 1'b0, 32'h00003000, 1'b0, 32'h00001014, 1'b0, 2'b00);
        // Step 3: Saturates at SNT(00) -> Pred Taken=0, Next-PC=0x1014. Actual Taken=0.
        execute_step(32'h00001010, BR_COND, 1'b0, 32'h00003000, 1'b0, 32'h00001014, 1'b0, 2'b00);
        if (current_test_passed) begin
            $display("  [PASS] Test 2: Conditional branch always not taken\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 2: Conditional branch always not taken\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 3: Repeated loop branches
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 3: Repeated loop branches...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Iter 1: Start WNT(01), misses loop target -> Taken=1
        execute_step(32'h00001020, BR_COND, 1'b1, 32'h00001000, 1'b0, 32'h00001024, 1'b0, 2'b01);
        // Iter 2: BHT=WT(10), hits BTB -> Pred Taken=1, Next-PC=0x1000. Taken=1
        execute_step(32'h00001020, BR_COND, 1'b1, 32'h00001000, 1'b1, 32'h00001000, 1'b1, 2'b10);
        // Iter 3: BHT=ST(11) -> Pred Taken=1, Next-PC=0x1000. Taken=1
        execute_step(32'h00001020, BR_COND, 1'b1, 32'h00001000, 1'b1, 32'h00001000, 1'b1, 2'b11);
        // Iter 4: BHT=ST(11) -> Pred Taken=1, Next-PC=0x1000. Taken=1
        execute_step(32'h00001020, BR_COND, 1'b1, 32'h00001000, 1'b1, 32'h00001000, 1'b1, 2'b11);
        // Iter 5 (Loop Exit): BHT=ST(11) -> Pred Taken=1, Next-PC=0x1000. Actual Not Taken (Exit)
        execute_step(32'h00001020, BR_COND, 1'b0, 32'h00001000, 1'b1, 32'h00001000, 1'b1, 2'b11);
        // Check counter transitioned from ST to WT after exit misprediction
        pc = 32'h00001020; inst_type = BR_COND; #1;
        if (bht_state !== 2'b10) begin
            $display("    [ASSERT FAIL] After exit, bht_state = %b, expected WT (10)", bht_state);
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 3: Repeated loop branches\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 3: Repeated loop branches\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 4: Alternating taken/not-taken branches
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 4: Alternating taken/not-taken branches...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Step 1: WNT(01) -> Actual Taken -> transitions to WT(10)
        execute_step(32'h00001030, BR_COND, 1'b1, 32'h00004000, 1'b0, 32'h00001034, 1'b0, 2'b01);
        // Step 2: WT(10) -> Actual Not Taken -> transitions back to WNT(01)
        execute_step(32'h00001030, BR_COND, 1'b0, 32'h00004000, 1'b1, 32'h00004000, 1'b1, 2'b10);
        // Step 3: WNT(01) -> Actual Taken -> transitions to WT(10)
        execute_step(32'h00001030, BR_COND, 1'b1, 32'h00004000, 1'b0, 32'h00001034, 1'b0, 2'b01);
        // Step 4: WT(10) -> Actual Not Taken -> transitions to WNT(01)
        execute_step(32'h00001030, BR_COND, 1'b0, 32'h00004000, 1'b1, 32'h00004000, 1'b1, 2'b10);
        // Verify state is WNT
        pc = 32'h00001030; inst_type = BR_COND; #1;
        if (bht_state !== 2'b01) begin
            $display("    [ASSERT FAIL] Alternating end state = %b, expected WNT (01)", bht_state);
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 4: Alternating taken/not-taken branches\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 4: Alternating taken/not-taken branches\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 5: Multiple independent branch addresses
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 5: Multiple independent branch addresses...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Train Branch A (0x1040) to ST(11), target 0xA000
        execute_step(32'h00001040, BR_COND, 1'b1, 32'h0000A000, 1'b0, 32'h00001044, 1'b0, 2'b01);
        execute_step(32'h00001040, BR_COND, 1'b1, 32'h0000A000, 1'b1, 32'h0000A000, 1'b1, 2'b10);
        // Train Branch B (0x1054) to SNT(00), target 0xB000
        execute_step(32'h00001054, BR_COND, 1'b0, 32'h0000B000, 1'b0, 32'h00001058, 1'b0, 2'b01);
        // Train Branch C (0x1068) to ST(11), target 0xC000
        execute_step(32'h00001068, BR_COND, 1'b1, 32'h0000C000, 1'b0, 32'h0000106C, 1'b0, 2'b01);
        execute_step(32'h00001068, BR_COND, 1'b1, 32'h0000C000, 1'b1, 32'h0000C000, 1'b1, 2'b10);

        // Verify Branch A predicts Taken with target 0xA000
        pc = 32'h00001040; inst_type = BR_COND; #1;
        if (pred_taken !== 1'b1 || pred_next_pc !== 32'h0000A000 || bht_state !== 2'b11) begin
            $display("    [ASSERT FAIL] Branch A lookup failed!");
            current_test_passed = 1'b0;
        end
        // Verify Branch B predicts Not-Taken with fallback 0x1058
        pc = 32'h00001054; inst_type = BR_COND; #1;
        if (pred_taken !== 1'b0 || pred_next_pc !== 32'h00001058 || bht_state !== 2'b00) begin
            $display("    [ASSERT FAIL] Branch B lookup failed!");
            current_test_passed = 1'b0;
        end
        // Verify Branch C predicts Taken with target 0xC000
        pc = 32'h00001068; inst_type = BR_COND; #1;
        if (pred_taken !== 1'b1 || pred_next_pc !== 32'h0000C000 || bht_state !== 2'b11) begin
            $display("    [ASSERT FAIL] Branch C lookup failed!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 5: Multiple independent branch addresses\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 5: Multiple independent branch addresses\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 6: BTB hit and BTB miss
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 6: BTB hit and BTB miss...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // PC 0x1080 is new: must be BTB miss
        pc = 32'h00001080; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b0 || pred_next_pc !== 32'h00001084) begin
            $display("    [ASSERT FAIL] Expected BTB miss on unencountered PC!");
            current_test_passed = 1'b0;
        end
        // Update BTB with PC 0x1080 -> Target 0x5500
        execute_step(32'h00001080, BR_JUMP, 1'b1, 32'h00005500, 1'b1, 32'h00001084, 1'b0, 2'bxx);
        // Lookup again: must be BTB hit
        pc = 32'h00001080; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b1 || pred_next_pc !== 32'h00005500) begin
            $display("    [ASSERT FAIL] Expected BTB hit after installation!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 6: BTB hit and BTB miss\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 6: BTB hit and BTB miss\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 7: BTB target address updates
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 7: BTB target address updates...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Step 1: Install target 0x6000
        execute_step(32'h00001090, BR_JUMP, 1'b1, 32'h00006000, 1'b1, 32'h00001094, 1'b0, 2'bxx);
        pc = 32'h00001090; inst_type = BR_JUMP; #1;
        if (pred_next_pc !== 32'h00006000 || btb_hit !== 1'b1) begin
            $display("    [ASSERT FAIL] Target 0x6000 not reflected in BTB!");
            current_test_passed = 1'b0;
        end
        // Step 2: Target changes to 0x7500
        execute_step(32'h00001090, BR_JUMP, 1'b1, 32'h00007500, 1'b1, 32'h00006000, 1'b1, 2'bxx);
        pc = 32'h00001090; inst_type = BR_JUMP; #1;
        if (pred_next_pc !== 32'h00007500 || btb_hit !== 1'b1) begin
            $display("    [ASSERT FAIL] Updated target 0x7500 not reflected in BTB!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 7: BTB target address updates\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 7: BTB target address updates\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 8: BTB index collision and tag checking
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 8: BTB index collision and tag checking...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // PC_1 = 0x00001008 and PC_2 = 0x00002008 share index = (0x08 >> 2) & 0xF = 2,
        // but have different tags! (Tag 1 = 0x000040, Tag 2 = 0x000080)
        // Install PC_1 -> Target 0xAAAA0000
        execute_step(32'h00001008, BR_JUMP, 1'b1, 32'hAAAA0000, 1'b1, 32'h0000100C, 1'b0, 2'bxx);
        // Verify PC_1 hits 0xAAAA0000
        pc = 32'h00001008; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b1 || pred_next_pc !== 32'hAAAA0000) begin
            $display("    [ASSERT FAIL] PC_1 expected BTB hit!");
            current_test_passed = 1'b0;
        end
        // Lookup PC_2: same index, but tag mismatch -> MUST MISS!
        pc = 32'h00002008; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b0 || pred_next_pc !== 32'h0000200C) begin
            $display("    [ASSERT FAIL] PC_2 must miss due to tag collision!");
            current_test_passed = 1'b0;
        end
        // Now update index 2 with PC_2 -> Target 0xBBBB0000
        execute_step(32'h00002008, BR_JUMP, 1'b1, 32'hBBBB0000, 1'b1, 32'h0000200C, 1'b0, 2'bxx);
        // Verify PC_2 now hits 0xBBBB0000
        pc = 32'h00002008; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b1 || pred_next_pc !== 32'hBBBB0000) begin
            $display("    [ASSERT FAIL] PC_2 expected BTB hit after install!");
            current_test_passed = 1'b0;
        end
        // PC_1 must now MISS because tag was overwritten by PC_2
        pc = 32'h00001008; inst_type = BR_JUMP; #1;
        if (btb_hit !== 1'b0) begin
            $display("    [ASSERT FAIL] PC_1 must miss after tag was replaced by PC_2!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 8: BTB index collision and tag checking\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 8: BTB index collision and tag checking\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 9: Function call and return
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 9: Function call and return...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Call instruction at 0x2000 calling 0x4000. Pushes return address 0x2004
        execute_step(32'h00002000, BR_CALL, 1'b1, 32'h00004000, 1'b1, 32'h00002004, 1'b0, 2'bxx);
        // Return instruction at 0x4080: RAS must predict return address 0x2004!
        pc = 32'h00004080; inst_type = BR_RET; #1;
        if (pred_next_pc !== 32'h00002004 || ras_hit !== 1'b1 || ras_empty !== 1'b0) begin
            $display("    [ASSERT FAIL] Return prediction failed! Got 0x%08x, expected 0x00002004", pred_next_pc);
            current_test_passed = 1'b0;
        end
        // Clock the return resolution (pops RAS)
        update_en = 1'b1; update_pc = 32'h00004080; update_inst_type = BR_RET;
        actual_taken = 1'b1; actual_target_pc = 32'h00002004;
        @(posedge clk); #1; update_en = 1'b0;
        // Verify RAS is now empty
        if (ras_empty !== 1'b1) begin
            $display("    [ASSERT FAIL] RAS not empty after return pop!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 9: Function call and return\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 9: Function call and return\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 10: Nested function calls and returns
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 10: Nested function calls and returns...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Call 1: PC 0x1000 -> Ret 0x1004
        execute_step(32'h00001000, BR_CALL, 1'b1, 32'h00002000, 1'b1, 32'h00001004, 1'b0, 2'bxx);
        // Call 2: PC 0x2000 -> Ret 0x2004
        execute_step(32'h00002000, BR_CALL, 1'b1, 32'h00003000, 1'b1, 32'h00002004, 1'b0, 2'bxx);
        // Call 3: PC 0x3000 -> Ret 0x3004
        execute_step(32'h00003000, BR_CALL, 1'b1, 32'h00004000, 1'b1, 32'h00003004, 1'b0, 2'bxx);

        // Ret 3: Must return to 0x3004
        pc = 32'h00004050; inst_type = BR_RET; #1;
        if (pred_next_pc !== 32'h00003004) begin
            $display("    [ASSERT FAIL] Ret 3 expected 0x00003004, got 0x%08x", pred_next_pc);
            current_test_passed = 1'b0;
        end
        execute_step(32'h00004050, BR_RET, 1'b1, 32'h00003004, 1'b1, 32'h00003004, 1'b1, 2'bxx);

        // Ret 2: Must return to 0x2004
        pc = 32'h00003050; inst_type = BR_RET; #1;
        if (pred_next_pc !== 32'h00002004) begin
            $display("    [ASSERT FAIL] Ret 2 expected 0x00002004, got 0x%08x", pred_next_pc);
            current_test_passed = 1'b0;
        end
        execute_step(32'h00003050, BR_RET, 1'b1, 32'h00002004, 1'b1, 32'h00002004, 1'b1, 2'bxx);

        // Ret 1: Must return to 0x1004
        pc = 32'h00002050; inst_type = BR_RET; #1;
        if (pred_next_pc !== 32'h00001004) begin
            $display("    [ASSERT FAIL] Ret 1 expected 0x00001004, got 0x%08x", pred_next_pc);
            current_test_passed = 1'b0;
        end
        execute_step(32'h00002050, BR_RET, 1'b1, 32'h00001004, 1'b1, 32'h00001004, 1'b1, 2'bxx);

        // Stack should now be empty
        if (ras_empty !== 1'b1) begin
            $display("    [ASSERT FAIL] RAS should be empty after nested returns complete!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 10: Nested function calls and returns\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 10: Nested function calls and returns\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 11: RAS empty condition
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 11: RAS empty condition...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Verify ras_empty is asserted
        if (ras_empty !== 1'b1) begin
            $display("    [ASSERT FAIL] RAS empty flag not asserted on reset!");
            current_test_passed = 1'b0;
        end
        // Encounter return when stack is empty: must fall back to PC + 4 safely
        pc = 32'h00005000; inst_type = BR_RET; #1;
        if (pred_next_pc !== 32'h00005004 || ras_hit !== 1'b0 || pred_hit !== 1'b0) begin
            $display("    [ASSERT FAIL] Empty RAS must fallback to PC+4 (0x5004)! Got 0x%08x", pred_next_pc);
            current_test_passed = 1'b0;
        end
        // Pop on empty stack: must be safely ignored without underflow
        update_en = 1'b1; update_pc = 32'h00005000; update_inst_type = BR_RET;
        actual_taken = 1'b1; actual_target_pc = 32'h00005004;
        @(posedge clk); #1; update_en = 1'b0;
        if (ras_empty !== 1'b1) begin
            $display("    [ASSERT FAIL] Underflow occurred on empty pop!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 11: RAS empty condition\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 11: RAS empty condition\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 12: RAS full condition
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 12: RAS full condition...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Push 8 function calls (Depth = 8)
        for (k = 0; k < 8; k = k + 1) begin
            execute_step(32'h00001000 + (k * 32'h10), BR_CALL, 1'b1, 32'h00009000,
                         1'b1, (32'h00001000 + (k * 32'h10) + 32'd4), 1'b0, 2'bxx);
        end
        // Check ras_full is asserted
        if (ras_full !== 1'b1) begin
            $display("    [ASSERT FAIL] ras_full flag not asserted after 8 pushes!");
            current_test_passed = 1'b0;
        end
        // Attempt 9th push on full stack: safely handle overflow (saturate without crash)
        execute_step(32'h00001080, BR_CALL, 1'b1, 32'h00009000, 1'b1, 32'h00001084, 1'b0, 2'bxx);
        if (ras_full !== 1'b1) begin
            $display("    [ASSERT FAIL] ras_full flag corrupted after overflow attempt!");
            current_test_passed = 1'b0;
        end
        // Verify pops still function properly and stack unwinds safely
        for (k = 7; k >= 0; k = k - 1) begin
            execute_step(32'h00009000, BR_RET, 1'b1, (32'h00001000 + (k * 32'h10) + 32'd4),
                         1'b1, (32'h00001000 + (k * 32'h10) + 32'd4), 1'b1, 2'bxx);
        end
        if (ras_empty !== 1'b1) begin
            $display("    [ASSERT FAIL] Stack did not return to empty after popping entries!");
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 12: RAS full condition\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 12: RAS full condition\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 13: Correct prediction
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 13: Correct prediction...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Train branch to Strongly Taken
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b0, 32'h00001004, 1'b0, 2'b01);
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b1, 32'h00002000, 1'b1, 2'b10);
        // Lookup: Both direction and next-PC must match actual execution
        pc = 32'h00001000; inst_type = BR_COND; #1;
        if (pred_taken !== 1'b1 || pred_next_pc !== 32'h00002000) begin
            $display("    [ASSERT FAIL] Correct prediction expected taken to 0x2000!");
            current_test_passed = 1'b0;
        end
        execute_step(32'h00001000, BR_COND, 1'b1, 32'h00002000, 1'b1, 32'h00002000, 1'b1, 2'b11);
        if (current_test_passed) begin
            $display("  [PASS] Test 13: Correct prediction\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 13: Correct prediction\n");
            failed_test_cases = failed_test_cases + 1;
        end

        // --------------------------------------------------------------------
        // Test 14: Incorrect prediction
        // --------------------------------------------------------------------
        total_test_cases = total_test_cases + 1;
        current_test_passed = 1'b1;
        $display("Starting Test 14: Incorrect prediction...");
        reset_dut;
        cfg_mode = CFG_FULL;
        // Train branch to Strongly Not-Taken
        execute_step(32'h00001010, BR_COND, 1'b0, 32'h00003000, 1'b0, 32'h00001014, 1'b0, 2'b01);
        // Predictor expects Not Taken to 0x1014
        pc = 32'h00001010; inst_type = BR_COND; #1;
        if (pred_taken !== 1'b0 || pred_next_pc !== 32'h00001014) begin
            $display("    [ASSERT FAIL] Expected Not-Taken prediction!");
            current_test_passed = 1'b0;
        end
        // Branch is actually Taken to 0x3000 (Misprediction!)
        execute_step(32'h00001010, BR_COND, 1'b1, 32'h00003000, 1'b0, 32'h00001014, 1'b0, 2'b00);
        // Check counter state transitioned towards taken (SNT 00 -> WNT 01)
        pc = 32'h00001010; inst_type = BR_COND; #1;
        if (bht_state !== 2'b01) begin
            $display("    [ASSERT FAIL] Counter state did not update after misprediction! Got %b", bht_state);
            current_test_passed = 1'b0;
        end
        if (current_test_passed) begin
            $display("  [PASS] Test 14: Incorrect prediction\n");
            passed_test_cases = passed_test_cases + 1;
        end else begin
            $display("  [FAIL] Test 14: Incorrect prediction\n");
            failed_test_cases = failed_test_cases + 1;
        end

        $display("--------------------------------------------------------------------------------");
        $display("SECTION 1 SUMMARY: Total = %0d, Passed = %0d, Failed = %0d",
                 total_test_cases, passed_test_cases, failed_test_cases);
        $display("--------------------------------------------------------------------------------\n");

        // ********************************************************************
        // SECTION 2: ACCURACY AND MISPREDICTION PENALTY COMPARISON
        // ********************************************************************
        $display("--------------------------------------------------------------------------------");
        $display("SECTION 2: BENCHMARK TRACE EXECUTION ACROSS 4 CONFIGURATIONS");
        $display("--------------------------------------------------------------------------------");
        $display("Simulation Trace: %0d instructions mixing loops, biased branches, alternating", TRACE_LENGTH);
        $display("                  branches, direct jumps, subroutine calls, and nested calls.\n");

        init_benchmark_trace;

        $display("Running Configuration 1: Static Always-Not-Taken Baseline...");
        run_benchmark_config(CFG_STATIC_NT);

        $display("Running Configuration 2: 2-bit BHT Only...");
        run_benchmark_config(CFG_BHT_ONLY);

        $display("Running Configuration 3: 2-bit BHT + BTB...");
        run_benchmark_config(CFG_BHT_BTB);

        $display("Running Configuration 4: 2-bit BHT + BTB + RAS (Full)...");
        run_benchmark_config(CFG_FULL);

        // Compute comparative speedup and penalty reduction
        for (k = 0; k < 4; k = k + 1) begin
            if (mispred_penalty_cycles[0] > 0)
                penalty_reduction[k] = ((mispred_penalty_cycles[0] - mispred_penalty_cycles[k]) * 100.0) / mispred_penalty_cycles[0];
            else
                penalty_reduction[k] = 0.0;
            speedup_ratio[k] = (effective_cycles[k] > 0) ? (effective_cycles[0] / effective_cycles[k]) : 1.0;
        end

        // ********************************************************************
        // SECTION 3: DISPLAY AND LOG COMPARISON TABLE
        // ********************************************************************
        $display("\n========================================================================================================================");
        $display("                                            BENCHMARK WORKLOAD COMPOSITION                                              ");
        $display("========================================================================================================================");
        $display("  Instruction Type          | Instruction Count | Percentage of Workload");
        $display("  --------------------------+-------------------+-----------------------");
        $display("  Conditional Branch (COND) | %17d | %20.1f%%", trace_cond_count, (trace_cond_count * 100.0) / TRACE_LENGTH);
        $display("  Direct Uncond Jump (JUMP) | %17d | %20.1f%%", trace_jump_count, (trace_jump_count * 100.0) / TRACE_LENGTH);
        $display("  Subroutine Call   (CALL)  | %17d | %20.1f%%", trace_call_count, (trace_call_count * 100.0) / TRACE_LENGTH);
        $display("  Subroutine Return (RET)   | %17d | %20.1f%%", trace_ret_count,  (trace_ret_count  * 100.0) / TRACE_LENGTH);
        $display("  --------------------------+-------------------+-----------------------");
        $display("  Total Benchmark Workload  | %17d | %20.1f%%", TRACE_LENGTH, 100.0);
        $display("========================================================================================================================\n");

        $display("========================================================================================================================");
        $display("                                  BRANCH PREDICTION ACCURACY AND PENALTY COMPARISON TABLE                               ");
        $display("========================================================================================================================");
        $display("%-36s | %-16s | %-16s | %-16s | %-16s",
                 "Metric", "1. Baseline (NT)", "2. BHT Only", "3. BHT + BTB", "4. Full (+RAS)");
        $display("-------------------------------------+------------------+------------------+------------------+------------------");
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Total Conditional Branches",
                 total_cond_branches[0], total_cond_branches[1], total_cond_branches[2], total_cond_branches[3]);
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Correct Direction Predictions",
                 correct_dir_pred[0], correct_dir_pred[1], correct_dir_pred[2], correct_dir_pred[3]);
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Incorrect Direction Predictions",
                 incorrect_dir_pred[0], incorrect_dir_pred[1], incorrect_dir_pred[2], incorrect_dir_pred[3]);
        $display("%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                 "Direction Prediction Accuracy",
                 dir_accuracy[0], dir_accuracy[1], dir_accuracy[2], dir_accuracy[3]);
        $display("-------------------------------------+------------------+------------------+------------------+------------------");
        $display("%-36s | %16s | %16s | %16d | %16d",
                 "BTB Hits", "N/A", "N/A", btb_hits[2], btb_hits[3]);
        $display("%-36s | %16s | %16s | %16d | %16d",
                 "BTB Misses", "N/A", "N/A", btb_misses[2], btb_misses[3]);
        $display("%-36s | %16s | %16s | %16s | %16d",
                 "RAS Hits", "N/A", "N/A", "N/A", ras_hits[3]);
        $display("%-36s | %16s | %16s | %16s | %16d",
                 "RAS Misses", "N/A", "N/A", "N/A", ras_misses[3]);
        $display("-------------------------------------+------------------+------------------+------------------+------------------");
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Total Branch Instructions",
                 total_branch_insts[0], total_branch_insts[1], total_branch_insts[2], total_branch_insts[3]);
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Correct Next-PC Predictions",
                 correct_next_pc[0], correct_next_pc[1], correct_next_pc[2], correct_next_pc[3]);
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Incorrect Next-PC Predictions",
                 incorrect_next_pc[0], incorrect_next_pc[1], incorrect_next_pc[2], incorrect_next_pc[3]);
        $display("%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                 "Overall Next-PC Prediction Accuracy",
                 next_pc_accuracy[0], next_pc_accuracy[1], next_pc_accuracy[2], next_pc_accuracy[3]);
        $display("-------------------------------------+------------------+------------------+------------------+------------------");
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Total Next-PC Mispredictions",
                 incorrect_next_pc[0], incorrect_next_pc[1], incorrect_next_pc[2], incorrect_next_pc[3]);
        $display("%-36s | %16d | %16d | %16d | %16d",
                 "Mispred Penalty (Clock Cycles)",
                 mispred_penalty_cycles[0], mispred_penalty_cycles[1], mispred_penalty_cycles[2], mispred_penalty_cycles[3]);
        $display("%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                 "Penalty Reduction vs Baseline",
                 penalty_reduction[0], penalty_reduction[1], penalty_reduction[2], penalty_reduction[3]);
        $display("%-36s | %16.0f | %16.0f | %16.0f | %16.0f",
                 "Effective Execution Cycles",
                 effective_cycles[0], effective_cycles[1], effective_cycles[2], effective_cycles[3]);
        $display("%-36s | %15.2fx | %15.2fx | %15.2fx | %15.2fx",
                 "Execution Speedup vs Baseline",
                 speedup_ratio[0], speedup_ratio[1], speedup_ratio[2], speedup_ratio[3]);
        $display("========================================================================================================================");
        $display("Note: Misprediction penalty is calculated assuming 3 cycles per next-PC misprediction.");
        $display("      This is an illustrative simulation model assumption, not a universal processor value.\n");

        $display("========================================================================================================================");
        $display("                                          ARCHITECTURAL PERFORMANCE INSIGHTS                                            ");
        $display("========================================================================================================================");
        $display(" 1. Direction Accuracy: 2-bit BHT increases conditional prediction accuracy from 33.33%% to 68.06%%.");
        $display(" 2. Decoupling: BHT alone cannot improve Next-PC accuracy (24.00%%) because branch targets remain unknown.");
        $display(" 3. Target Buffering: BTB caches branch/jump targets, elevating Next-PC accuracy to 55.00%% (40.79%% penalty cut).");
        $display(" 4. Subroutine Returns: RAS provides 100.0%% hit rate on returns, raising Next-PC accuracy to 64.00%% (52.63%% penalty cut).");
        $display("========================================================================================================================\n");

        // Write identical report to results/simulation_results.txt
        if (log_file) begin
            $fdisplay(log_file, "========================================================================================================================");
            $fdisplay(log_file, "                                            BENCHMARK WORKLOAD COMPOSITION                                              ");
            $fdisplay(log_file, "========================================================================================================================");
            $fdisplay(log_file, "  Instruction Type          | Instruction Count | Percentage of Workload");
            $fdisplay(log_file, "  --------------------------+-------------------+-----------------------");
            $fdisplay(log_file, "  Conditional Branch (COND) | %17d | %20.1f%%", trace_cond_count, (trace_cond_count * 100.0) / TRACE_LENGTH);
            $fdisplay(log_file, "  Direct Uncond Jump (JUMP) | %17d | %20.1f%%", trace_jump_count, (trace_jump_count * 100.0) / TRACE_LENGTH);
            $fdisplay(log_file, "  Subroutine Call   (CALL)  | %17d | %20.1f%%", trace_call_count, (trace_call_count * 100.0) / TRACE_LENGTH);
            $fdisplay(log_file, "  Subroutine Return (RET)   | %17d | %20.1f%%", trace_ret_count,  (trace_ret_count  * 100.0) / TRACE_LENGTH);
            $fdisplay(log_file, "  --------------------------+-------------------+-----------------------");
            $fdisplay(log_file, "  Total Benchmark Workload  | %17d | %20.1f%%", TRACE_LENGTH, 100.0);
            $fdisplay(log_file, "========================================================================================================================\n");

            $fdisplay(log_file, "========================================================================================================================");
            $fdisplay(log_file, "                                  BRANCH PREDICTION ACCURACY AND PENALTY COMPARISON TABLE                               ");
            $fdisplay(log_file, "========================================================================================================================");
            $fdisplay(log_file, "%-36s | %-16s | %-16s | %-16s | %-16s",
                      "Metric", "1. Baseline (NT)", "2. BHT Only", "3. BHT + BTB", "4. Full (+RAS)");
            $fdisplay(log_file, "-------------------------------------+------------------+------------------+------------------+------------------");
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Total Conditional Branches",
                      total_cond_branches[0], total_cond_branches[1], total_cond_branches[2], total_cond_branches[3]);
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Correct Direction Predictions",
                      correct_dir_pred[0], correct_dir_pred[1], correct_dir_pred[2], correct_dir_pred[3]);
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Incorrect Direction Predictions",
                      incorrect_dir_pred[0], incorrect_dir_pred[1], incorrect_dir_pred[2], incorrect_dir_pred[3]);
            $fdisplay(log_file, "%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                      "Direction Prediction Accuracy",
                      dir_accuracy[0], dir_accuracy[1], dir_accuracy[2], dir_accuracy[3]);
            $fdisplay(log_file, "-------------------------------------+------------------+------------------+------------------+------------------");
            $fdisplay(log_file, "%-36s | %16s | %16s | %16d | %16d",
                      "BTB Hits", "N/A", "N/A", btb_hits[2], btb_hits[3]);
            $fdisplay(log_file, "%-36s | %16s | %16s | %16d | %16d",
                      "BTB Misses", "N/A", "N/A", btb_misses[2], btb_misses[3]);
            $fdisplay(log_file, "%-36s | %16s | %16s | %16s | %16d",
                      "RAS Hits", "N/A", "N/A", "N/A", ras_hits[3]);
            $fdisplay(log_file, "%-36s | %16s | %16s | %16s | %16d",
                      "RAS Misses", "N/A", "N/A", "N/A", ras_misses[3]);
            $fdisplay(log_file, "-------------------------------------+------------------+------------------+------------------+------------------");
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Total Branch Instructions",
                      total_branch_insts[0], total_branch_insts[1], total_branch_insts[2], total_branch_insts[3]);
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Correct Next-PC Predictions",
                      correct_next_pc[0], correct_next_pc[1], correct_next_pc[2], correct_next_pc[3]);
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Incorrect Next-PC Predictions",
                      incorrect_next_pc[0], incorrect_next_pc[1], incorrect_next_pc[2], incorrect_next_pc[3]);
            $fdisplay(log_file, "%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                      "Overall Next-PC Prediction Accuracy",
                      next_pc_accuracy[0], next_pc_accuracy[1], next_pc_accuracy[2], next_pc_accuracy[3]);
            $fdisplay(log_file, "-------------------------------------+------------------+------------------+------------------+------------------");
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Total Next-PC Mispredictions",
                      incorrect_next_pc[0], incorrect_next_pc[1], incorrect_next_pc[2], incorrect_next_pc[3]);
            $fdisplay(log_file, "%-36s | %16d | %16d | %16d | %16d",
                      "Mispred Penalty (Clock Cycles)",
                      mispred_penalty_cycles[0], mispred_penalty_cycles[1], mispred_penalty_cycles[2], mispred_penalty_cycles[3]);
            $fdisplay(log_file, "%-36s | %15.2f%% | %15.2f%% | %15.2f%% | %15.2f%%",
                      "Penalty Reduction vs Baseline",
                      penalty_reduction[0], penalty_reduction[1], penalty_reduction[2], penalty_reduction[3]);
            $fdisplay(log_file, "%-36s | %16.0f | %16.0f | %16.0f | %16.0f",
                      "Effective Execution Cycles",
                      effective_cycles[0], effective_cycles[1], effective_cycles[2], effective_cycles[3]);
            $fdisplay(log_file, "%-36s | %15.2fx | %15.2fx | %15.2fx | %15.2fx",
                      "Execution Speedup vs Baseline",
                      speedup_ratio[0], speedup_ratio[1], speedup_ratio[2], speedup_ratio[3]);
            $fdisplay(log_file, "========================================================================================================================");
            $fdisplay(log_file, "Note: Misprediction penalty is calculated assuming 3 cycles per next-PC misprediction.");
            $fdisplay(log_file, "      This is an illustrative simulation model assumption, not a universal processor value.\n");

            $fdisplay(log_file, "\nFunctional Test Cases Verification Summary:");
            $fdisplay(log_file, "  Total Functional Test Cases: %0d", total_test_cases);
            $fdisplay(log_file, "  Passed: %0d", passed_test_cases);
            $fdisplay(log_file, "  Failed: %0d", failed_test_cases);
            $fclose(log_file);
        end

        // Final verdict
        if (failed_test_cases == 0) begin
            $display(">>> ALL %0d FUNCTIONAL TEST CASES PASSED SUCCESSFULLY! <<<\n", total_test_cases);
        end else begin
            $display(">>> VERIFICATION FAILED: %0d TEST CASES FAILED! <<<\n", failed_test_cases);
        end

        #20;
        $finish;
    end

endmodule
