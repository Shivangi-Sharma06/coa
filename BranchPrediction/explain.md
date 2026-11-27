# Complete Architecture & Implementation Guide: Branch Prediction with 2-bit BHT, BTB, and RAS

---

## 1. Executive Summary & Problem Formulation

In modern pipelined microprocessors, high performance depends on maintaining an uninterrupted instruction fetch stream. However, **control instructions** (conditional branches, unconditional jumps, subroutine calls, and returns) disrupt this stream by introducing control hazards. When a branch instruction is fetched at the Fetch stage ($IF$), the processor cannot know whether the branch is taken or what its target address is until the branch condition and target are evaluated in later pipeline stages (e.g., Decode $ID$, Execute $EX$, or Writeback $WB$).

If the processor stalls until resolution, pipeline bubbles are introduced. For an illustrative pipeline with a **3-cycle misprediction penalty**, every mispredicted branch wastes 3 clock cycles of execution time.

To eliminate these bubbles, modern processors implement **Dynamic Speculative Branch Prediction**. This project implements and integrates the three foundational hardware structures of modern branch prediction:

1. **Branch History Table (BHT):** A table of 2-bit saturating counters predicting branch *direction* (Taken vs. Not Taken).
2. **Branch Target Buffer (BTB):** A cache of branch *target addresses* with tag matching to predict where taken branches and direct jumps jump to.
3. **Return Address Stack (RAS):** A specialized Last-In-First-Out (LIFO) stack to predict *return addresses* for function calls and returns.

---

## 2. Core Architectural Components

### A. Two-Bit Saturating Counter Predictor (BHT)

#### The Limitation of 1-Bit Counters
A single-bit predictor flips its prediction whenever a branch changes behavior. In a loop executed $N$ times:
- On loop entry, it might mispredict.
- During loop iterations, it predicts taken correctly.
- On loop exit (the $N$-th iteration), the branch is not taken $\rightarrow$ **Misprediction 1**.
- When the loop is re-entered, the 1-bit counter still remembers "Not Taken", predicting not taken on the first iteration $\rightarrow$ **Misprediction 2**.
Thus, a 1-bit predictor incurs **two mispredictions per loop execution**.

#### The 2-Bit Saturating Counter Solution (Hysteresis)
A 2-bit counter requires **two consecutive opposing outcomes** to switch its prediction. This architectural hysteresis prevents a single anomalous branch outcome (such as a loop exit) from prematurely inverting the predictor's state.

The four states are:
- `2'b00` (**SNT - Strongly Not Taken**): MSB = 0 $\rightarrow$ Predict **Not Taken**.
- `2'b01` (**WNT - Weakly Not Taken**): MSB = 0 $\rightarrow$ Predict **Not Taken** *(Reset Initialization State)*.
- `2'b10` (**WT - Weakly Taken**): MSB = 1 $\rightarrow$ Predict **Taken**.
- `2'b11` (**ST - Strongly Taken**): MSB = 1 $\rightarrow$ Predict **Taken**.

#### State Transition Logic
```
          Taken                      Taken                      Taken
       +--------->                +--------->                +--------->
       |         |                |         |                |         |
     +----+    +----+           +----+    +----+           +----+    +----+
     |    |    |    |           |    |    |    |           |    |    |    |
     | 00 |    | 01 |           | 01 |    | 10 |           | 10 |    | 11 |
(SNT)|    |    |    |(WNT) (WNT)|    |    |    |(WT)   (WT)|    |    |    |(ST)
     +----+    +----+           +----+    +----+           +----+    +----+
       ^         |                ^         |                ^         |
       |         |                |         |                |         |
       +---------+                +---------+                +---------+
        Not Taken                  Not Taken                  Not Taken
```
- Counters **saturate** at `00` (decrementing when Not Taken stops at `00`) and at `11` (incrementing when Taken stops at `11`).
- The BHT is direct-mapped and indexed using PC word-aligned bits:
  $$\text{Index} = \text{PC}[5:2]$$
  Since 32-bit instructions are 4-byte aligned, $\text{PC}[1:0]$ is always `2'b00`.

---

### B. Branch Target Buffer (BTB)

#### Why Direction Prediction Alone is Insufficient
Predicting that a conditional branch is "Taken" is only half the battle. If the processor does not know the **target address**, it still cannot fetch the target instruction on the next clock cycle and must stall or guess sequential fallthrough (`PC + 4`).

