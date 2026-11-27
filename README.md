# Branch Prediction using 2-Bit Counters, BTB, and RAS

A Verilog implementation and architectural evaluation of an integrated dynamic branch prediction subsystem featuring a **2-Bit Saturating Counter Branch History Table (BHT)**, a **Branch Target Buffer (BTB)** with tag checking, and a **Return Address Stack (RAS)** with safe boundary handling.

---

## 📌 Features

- **2-bit Saturating Counter Predictor (BHT):**
  - Configurable 16-entry direct-mapped table indexed via PC bits `pc[5:2]`.
  - 4-state saturating FSM: Strongly Not Taken (`00`), Weakly Not Taken (`01`), Weakly Taken (`10`), Strongly Taken (`11`).
  - Hysteresis mechanism prevents anomalous single-outcome mispredictions on loop exits.
- **Branch Target Buffer (BTB):**
  - Configurable 16-entry cache storing `valid`, 26-bit PC `tag`, and 32-bit `target_pc`.
  - Full tag checking to detect and handle index collisions.
- **Return Address Stack (RAS):**
  - Configurable 8-depth LIFO hardware stack.
  - Zero-cycle combinational return address prediction (`tos_pc`).
  - Underflow and overflow protection flags (`empty`, `full`).
- **Integrated Top-Level Predictor:**
  - Supports conditional branches, direct unconditional jumps, subroutine calls, and subroutine returns.
  - 4 dynamic configuration modes:
    1. Static Always Not-Taken Baseline
    2. 2-bit BHT Only
    3. 2-bit BHT + BTB
    4. Full Predictor (BHT + BTB + RAS)

---

## 📁 Repository Structure

```
coa_project/
├── BranchPrediction/
│   ├── rtl/
│   │   ├── bht.v               # 2-bit Branch History Table
│   │   ├── btb.v               # Branch Target Buffer with tag checking
│   │   ├── ras.v               # Return Address Stack (LIFO)
│   │   └── branch_predictor.v  # Integrated top-level module
│   ├── testbench/
│   │   └── tb_branch_predictor.v # Self-checking testbench (14 unit tests + 100-trace benchmark)
│   ├── results/
│   │   ├── simulation.vcd       # Simulation waveform dump
│   │   ├── simulation.gtkw      # Pre-configured GTKWave session file
│   │   └── simulation_results.txt # Automated benchmark results log
│   └── explain.md              # In-depth architectural documentation
├── explain.md                  # Comprehensive architectural guide
├── README.md                   # Project overview & quick start
└── .gitignore
```

---

## 🚀 Quick Start

### Prerequisites
- **Icarus Verilog (`iverilog`, `vvp`)**: v10.0 or later
- **GTKWave**: for waveform inspection

On Arch Linux / Manjaro:
```bash
sudo pacman -S iverilog gtkwave
```

On Ubuntu / Debian:
```bash
sudo apt install iverilog gtkwave
```

### 1. Compile the Design
```bash
cd BranchPrediction
iverilog -Wall -g2012 -o sim_branch_predictor.vvp \
  rtl/bht.v rtl/btb.v rtl/ras.v rtl/branch_predictor.v testbench/tb_branch_predictor.v
```

### 2. Run Simulation
```bash
vvp sim_branch_predictor.vvp
```

### 3. Inspect Waveforms in GTKWave
```bash
gtkwave results/simulation.vcd results/simulation.gtkw
```

---

## 📊 Measured Benchmark Results

A standardized 100-instruction trace was simulated through all 4 configurations with an illustrative **3-cycle misprediction penalty**:

```
========================================================================================================================
                                  BRANCH PREDICTION ACCURACY AND PENALTY COMPARISON TABLE                               
========================================================================================================================
Metric                               | 1. Baseline (NT) | 2. BHT Only      | 3. BHT + BTB     | 4. Full (+RAS)  
-------------------------------------+------------------+------------------+------------------+------------------
Total Conditional Branches           |               72 |               72 |               72 |               72
Correct Direction Predictions        |               24 |               49 |               49 |               49
Incorrect Direction Predictions      |               48 |               23 |               23 |               23
Direction Prediction Accuracy        |           33.33% |           68.06% |           68.06% |           68.06%
-------------------------------------+------------------+------------------+------------------+------------------
BTB Hits                             |              N/A |              N/A |               69 |               64
BTB Misses                           |              N/A |              N/A |               31 |               25
RAS Hits                             |              N/A |              N/A |              N/A |               11
RAS Misses                           |              N/A |              N/A |              N/A |                0
-------------------------------------+------------------+------------------+------------------+------------------
Total Branch Instructions            |              100 |              100 |              100 |              100
Correct Next-PC Predictions          |               24 |               24 |               55 |               64
Incorrect Next-PC Predictions        |               76 |               76 |               45 |               36
Overall Next-PC Prediction Accuracy  |           24.00% |           24.00% |           55.00% |           64.00%
-------------------------------------+------------------+------------------+------------------+------------------
Total Next-PC Mispredictions         |               76 |               76 |               45 |               36
Mispred Penalty (Clock Cycles)       |              228 |              228 |              135 |              108
Penalty Reduction vs Baseline        |            0.00% |            0.00% |           40.79% |           52.63%
Effective Execution Cycles           |              328 |              328 |              235 |              208
Execution Speedup vs Baseline        |            1.00x |            1.00x |            1.40x |            1.58x
========================================================================================================================
```

---

## 📖 In-Depth Documentation
For detailed computer architecture theory, code walkthroughs, and design decisions, refer to [**`explain.md`**](explain.md).
