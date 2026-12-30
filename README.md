# Runtime-Configurable 3×3 Convolution Accelerator

This Verilog accelerator uses an **8×8 output-stationary systolic array** for 3×3 convolution. For each layer, load the inputs and weights, then set the input height and width, input channels (`CIN`), and output channels (`COUT`) at runtime. You can run consecutive layers with different shapes without resetting or recompiling the design.

## ASIC Design Flow

<p align="center">
  <img src="docs/floorplan.svg" width="680" alt="Conceptual floorplan of the convolution accelerator">
</p>

| Parameter | Specification |
| --- | --- |
| Process | 16 nm FinFET |
| Chip clock period | 2.8 ns |
| Gate count (post-synthesis) | ≈ 90.84 kGE (NAND2, excluding SRAM and I/O pads) |
| Signal pins | 11 (5 inputs, 6 outputs) |
| Design environment | Remote Linux server |
| RTL simulation & waveform analysis | Synopsys VCS & Verdi |
| Logic synthesis | Synopsys Design Compiler (DC) |
| Place and route | Cadence Innovus |
| Gate-level simulation | Synopsys VCS with pre-layout and post-layout SDF |

## Local RTL Simulation

使用 Python 3 和 Icarus Verilog 在本機執行 RTL 功能模擬。請先確認終端機能執行 `iverilog` 和 `vvp`。Python 腳本只使用標準函式庫。

在專案根目錄執行以下指令。若系統使用 `python3`，請把指令中的 `python` 換成 `python3`。

```sh
python scripts/run_sim.py
python scripts/run_serial.py
python scripts/run_serial.py --max
```

| 指令 | 測試內容 | 預期輸出筆數 |
| --- | --- | ---: |
| `run_sim.py` | 檢查資料對齊、非法設定，以及連續執行 14 層卷積的結果 | 32,000 |
| `run_serial.py` | 測試串列傳輸、重設、重新啟動、非法指令，以及接收端暫停時的行為 | 218 |
| `run_serial.py --max` | 執行上述串列測試，並加入硬體支援的最大尺寸卷積層 | 29,018 |

[Python 參考模型](scripts/generate_golden.py) 直接計算每個輸出值，測試平台再逐筆核對 RTL 的結果與座標。測資、模擬執行檔和紀錄會產生在 `build/`。核心測試全部通過時，最後會看到 `PASS runs=14 comparisons=32000`。

## Hardware Specifications

| Parameter | Specification |
| --- | --- |
| Operation | Standard 3×3 convolution with stride 1, no padding and no kernel flip |
| PE array | 8×8, output-stationary dataflow |
| Input height and width | 3–32 each, independently configurable |
| Input and output channels | `CIN` 1–16, `COUT` 1–32 |
| Data types | Signed INT8 inputs and weights, signed INT32 accumulators and outputs |
| Output shape | `(H - 2) × (W - 2) × COUT` |
| On-chip memory | 12 single-port SRAM banks |

## Simulation Scope

This repository includes the files needed for RTL functional simulation. It excludes process libraries, physical SRAM models, gate-level netlists, and SDF files.
