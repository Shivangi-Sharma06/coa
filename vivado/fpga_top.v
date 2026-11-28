// ============================================================================
// File: fpga_top.v
// Directory: vivado/
// Project: Branch Prediction on Digilent Basys 3 FPGA (Artix-7 XC7A35T)
// Description: Hardware top-level wrapper mapping the integrated branch
//              predictor to Basys 3 physical peripherals (16 switches,
//              16 LEDs, 5 pushbuttons, and 4-digit 7-segment display).
//
// Peripheral Mapping:
//   Inputs:
//     - clk        : 100MHz onboard oscillator (Pin W5)
//     - btnC       : Center pushbutton (Active-High) -> System Reset (rst_n = ~btnC)
//     - btnU       : Up pushbutton -> Debounced single-step branch update trigger
//     - sw[1:0]    : Configuration Mode:
//                      00 = Baseline (Always Not-Taken)
//                      01 = 2-bit BHT Only
//                      10 = 2-bit BHT + BTB
//                      11 = Full Predictor (BHT + BTB + RAS)
//     - sw[3:2]    : Instruction Type:
//                      00 = BR_COND (Conditional branch)
//                      01 = BR_JUMP (Direct jump)
//                      10 = BR_CALL (Function call)
//                      11 = BR_RET  (Function return)
//     - sw[7:4]    : Current Branch PC Select (pc[5:2], base 0x00001000)
//     - sw[8]      : Actual Branch Outcome (1 = Taken, 0 = Not Taken)
//     - sw[12:9]   : Actual Target PC Select (target[5:2], base 0x00002000)
//     - sw[14]     : 7-Segment Display Select (0 = pred_next_pc, 1 = current pc)
//
//   Outputs:
//     - led[0]     : Predicted Taken (pred_taken)
//     - led[2:1]   : 2-bit Counter State (bht_state: 00=SNT, 01=WNT, 10=WT, 11=ST)
//     - led[3]     : BTB Hit (btb_hit)
//     - led[4]     : RAS Hit (ras_hit)
//     - led[5]     : RAS Empty (ras_empty)
//     - led[6]     : RAS Full (ras_full)
//     - led[7]     : Mispredict Direction Indicator (pred_taken != actual_taken)
//     - led[8]     : Mispredict Next-PC Indicator (pred_next_pc != actual_next_pc)
//     - led[9]     : Predicted Hit from Buffer (pred_hit)
//     - led[11:10] : Echo of inst_type[1:0]
//     - led[13:12] : Echo of cfg_mode[1:0]
//     - led[14]    : Update Trigger Activity Pulse
//     - led[15]    : System Heartbeat (Blinks at ~1.5 Hz to confirm clock is active)
//     - seg[6:0]   : 7-segment display cathodes (Active-Low: A, B, C, D, E, F, G)
//     - dp         : Decimal point (Active-Low)
//     - an[3:0]    : 7-segment display common anodes (Active-Low digits 3..0)
// ============================================================================

