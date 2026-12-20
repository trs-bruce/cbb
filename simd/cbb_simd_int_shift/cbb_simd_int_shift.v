// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-08-31
// Description  : Parameterized SIMD Integer Runtime-Mode Constant Shift Common Building Block (CBB).
//                ------------------------------------------------------------------------------------------------------
//                [Functional Overview]
//                This module implements a high-throughput, parameterized SIMD (Single Instruction Multiple Data)
//                integer shift unit with a RUNTIME shift-mode control. It processes multiple parallel data lanes
//                simultaneously, applying a fixed, compile-time configurable shift value (`SHIFT_VAL`) across all
//                lanes, while the shift operation type is selected at runtime by the 2-bit `shift_mode` input.
//
//                [Operational Modes]
//                Controlled by the runtime input port `shift_mode`:
//                  - 2'd0 (SHIFT_MODE_SLL) : Logical Left Shift (`<< SHIFT_VAL`), zero-fills LSBs.
//                  - 2'd1 (SHIFT_MODE_SRL) : Logical Right Shift (`>> SHIFT_VAL`), zero-fills MSBs.
//                  - 2'd2 (SHIFT_MODE_SRA) : Arithmetic Right Shift (`>>> SHIFT_VAL`), sign-extends MSBs using
//                                             `$signed()` cast for 2's complement negative numbers.
//                  - 2'd3 / other          : Output forced to all zeros (safe default for reserved encodings).
//
//                [Architectural & Circuit Principles]
//                  1. Runtime Mode Mux: Unlike the previous compile-time generate-elision style, the mode is now a
//                     dynamic control signal. Each lane instantiates a 4-to-1 MUX (three shift datapaths + zero
//                     default), allowing a single instance to serve SLL/SRL/SRA without re-instantiation.
//                  2. Compile-time Shift Amount: `SHIFT_VAL` remains a static parameter, so each of the three shift
//                     datapaths is still pure wire-shift (zero logic gates); only the mode MUX adds real logic.
//                  3. Vectorized SIMD Slicing: Employs Verilog-2001 part-select operator `[base +: width]` to
//                     cleanly index individual lane segments from the packed SIMD input/output data buses.
//                  4. Pure Combinational CBB: Zero-sequential-delay combinational datapath with no internal
//                     states, facilitating seamless integration into pipelined execution stages.
//                  5. Industrial Standard Compliance: Strictly complies with R-Rules (mandatory) and G-Guidelines.
// =====================================================================================================================
`ifndef CBB_SIMD_INT_SHIFT_V
`define CBB_SIMD_INT_SHIFT_V

module CBB_SIMD_INT_SHIFT
  #(
   parameter LANE_NUM                            = 4,                          // Number of parallel SIMD data lanes
   parameter DATA_WIDTH                          = 16,                         // Data bit width per SIMD lane
   parameter SHIFT_VAL                           = 2                           // Constant shift distance per lane
   )
   (
   // SIMD Packed Vector Interface (Grouped per CODE-SIG03)
   input  wire     [1:0]                         shift_mode,                   // Runtime shift mode (0:SLL, 1:SRL, 2:SRA, else:zero)
   input  wire     [LANE_NUM*DATA_WIDTH-1:0]     din,                          // Input packed SIMD data vector bus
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
// Combinational SIMD Shifter Logic (Per-Lane Runtime Mode Mux)
// Principle: `SHIFT_VAL` is a static elaboration-time constant, so lane_sll/lane_srl/lane_sra are pure wire
//            shifts (zero gate cost). The runtime 2-bit `shift_mode` selects one of the three datapaths via a
//            4-to-1 MUX; the reserved encoding forces all-zero (defensive safe state, replacing the former
//            compile-time default generate branch).
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (lane_idx = 0; lane_idx < LANE_NUM; lane_idx = lane_idx + 1)
  begin : LANES_LOOP
    wire [DATA_WIDTH-1:0]                        lane_din;                     // Per-lane input data slice
    wire [DATA_WIDTH-1:0]                        lane_sll;                     // Per-lane SLL result (wire shift)
    wire [DATA_WIDTH-1:0]                        lane_srl;                     // Per-lane SRL result (wire shift)
    wire [DATA_WIDTH-1:0]                        lane_sra;                     // Per-lane SRA result (sign-extended)

    assign lane_din = din[lane_idx*DATA_WIDTH +: DATA_WIDTH];
    assign lane_sll = lane_din  << SHIFT_VAL;
    assign lane_srl = lane_din  >> SHIFT_VAL;
    assign lane_sra = $signed(lane_din) >>> SHIFT_VAL;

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
//              generate-case static elision replaced by per-lane runtime mode MUX with zero-output safe default.