#### BTB Organization
The BTB functions as a dedicated cache for branch target addresses:
- **Index:** $\text{PC}[\text{INDEX\_BITS}+1 : 2]$ (Bits `[5:2]` for 16 entries).
- **Tag:** $\text{PC}[31 : \text{INDEX\_BITS}+2]$ (Bits `[31:6]` = 26 bits for 16 entries).
- **Valid Bit:** Indicates if the entry holds valid branch metadata.
- **Target Address:** 32-bit target address (`target_pc`).

#### Tag Collision Handling
When two distinct branch addresses map to the same BTB index:
$$\text{Branch}_1 = \text{0x00001008} \rightarrow \text{Index} = 2, \text{ Tag} = \text{0x000040}$$
$$\text{Branch}_2 = \text{0x00002008} \rightarrow \text{Index} = 2, \text{ Tag} = \text{0x000080}$$
Because the tags differ, a lookup for $\text{Branch}_2$ detects a tag mismatch and reports a **BTB Miss**, preventing execution of an incorrect instruction target. When $\text{Branch}_2$ resolves, it updates the entry with its own tag and target.

---

### C. Return Address Stack (RAS)

#### The Multi-Caller Subroutine Problem
Consider a common utility function `printf()` or `math_sqrt()` called from three different locations:
1. `main()` at `0x1000` calls `func()` $\rightarrow$ Expected return: `0x1004`
2. `process()` at `0x2000` calls `func()` $\rightarrow$ Expected return: `0x2004`
3. `handle()` at `0x3000` calls `func()` $\rightarrow$ Expected return: `0x3004`

Inside `func()`, the return instruction (`RET`) is located at a single static address (e.g., `0x4080`).
If a BTB is used to predict the return target, it can only store **one** target for `0x4080`. Whoever called it last overwrites the entry. When another caller executes `func()`, the BTB predicts the wrong return address, causing guaranteed mispredictions!

#### The Hardware RAS Mechanism
- When a **Function Call** (`BR_CALL`) executes: The return address ($\text{PC} + 4$) is **pushed** onto the RAS.
- When a **Function Return** (`BR_RET`) is fetched: The top-of-stack (`tos_pc`) is read combinationally to predict the return address, and synchronously **popped** on resolution.
- **LIFO Semantics:** Naturally handles deeply nested calls ($A \rightarrow B \rightarrow C \rightarrow C_{\text{ret}} \rightarrow B_{\text{ret}} \rightarrow A_{\text{ret}}$).
- **Boundary Safeguards:**
  - **Empty Stack:** When `empty` is high, popping does not underflow below 0; next-PC safely falls back to sequential `PC + 4` and reports a miss.
  - **Full Stack:** When `full` is high (`count == DEPTH`), pushing does not corrupt pointers or overflow memory; existing return addresses are preserved.

---

## 3. Top-Level Integration & Prediction Pipeline

The integrated `branch_predictor` module unifies the three structures:

```
                           +------------------------+
                           |       Branch PC        |
                           +------------------------+
                               |        |        |
             PC[5:2]           |        |        | PC[31:0]
                +--------------+        |        +--------------------+
                |                       |                             |
                v                       v                             v
       +-----------------+     +-----------------+          +--------------------+
       |   2-bit BHT     |     |   Direct BTB    |          |    Hardware RAS    |
       |  (16 entries)   |     |  (16 entries)   |          |    (8 entries)     |
       +-----------------+     +-----------------+          +--------------------+
                |                       |                             |
                | bht_pred_taken        | btb_target, btb_hit         | ras_tos, !empty
                v                       v                             v
       +-------------------------------------------------------------------------+
       |                   NEXT-PC PREDICTION MULTIPLEXER                        |
       |                                                                         |
       | COND:  pred_taken = bht_taken                                           |
       |        pred_next_pc = (pred_taken && btb_hit) ? btb_target : (PC + 4)   |
       |                                                                         |
       | JUMP:  pred_taken = 1'b1; pred_next_pc = btb_hit ? btb_target : (PC + 4)|
       | CALL:  pred_taken = 1'b1; pred_next_pc = btb_hit ? btb_target : (PC + 4)|
       |        (Resolution pushes PC + 4 to RAS)                                |
       |                                                                         |
       | RET:   pred_taken = 1'b1; pred_next_pc = !empty  ? ras_tos    : (PC + 4)|
       |        (Resolution pops RAS)                                            |
       +-------------------------------------------------------------------------+
                                        |
                                        v
                            +-----------------------+
                            |     pred_next_pc      |
                            +-----------------------+
```

---

## 4. Codebase Walkthrough

### 1. `bht.v`
- **Module Interface:**
  - Inputs: `clk`, `rst_n`, `pc[31:0]`, `update_en`, `update_pc[31:0]`, `actual_taken`.
  - Outputs: `predict_taken`, `counter_state[1:0]`.
