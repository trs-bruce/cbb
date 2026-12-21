// ======================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/09/20
// Description  : SIMD Fixed-Point Vector Sum Reduction.
//                Pure combinational balanced binary adder tree that sums a packed SIMD vector of signed
//                two's-complement fixed-point elements into a single full-precision scalar.
//                Features:
//                - Balanced binary adder tree with O(log2 N) depth
//                - Full-precision output: SUM_WIDTH = INPUT_WIDTH + $clog2(NUM_INPUTS), no overflow
//                - Every leaf is sign-extended to SUM_WIDTH before reduction; fixed-point addition
//                  preserves the binary point, so the output keeps the same Q format as the input
//                - Non-power-of-2 lane counts are zero-padded at elaboration (zero is the additive identity)
//                - Pure combinational - no clock/reset
// ======================================================================================================================

`ifndef CBB_SIMD_INT_SUM_RED_V
`define CBB_SIMD_INT_SUM_RED_V

`default_nettype none

module CBB_SIMD_INT_SUM_RED
  #(
   parameter integer NUM_INPUTS                  = 8,                          // Number of input vector elements (2~64)
   parameter integer INPUT_WIDTH                 = 16                          // Bit width per input element (2~64)
   )
   (
   input wire      [NUM_INPUTS*INPUT_WIDTH-1:0]            data_i,             // Input packed SIMD data vector bus
   output wire     [INPUT_WIDTH+$clog2(NUM_INPUTS)-1:0]    sum_o               // Output full-precision sum scalar
   );

localparam integer TREE_DEPTH                    = $clog2(NUM_INPUTS);         // Adder tree depth (ceil log2)
localparam integer SUM_WIDTH                     = INPUT_WIDTH + TREE_DEPTH;   // Full-precision output width
localparam integer PAD_NUM                       = 1 << TREE_DEPTH;            // Padded leaf count (next power of 2)

wire               [SUM_WIDTH-1:0]               node [0:TREE_DEPTH][0:PAD_NUM-1];

generate
  if (NUM_INPUTS < 2) begin : GEN_NUM_INPUTS_MIN_BRANCH
    initial
    begin : NUM_INPUTS_MIN_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_SUM_RED : NUM_INPUTS must be >= 2 (got %0d)", NUM_INPUTS);
      $finish;
    end
  end
  else if (NUM_INPUTS > 64) begin : GEN_NUM_INPUTS_MAX_BRANCH
    initial
    begin : NUM_INPUTS_MAX_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_SUM_RED : NUM_INPUTS must be <= 64 (got %0d)", NUM_INPUTS);
      $finish;
    end
  end
  if (INPUT_WIDTH < 2) begin : GEN_INPUT_WIDTH_MIN_BRANCH
    initial
    begin : INPUT_WIDTH_MIN_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_SUM_RED : INPUT_WIDTH must be >= 2 (got %0d)", INPUT_WIDTH);
      $finish;
    end
  end
  else if (INPUT_WIDTH > 64) begin : GEN_INPUT_WIDTH_MAX_BRANCH
    initial
    begin : INPUT_WIDTH_MAX_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_SUM_RED : INPUT_WIDTH must be <= 64 (got %0d)", INPUT_WIDTH);
      $finish;
    end
  end
endgenerate

genvar lane;
generate
  for(lane = 0; lane < PAD_NUM; lane = lane + 1) begin : LEAF_LOOP
    if(lane < NUM_INPUTS) begin : REAL_LEAF_BRANCH
      assign node[0][lane]   = {{(SUM_WIDTH-INPUT_WIDTH){data_i[(lane+1)*INPUT_WIDTH-1]}},
                               data_i[(lane+1)*INPUT_WIDTH-1 : lane*INPUT_WIDTH]};
    end
    else begin : ZERO_LEAF_BRANCH
      assign node[0][lane]   = {SUM_WIDTH{1'b0}};
    end
  end
endgenerate

genvar layer;
genvar pair;
generate
  for(layer = 1; layer <= TREE_DEPTH; layer = layer + 1) begin : TREE_LAYER_LOOP
    for(pair = 0; pair < (PAD_NUM >> layer); pair = pair + 1) begin : PAIR_LOOP
      assign node[layer][pair]    = node[layer-1][2*pair] + node[layer-1][2*pair+1];
    end
  end
endgenerate

assign sum_o                      = node[TREE_DEPTH][0];

`ifdef SOC_ASSERT_ON
  `ifdef CBB_SIMD_INT_SUM_RED_ASSERT_ON
    `include "cbb_simd_int_sum_red_assert.sv"
  `endif
`endif

endmodule
`default_nettype wire
`endif
// ======================================================================================================================
// Modified history
// ----------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | yang         | Initial version
// V1.1         | 2026-09-24 | shiori       | Coding-standard restyle (port/param alignment, explicit
//                                            parameter storage type); moved to rtl/cbb_simd_int_sum_red/
// ======================================================================================================================
// End
// ======================================================================================================================
