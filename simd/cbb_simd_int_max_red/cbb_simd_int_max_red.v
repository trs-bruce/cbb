// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/09/14
// Description  : SIMD Fixed-Point Vector Maximum Reduction.
//                Pure combinational binary comparator tree that finds the maximum element of a packed SIMD
//                vector into a single scalar.
//                Features:
//                - Binary comparator tree with O(log2 N) depth
//                - Unsigned / signed mode selectable via tc_i
//                - Parameterizable NUM_INPUTS (2 ~ 64) and INPUT_WIDTH (4 ~ 64)
//                - Output width equals INPUT_WIDTH (comparison preserves bit width)
//                - Pure combinational — no clock/reset
//                - Refer to DW_minmax for min/max tree convention
// =====================================================================================================================

`ifndef CBB_SIMD_INT_MAX_RED_V
`define CBB_SIMD_INT_MAX_RED_V

`default_nettype none

module CBB_SIMD_INT_MAX_RED
   #(
    parameter NUM_INPUTS                          = 8,                       // Number of SIMD lanes (2~64)
    parameter INPUT_WIDTH                         = 16                       // Bit width per element (4~64)
    )
    (
    input  wire [NUM_INPUTS*INPUT_WIDTH-1:0]      data_i,                    // Packed SIMD vector (lane0 at LSB)
    input  wire                                   tc_i,                      // 0:unsigned 1:signed
    output wire [INPUT_WIDTH-1:0]                 max_o                      // Maximum value result
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------
localparam NUM_LAYERS                            = $clog2(NUM_INPUTS);       // Binary tree depth
localparam MAX_WIDTH                             = INPUT_WIDTH;              // Output width (same as input)

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals Declarations
// ---------------------------------------------------------------------------------------------------------------------
// Binary comparator tree: tree_elements[layer][index]
//   layer 0              = input elements (directly from data_i)
//   layer 1..NUM_LAYERS  = intermediate max values
//   tree_elements[NUM_LAYERS][0] = final max
wire      [MAX_WIDTH-1:0]                        tree_elements [0:NUM_LAYERS][0:NUM_INPUTS-1];

// ---------------------------------------------------------------------------------------------------------------------
// Elaboration-time Parameter Check
// ---------------------------------------------------------------------------------------------------------------------
generate
  if (NUM_INPUTS < 2) begin : GEN_NUM_INPUTS_MIN_CHECK
    initial
    begin : NUM_INPUTS_MIN_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_MAX_RED: NUM_INPUTS must be >= 2 (got %0d)", NUM_INPUTS);
      $finish;
    end
  end
  else if (NUM_INPUTS > 64) begin : GEN_NUM_INPUTS_MAX_CHECK
    initial
    begin : NUM_INPUTS_MAX_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_MAX_RED: NUM_INPUTS must be <= 64 (got %0d)", NUM_INPUTS);
      $finish;
    end
  end
  if (INPUT_WIDTH < 4) begin : GEN_INPUT_WIDTH_MIN_CHECK
    initial
    begin : INPUT_WIDTH_MIN_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_MAX_RED: INPUT_WIDTH must be >= 4 (got %0d)", INPUT_WIDTH);
      $finish;
    end
  end
  else if (INPUT_WIDTH > 64) begin : GEN_INPUT_WIDTH_MAX_CHECK
    initial
    begin : INPUT_WIDTH_MAX_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_MAX_RED: INPUT_WIDTH must be <= 64 (got %0d)", INPUT_WIDTH);
      $finish;
    end
  end
endgenerate

// =====================================================================================================================
// Layer 0: Unpack input elements directly (no sign/zero extension needed for comparison)
//   DW convention: element i occupies bits [(i+1)*INPUT_WIDTH-1 : i*INPUT_WIDTH]
// =====================================================================================================================
genvar lane;
generate
  for (lane = 0; lane < NUM_INPUTS; lane = lane + 1) begin : UNPACK_LOOP
    assign tree_elements[0][lane] = data_i[(lane+1)*INPUT_WIDTH-1 : lane*INPUT_WIDTH];
  end
endgenerate

// =====================================================================================================================
// Layer 1..NUM_LAYERS: Binary Comparator Tree
//   Each layer pairs adjacent elements, compares them, and passes through any remainder.
//   PREV_CNT = ceil(NUM_INPUTS / 2^(layer-1)): number of elements entering this layer
//   PAIRS    = PREV_CNT / 2: number of pairwise comparisons
//   REM      = PREV_CNT % 2: remainder element (passthrough when odd)
//   Width stays constant (comparison does not change bit width).
// =====================================================================================================================
genvar layer;
generate
  for (layer = 1; layer <= NUM_LAYERS; layer = layer + 1) begin : TREE_LAYER_LOOP
    localparam PREV_CNT = (NUM_INPUTS + (1 << (layer-1)) - 1) >> (layer-1);
    localparam PAIRS    = PREV_CNT >> 1;
    localparam REM      = PREV_CNT & 1;

    // ---- Pairwise comparison: select the maximum ----
    genvar pair;
    for (pair = 0; pair < PAIRS; pair = pair + 1) begin : PAIR_LOOP
      // Signed mode: compare as signed; unsigned mode: compare as unsigned
      assign tree_elements[layer][pair] = (tc_i == 1'b1)
        ? (($signed(tree_elements[layer-1][2*pair]) > $signed(tree_elements[layer-1][2*pair+1]))
           ? tree_elements[layer-1][2*pair]
           : tree_elements[layer-1][2*pair+1])
        : ((tree_elements[layer-1][2*pair] > tree_elements[layer-1][2*pair+1])
           ? tree_elements[layer-1][2*pair]
           : tree_elements[layer-1][2*pair+1]);
    end

    // ---- Remainder passthrough (when PREV_CNT is odd) ----
    if (REM == 1'b1) begin : REM_BRANCH
      assign tree_elements[layer][PAIRS] = tree_elements[layer-1][PREV_CNT-1];
    end
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Output: Final max is the sole element of the last layer
// ---------------------------------------------------------------------------------------------------------------------
assign max_o = tree_elements[NUM_LAYERS][0];

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_SIMD_INT_MAX_RED_ASSERT_ON
    `include "cbb_simd_int_max_red_assert.sv"
  `endif
`endif

endmodule
`default_nettype wire
`endif  // `ifndef CBB_SIMD_INT_MAX_RED_V
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-14 | yang         | Initial version
// =====================================================================================================================
// End
// =====================================================================================================================