- **Indexing:** `lookup_idx = pc[INDEX_BITS+1 : 2]`, `update_idx = update_pc[INDEX_BITS+1 : 2]`.
- **Lookup:** Purely combinational. `assign predict_taken = bht_mem[lookup_idx][1];`.
- **Update:** Synchronous on `posedge clk`. A clean `case` statement increments on `actual_taken == 1` (saturating at `ST`) and decrements on `actual_taken == 0` (saturating at `SNT`).
- **Reset:** Loops across all entries and sets them to `WNT` (`2'b01`).

### 2. `btb.v`
- **Module Interface:**
  - Inputs: `clk`, `rst_n`, `pc[31:0]`, `update_en`, `update_pc[31:0]`, `update_target[31:0]`.
  - Outputs: `hit`, `target_pc[31:0]`.
- **Tag Derivation:** `TAG_BITS = 32 - INDEX_BITS - 2` (26 bits for 16 entries).
- **Lookup:** Checks both `valid_mem[lookup_idx]` and `tag_mem[lookup_idx] == lookup_tag`.
- **Update:** On `update_en`, writes `valid_mem <= 1`, stores `update_tag`, and stores `update_target`.
- **Collision Protection:** Tag comparison strictly guards against index collisions.

### 3. `ras.v`
- **Module Interface:**
  - Inputs: `clk`, `rst_n`, `push`, `push_data[31:0]`, `pop`.
  - Outputs: `tos_pc[31:0]`, `empty`, `full`.
- **Pointers:** `sp` points to the next available write slot; `count` tracks item count ($0$ to $\text{DEPTH}$).
- **Top of Stack Index:** `tos_idx = (sp == 0) ? (DEPTH - 1) : (sp - 1'b1)`.
- **Simultaneous Push & Pop:** Supported safely by replacing the current top of stack without modifying `count` or `sp`.
- **Underflow & Overflow Safeguards:** Pop on empty is ignored; push on full saturates without corrupting memory or pointer indices.

### 4. `branch_predictor.v`
- Integrates instances of `bht`, `btb`, and `ras`.
- Decodes instruction types: `BR_COND` (`00`), `BR_JUMP` (`01`), `BR_CALL` (`10`), `BR_RET` (`11`).
- Dynamically operates in 4 modes selected via `cfg_mode[1:0]`:
  - `2'b00`: Baseline Always Not-Taken.
  - `2'b01`: 2-bit BHT Only.
  - `2'b10`: 2-bit BHT + BTB.
  - `2'b11`: Full Integration (BHT + BTB + RAS).
- Ensures correct decoupling: When a conditional branch is predicted Not-Taken, `pred_hit` is 0 and `pred_next_pc` is `seq_pc = pc + 4`.

### 5. `tb_branch_predictor.v`
- **Self-Checking Testbench:** Executes two rigorous test phases:
  - **Phase 1:** 14 unit test cases with hardware assertions checking `pred_taken`, `pred_next_pc`, `bht_state`, `btb_hit`, `ras_hit`, `ras_empty`, and `ras_full`.
  - **Phase 2:** 100-instruction benchmark workload executed identically across all four configurations.
- **Waveform & Logging Automation:** Automatically detects working directory, dumps full waveform to `simulation.vcd`, and outputs structured reports to terminal and `simulation_results.txt`.

---

## 5. Verification: 14 Functional Test Cases Summary

Every required functional requirement was verified using self-checking assertions:

