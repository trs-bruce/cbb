// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-08-31
// Description  : Parameterized SIMD Integer Runtime-Mode Variable Shift Common Building Block (CBB).
//                ------------------------------------------------------------------------------------------------------
//                [Functional Overview]
//                This module implements a high-throughput, parameterized SIMD (Single Instruction Multiple Data)
//                integer variable shift unit with a RUNTIME shift-mode control. It processes multiple parallel
//                data lanes simultaneously, allowing each SIMD lane to be independently shifted by a dynamic,
//                per-lane runtime shift amount (`shift_amt`), while the shift operation type is selected at
//                runtime by the shared 2-bit `shift_mode` input.
//
//                [Operational Modes]
//                Controlled by the runtime input port `shift_mode`:
//                  - 2'd0 (SHIFT_MODE_SLL) : Variable Logical Left Shift (`<< shift_amt[lane]`), zero-fills LSBs.
//                  - 2'd1 (SHIFT_MODE_SRL) : Variable Logical Right Shift (`>> shift_amt[lane]`), zero-fills MSBs.
//                  - 2'd2 (SHIFT_MODE_SRA) : Variable Arithmetic Right Shift (`>>> shift_amt[lane]`), sign-extends
//                                             MSBs using `$signed()` cast for 2's complement negative numbers.
//                  - 2'd3 / other          : Output forced to all zeros (safe default for reserved encodings).
//
//                [Architectural & Circuit Principles]
//                  1. Runtime Mode Mux: The mode is a dynamic 2-bit control signal; each lane instantiates a
//                     4-to-1 MUX (three barrel-shifter datapaths + zero default), so a single instance serves
//                     SLL/SRL/SRA without re-instantiation.
//                  2. Per-Lane Dynamic Shifting: Each lane's log barrel shifter is driven by its own AMT_WIDTH
//                     slice of the packedd `shift_amt` bus, enabling per-lane variable shifts in parallel.
//                  3. Dual Vector Slicing: `din` is sliced by LANE_NUM*DATA_WIDTH and `shift_amt` by
//                     LANE_NUM*AMT_WIDTH — per-lane widths are explicit user parameters.
//                  4. Pure Combinational CBB: Pure combinational datapath with zero sequential delay.
//                  5. Industrial Standard Compliance: Strictly complies with R-Rules (mandatory) and G-Guidelines.
// =====================================================================================================================
`ifndef CBB_SIMD_INT_VAR_SHIFT_V
`define CBB_SIMD_INT_VAR_SHIFT_V

module CBB_SIMD_INT_VAR_SHIFT
  #(
   parameter LANE_NUM                            = 4,                          // Number of parallel SIMD data lanes
   parameter DATA_WIDTH                          = 16,                         // Data bit width per SIMD lane
   parameter AMT_WIDTH                           = 4                           // Shift amount bit width per lane
   )
   (
   // SIMD Packed Vector Interface (Grouped per CODE-SIG03)
   input  wire     [1:0]                         shift_mode,                   // Runtime shift mode (0:SLL, 1:SRL, 2:SRA, else:zero)
   input  wire     [LANE_NUM*DATA_WIDTH-1:0]     din,                          // Input packed SIMD data vector bus
   input  wire     [LANE_NUM*AMT_WIDTH-1:0]      shift_amt,                    // Input packed shift amount bus
   output wire     [LANE_NUM*DATA_WIDTH-1:0]     dout                          // Output packed SIMD data vector bus
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter Declarations (Col 1 for localparam, = at Col 50, Comments at Col 80)
// ---------------------------------------------------------------------------------------------------------------------
localparam SHIFT_MODE_SLL                        = 2'd0;                       // Mode 0: Shift Left Logical (SLL)
localparam SHIFT_MODE_SRL                        = 2'd1;                       // Mode 1: Shift Right Logical (SRL)
localparam SHIFT_MODE_SRA                        = 2'd2;                       // Mode 2: Shift Right Arithmetic (SRA)

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals & Generate Variable Declarations (CODE-SIG04, CODE-LOP03)
// ---------------------------------------------------------------------------------------------------------------------
genvar                                           lane_idx;                     // Loop index for SIMD lane elaboration

// ---------------------------------------------------------------------------------------------------------------------
// Combinational Variable SIMD Shifter Logic (Per-Lane Runtime Mode Mux)
// Principle: Each lane extracts its DATA_WIDTH data slice and its AMT_WIDTH shift-amount slice. The three
//            candidate results (SLL / SRL / SRA with $signed cast) are produced in parallel and selected by the
//            runtime 2-bit `shift_mode`; the reserved encoding forces all-zero (defensive safe state, replacing
//            the former compile-time default generate branch).
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (lane_idx = 0; lane_idx < LANE_NUM; lane_idx = lane_idx + 1)
  begin : LANES_LOOP
    wire [DATA_WIDTH-1:0]                        lane_din;                     // Per-lane input data slice
    wire [AMT_WIDTH-1:0]                         lane_amt;                     // Per-lane shift amount slice
    wire [DATA_WIDTH-1:0]                        lane_sll;                     // Per-lane SLL result (barrel shift)
    wire [DATA_WIDTH-1:0]                        lane_srl;                     // Per-lane SRL result (barrel shift)
    wire [DATA_WIDTH-1:0]                        lane_sra;                     // Per-lane SRA result (sign-extended)

    assign lane_din = din[lane_idx*DATA_WIDTH +: DATA_WIDTH];
    assign lane_amt = shift_amt[lane_idx*AMT_WIDTH +: AMT_WIDTH];

    assign lane_sll = lane_din  << lane_amt;
    assign lane_srl = lane_din  >> lane_amt;
    assign lane_sra = $signed(lane_din) >>> lane_amt;

    assign dout[lane_idx*DATA_WIDTH +: DATA_WIDTH]
             = (shift_mode == SHIFT_MODE_SLL) ? lane_sll
             : (shift_mode == SHIFT_MODE_SRL) ? lane_srl
             : (shift_mode == SHIFT_MODE_SRA) ? lane_sra
             :                                  {DATA_WIDTH{1'b0}};
  end
endgenerate

endmodule
`endif
// =====================================================================================================================
// Modified history
// =====================================================================================================================
// 2026-08-31 : Initial release refactored to standard RTL coding guidelines with CODE-SIG06G explicit port types.
// 2026-09-01 : CBB Team - Expanded functional description, architecture docs, and in-depth principle comments.
// 2026-09-15 : CBB Team - SHIFT_MODE compile-time parameter converted to runtime 2-bit input port `shift_mode`;
//              generate-case elision replaced by per-lane runtime mode MUX with zero-output safe default.
// 2026-09-15 : CBB Team - Reverted SHIFT_AMT_BUS_WIDTH experiment: AMT_WIDTH restored as an explicit per-lane
//              user parameter, shift_amt bus sized as LANE_NUM*AMT_WIDTH.