`timescale 1ns / 1ps

module fpga_top (
    input  wire        clk,          // 100MHz onboard clock (Pin W5)
    input  wire        btnC,         // Center button -> System Reset
    input  wire        btnU,         // Up button -> Branch Update Execute Trigger
    input  wire [15:0] sw,           // 16 slide switches
    output wire [15:0] led,          // 16 user LEDs
    output wire [6:0]  seg,          // 7-segment display cathodes
    output wire        dp,           // 7-segment decimal point
    output wire [3:0]  an            // 7-segment digit anodes
);

    // ========================================================================
    // 1. Reset and Clock Conditioning
    // ========================================================================
    // Basys 3 buttons are active-high (1 when pressed).
    // Our core predictor expects active-low reset (rst_n).
    wire rst_n = ~btnC;

    // Heartbeat divider (blinks LED[15] at ~1.5Hz to show clock is alive)
    reg [25:0] heartbeat_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            heartbeat_cnt <= 26'd0;
        else
            heartbeat_cnt <= heartbeat_cnt + 26'd1;
    end
    wire heartbeat = heartbeat_cnt[25];

    // ========================================================================
    // 2. Button Debounce & Single-Cycle Pulse Generator for btnU (Update)
    // ========================================================================
    // Samples btnU with a slow clock (~1 kHz) to eliminate mechanical bounce.
    reg [16:0] debounce_div;
    reg [2:0]  btnU_sync;
    wire       debounce_tick = (debounce_div == 17'd100_000);

    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            debounce_div <= 17'd0;
            btnU_sync    <= 3'b000;
        end else begin
            if (debounce_tick) begin
                debounce_div <= 17'd0;
                btnU_sync    <= {btnU_sync[1:0], btnU};
            end else begin
                debounce_div <= debounce_div + 17'd1;
            end
        end
    end

    // Single-cycle pulse on rising edge of debounced btnU
    reg btnU_prev;
    reg update_pulse;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            btnU_prev    <= 1'b0;
            update_pulse <= 1'b0;
        end else begin
            btnU_prev    <= btnU_sync[2];
            update_pulse <= btnU_sync[2] && !btnU_prev;
        end
    end

    // Pulse stretcher for LED[14] so the human eye sees the update flash (~100ms)
    reg [23:0] stretch_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n) begin
            stretch_cnt <= 24'd0;
        end else begin
            if (update_pulse)
                stretch_cnt <= 24'd10_000_000; // ~100ms at 100MHz
            else if (stretch_cnt > 24'd0)
                stretch_cnt <= stretch_cnt - 24'd1;
        end
    end
    wire update_led_active = (stretch_cnt > 24'd0);

    // ========================================================================
    // 3. Switch Decoding to 32-bit Architecture Addresses
    // ========================================================================
    wire [1:0]  cfg_mode        = sw[1:0];
    wire [1:0]  inst_type       = sw[3:2];
    wire        actual_taken    = sw[8];
    wire        display_mode    = sw[14]; // 0: show pred_next_pc, 1: show current pc

    // Branch PC: 0x00001000 + (sw[7:4] << 2) -> spans 0x1000, 0x1004, ..., 0x103C
    wire [31:0] current_pc      = {16'h0000, 10'h004, sw[7:4], 2'b00};

    // Actual Target PC: 0x00002000 + (sw[12:9] << 2) -> spans 0x2000, 0x2004, ..., 0x203C
    wire [31:0] actual_target_pc = {16'h0000, 10'h008, sw[12:9], 2'b00};

    // Actual Next-PC expected by architecture
    wire [31:0] actual_next_pc  = actual_taken ? actual_target_pc : (current_pc + 32'd4);

    // ========================================================================
    // 4. Integrated Branch Predictor Instance
    // ========================================================================
    wire        pred_taken;
    wire [31:0] pred_next_pc;
    wire        pred_hit;
    wire        btb_hit;
    wire        ras_hit;
    wire        ras_empty;
    wire        ras_full;
    wire [1:0]  bht_state;

    branch_predictor #(
        .BHT_ENTRIES (16),
        .BTB_ENTRIES (16),
        .RAS_DEPTH   (8)
    ) u_predictor (
        .clk              (clk),
        .rst_n            (rst_n),
        .cfg_mode         (cfg_mode),
        .pc               (current_pc),
        .inst_type        (inst_type),
        .pred_taken       (pred_taken),
        .pred_next_pc     (pred_next_pc),
        .pred_hit         (pred_hit),
        .btb_hit          (btb_hit),
        .ras_hit          (ras_hit),
        .ras_empty        (ras_empty),
        .ras_full         (ras_full),
        .bht_state        (bht_state),
        .update_en        (update_pulse),
        .update_pc        (current_pc),
        .update_inst_type (inst_type),
        .actual_taken     (actual_taken),
        .actual_target_pc (actual_target_pc)
    );

    // Misprediction status indicators
    wire mispredict_dir     = (inst_type == 2'b00) && (pred_taken != actual_taken);
    wire mispredict_next_pc = (pred_next_pc != actual_next_pc);

    // ========================================================================
    // 5. LED Status Mapping
    // ========================================================================
    assign led[0]     = pred_taken;
    assign led[2:1]   = bht_state;
    assign led[3]     = btb_hit;
    assign led[4]     = ras_hit;
    assign led[5]     = ras_empty;
    assign led[6]     = ras_full;
    assign led[7]     = mispredict_dir;
    assign led[8]     = mispredict_next_pc;
    assign led[9]     = pred_hit;
    assign led[11:10] = inst_type;
    assign led[13:12] = cfg_mode;
    assign led[14]    = update_led_active;
    assign led[15]    = heartbeat;

    // ========================================================================
    // 6. 4-Digit 7-Segment Display Controller (Time-Multiplexed at ~760Hz)
    // ========================================================================
    // Select value to show on 7-segment display (lower 16 bits of address in hex)
    wire [15:0] display_word = display_mode ? current_pc[15:0] : pred_next_pc[15:0];

    // Decimal point lights up on Digit 3 when showing current PC, off when showing pred_next_pc
    assign dp = display_mode ? 1'b0 : 1'b1;

    // Refresh counter: bits [18:17] select digit at ~763Hz (100MHz / 2^17)
    reg [18:0] refresh_cnt;
    always @(posedge clk or negedge rst_n) begin
        if (!rst_n)
            refresh_cnt <= 19'd0;
        else
            refresh_cnt <= refresh_cnt + 19'd1;
    end

    wire [1:0] digit_sel = refresh_cnt[18:17];

    // Multiplex current 4-bit nibble and anode activation (Active-Low)
    reg [3:0] current_nibble;
    reg [3:0] an_reg;
    always @(*) begin
        case (digit_sel)
            2'b00: begin
                an_reg         = 4'b1110; // Digit 0 (Rightmost)
                current_nibble = display_word[3:0];
            end
            2'b01: begin
                an_reg         = 4'b1101; // Digit 1
                current_nibble = display_word[7:4];
            end
            2'b10: begin
                an_reg         = 4'b1011; // Digit 2
                current_nibble = display_word[11:8];
            end
            2'b11: begin
                an_reg         = 4'b0111; // Digit 3 (Leftmost)
                current_nibble = display_word[15:12];
            end
        endcase
    end
    assign an = an_reg;

    // Hex to 7-Segment Decoder (Cathodes are Active-Low: 0 = Lit, 1 = Off)
    // Segment ordering: seg[0]=A, seg[1]=B, seg[2]=C, seg[3]=D, seg[4]=E, seg[5]=F, seg[6]=G
    reg [6:0] seg_reg;
    always @(*) begin
        case (current_nibble)
            4'h0: seg_reg = 7'b1000000; // 0
            4'h1: seg_reg = 7'b1111001; // 1
            4'h2: seg_reg = 7'b0100100; // 2
            4'h3: seg_reg = 7'b0110000; // 3
            4'h4: seg_reg = 7'b0011001; // 4
            4'h5: seg_reg = 7'b0010010; // 5
            4'h6: seg_reg = 7'b0000010; // 6
            4'h7: seg_reg = 7'b1111000; // 7
            4'h8: seg_reg = 7'b0000000; // 8
            4'h9: seg_reg = 7'b0010000; // 9
            4'hA: seg_reg = 7'b0001000; // A
            4'hB: seg_reg = 7'b0000011; // b
            4'hC: seg_reg = 7'b1000110; // C
            4'hD: seg_reg = 7'b0100001; // d
            4'hE: seg_reg = 7'b0000110; // E
            4'hF: seg_reg = 7'b0001110; // F
            default: seg_reg = 7'b1111111;
        endcase
    end
    assign seg = seg_reg;

endmodule