| # | Test Case Description | Verified Behavior & Assertions | Status |
|---|---|---|:---:|
| **1** | Conditional Branch Always Taken | Counter transitions WNT (`01`) $\rightarrow$ WT (`10`) $\rightarrow$ ST (`11`) and saturates; BTB installs target; Next-PC matches. | **PASS** |
| **2** | Conditional Branch Always Not Taken | Counter transitions WNT (`01`) $\rightarrow$ SNT (`00`) and saturates; Next-PC predicts sequential `PC + 4`. | **PASS** |
| **3** | Repeated Loop Branches | 4 taken loop iterations train counter to ST (`11`); 5th iteration (exit) mispredicts and recovers counter to WT (`10`). | **PASS** |
| **4** | Alternating Taken / Not-Taken | Counter toggles back and forth between WNT (`01`) and WT (`10`) without getting stuck in saturated states. | **PASS** |
| **5** | Multiple Independent Addresses | 3 distinct branch PCs verify that BHT and BTB entries do not cross-corrupt or interfere. | **PASS** |
| **6** | BTB Hit and Miss | New unencountered PC reports BTB miss (`btb_hit = 0`); after installation, reports BTB hit with target. | **PASS** |
| **7** | BTB Target Address Updates | Branch target changes from `0x6000` to `0x7500`; BTB successfully updates target in-place. | **PASS** |
| **8** | BTB Index Collision & Tag Check | Two PCs sharing index 2 but having different tags are tested; tag checking prevents false hits; eviction tested. | **PASS** |
| **9** | Subroutine Call & Return | CALL pushes `PC + 4` (`0x2004`) to RAS; RET looks up RAS, hits `0x2004`, and pops stack to empty. | **PASS** |
| **10** | Nested Subroutine Calls & Returns | 3 levels of nested function calls ($F_1 \rightarrow F_2 \rightarrow F_3$); returns unwind in strict LIFO order with 100% accuracy. | **PASS** |
| **11** | RAS Empty Condition | Return evaluated on reset (empty stack); safely falls back to `PC + 4`; pop causes no underflow. | **PASS** |
| **12** | RAS Full Condition | Stack depth = 8; 8 calls fill stack (`ras_full = 1`); 9th call is safely handled; all 8 entries pop in LIFO order. | **PASS** |
| **13** | Correct Prediction | Trained conditional branch predicts Taken to target address; verified matching actual resolution. | **PASS** |
| **14** | Incorrect Prediction | Trained branch predicts Not Taken; actual execution is Taken; verifies misprediction detection & counter update. | **PASS** |

---

## 6. Performance Evaluation & Comparative Analysis

### Benchmark Workload Composition
The standardized test trace consists of 100 instructions reflecting realistic code patterns:
- **Conditional Branches (`BR_COND`):** 72 (72.0%) — tight loops, nested loops, biased branches, alternating branches.
- **Unconditional Direct Jumps (`BR_JUMP`):** 6 (6.0%) — unconditional loop jumps and forward jumps.
- **Subroutine Calls (`BR_CALL`):** 11 (11.0%) — single calls, shared library functions, and deep nested calls.
- **Subroutine Returns (`BR_RET`):** 11 (11.0%) — returns from multiple call sites and nested routines.

### Measured Simulation Results

$$\text{Direction Accuracy} = \frac{\text{Correct Direction Predictions}}{\text{Total Conditional Branches}} \times 100$$
$$\text{Next-PC Accuracy} = \frac{\text{Correct Next-PC Predictions}}{\text{Total Branch Instructions}} \times 100$$
$$\text{Misprediction Penalty} = \text{Total Next-PC Mispredictions} \times 3\text{ cycles}$$

| Metric | 1. Baseline (NT) | 2. 2-bit BHT Only | 3. 2-bit BHT + BTB | 4. Full (+RAS) |
|---|:---:|:---:|:---:|:---:|
| **Total Conditional Branches** | 72 | 72 | 72 | 72 |
| **Correct Direction Predictions** | 24 | 49 | 49 | 49 |
| **Incorrect Direction Predictions** | 48 | 23 | 23 | 23 |
| **Direction Prediction Accuracy** | **33.33%** | **68.06%** | **68.06%** | **68.06%** |
| **BTB Hits** | N/A | N/A | 69 | 64 |
| **BTB Misses** | N/A | N/A | 31 | 25 |
| **RAS Hits** | N/A | N/A | N/A | 11 |
| **RAS Misses** | N/A | N/A | N/A | 0 |
| **Total Branch Instructions** | 100 | 100 | 100 | 100 |
| **Correct Next-PC Predictions** | 24 | 24 | 55 | 64 |
| **Incorrect Next-PC Predictions** | 76 | 76 | 45 | 36 |
| **Overall Next-PC Prediction Accuracy** | **24.00%** | **24.00%** | **55.00%** | **64.00%** |
| **Total Next-PC Mispredictions** | 76 | 76 | 45 | 36 |
| **Misprediction Penalty (Clock Cycles)** | **228 cycles** | **228 cycles** | **135 cycles** | **108 cycles** |
| **Penalty Reduction vs Baseline** | **0.00%** | **0.00%** | **40.79%** | **52.63%** |
| **Effective Execution Cycles (100 insts)** | 328 | 328 | 235 | 208 |
| **Execution Speedup vs Baseline** | **1.00x** | **1.00x** | **1.40x** | **1.58x** |

### Key Architectural Takeaways

1. **Direction Accuracy vs. Next-PC Accuracy:**
   - 2-bit BHT increases conditional branch direction accuracy from **33.33% to 68.06%**.
   - However, without a BTB (Configuration 2), **Next-PC accuracy remains at 24.00%**. Predicting that a branch is taken without knowing its target address forces the processor to guess sequential `PC + 4`, resulting in a target misprediction on every taken branch.
2. **Impact of the BTB:**
   - Adding a BTB (Configuration 3) caches branch target addresses, jumping Next-PC accuracy from **24.00% to 55.00%** and reducing misprediction penalty cycles from **228 to 135 cycles (40.79% reduction)**.
3. **Impact of the RAS:**
   - Adding the RAS (Configuration 4) provides a **100% hit rate (11/11)** on subroutine returns.
   - For functions invoked from multiple call sites, the BTB mispredicts returns because a single BTB entry cannot represent multiple distinct return sites. The RAS solves this via LIFO tracking, raising Next-PC accuracy to **64.00%** and cutting penalty cycles down to **108 cycles (52.63% reduction vs. baseline)**, achieving a **1.58x speedup**.

---

## 7. What Was Improved & Refined in the Codebase

1. **Comment Optimization & Documentation Integrity:**
   - Cleaned up redundant clutter while preserving all standard docstrings, state definitions, and hardware interface descriptions.
2. **Dynamic Working Directory Detection:**
   - Updated `tb_branch_predictor.v` to dynamically inspect the execution path and configure `$dumpfile` and `$fopen` seamlessly whether executed from the project root (`coa_project/`) or the subfolder (`BranchPrediction/`).
3. **Workload Profiling & Speedup Analytics:**
   - Added automated instruction breakdown metrics (COND, JUMP, CALL, RET percentages) and relative execution speedup metrics directly into the simulation tables.
4. **Pre-Configured GTKWave Waveform Session:**
   - Built [`simulation.gtkw`](file:///home/shivangi/projects/coa_project/BranchPrediction/results/simulation.gtkw) pre-configured with color groups, hex buses, and digital status bits for immediate inspection in GTKWave.
5. **Interactive Waveform Viewer Artifact:**
   - Generated an inline interactive HTML viewer widget allowing visual inspection of clock cycles, 2-bit counter transitions, and RAS stack operations directly in chat.

---

## 8. Steps & Roadmap to Further Improve this Project

For students, researchers, or engineers looking to extend this project in advanced Computer Architecture courses, here are the concrete next steps:

### Step 1: Upgrade to a 2-Level Adaptive Predictor (Correlation / Global History)
- **Current Limitation:** A 2-bit BHT cannot predict branches whose behavior correlates with preceding branches (e.g., `if (x) ... if (x && y)`).
- **Enhancement:** Implement a **Global History Register (GHR)** of $k$ bits shifted on each branch outcome. Use the GHR (or GHR XOR PC for Gshare) to index a table of $2^k$ 2-bit counters. This typically raises direction accuracy above 85-90%.

### Step 2: Implement a Set-Associative BTB (2-way or 4-way)
- **Current Limitation:** The current BTB is direct-mapped. When two active branch instructions collide on the same index, they repeatedly evict each other (aliasing/thrashing).
- **Enhancement:** Convert the BTB to a 2-way or 4-way set-associative cache with **Least Recently Used (LRU)** replacement policy. This reduces conflict misses by up to 60-80%.

### Step 3: Implement Speculative RAS Repair / Circular RAS
- **Current Limitation:** In deep speculative execution pipelines, an incorrect branch might fetch a false `CALL` or `RET`, corrupting the stack pointer.
- **Enhancement:** Add a **speculative RAS repair mechanism** that checkpoints the stack pointer `sp` and restores it on branch misprediction recovery. Implement circular buffer overwrite on stack overflow so the most recent return addresses (most likely to be executed soon) are never dropped.

### Step 4: Early Branch Target Address Calculation in Decode (BAC)
- **Current Limitation:** When a BTB misses, the processor falls back to sequential `PC + 4` until execution.
- **Enhancement:** Implement a dedicated branch target adder in the Decode stage ($ID$) to compute PC-relative offsets (`PC + sign_ext(offset)`). If the BTB missed but the direction was predicted Taken, the target address is recovered in Decode rather than waiting for Execute, reducing misprediction penalty from 3 cycles to 1 cycle.

### Step 5: Hardware Synthesis & Timing/Area Analysis
- **Current Status:** Verified in functional simulation using Icarus Verilog.
- **Enhancement:** Run RTL synthesis using an open-source synthesis toolchain (e.g., **Yosys** with a standard cell library like SkyWater 130nm) or an FPGA toolchain. Measure total cell count, flip-flop utilization, memory bit count, maximum operating clock frequency ($F_{\text{max}}$), and critical path slack.
