// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with per-lane truncation or saturation.
// =====================================================================================================================
`ifndef CBB_SIMD_INT_ADD_V
`define CBB_SIMD_INT_ADD_V
module CBB_SIMD_INT_ADD
  #(
   parameter DATA_WIDTH                          = 32,                         // Total vector width
   parameter LANE_NUM                            = 4,                          // Fixed lane count
   parameter SAT_MODE                            = 1                           // 0: truncate, 1: saturate
   )
   (
   input           [DATA_WIDTH-1:0]              a,                            // Vector operand A
   input           [DATA_WIDTH-1:0]              b,                            // Vector operand B
   input                                         tc_mode,                      // 0: unsigned, 1: two's complement
   output          [DATA_WIDTH-1:0]              z                             // Per-lane sum vector
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant parameters
// ---------------------------------------------------------------------------------------------------------------------
localparam LANE_WIDTH                            = DATA_WIDTH / LANE_NUM;

// ---------------------------------------------------------------------------------------------------------------------
// Fixed-lane instances
// ---------------------------------------------------------------------------------------------------------------------
genvar                                           lane_index;
generate
  for (lane_index = 0; lane_index < LANE_NUM; lane_index = lane_index + 1)
  begin : LANE_LOOP
    wire           [LANE_WIDTH-1:0]              a_lane;
    wire           [LANE_WIDTH-1:0]              b_lane;
    wire           [LANE_WIDTH-1:0]              z_lane;

    assign a_lane                                     = a[lane_index*LANE_WIDTH +: LANE_WIDTH];
    assign b_lane                                     = b[lane_index*LANE_WIDTH +: LANE_WIDTH];
    assign z[lane_index*LANE_WIDTH +: LANE_WIDTH]     = z_lane;

    CBB_SIMD_INT_ADD_LANE
      #(
   .LANE_WIDTH                         (LANE_WIDTH                             ),
   .SAT_MODE                           (SAT_MODE                               )
      )
      U_CBB_SIMD_INT_ADD_LANE
      (
   .a                                  (a_lane                                 ),
   .b                                  (b_lane                                 ),
   .tc_mode                            (tc_mode                                ),
   .z                                  (z_lane                                 )
      );
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Parameter assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifndef SOC_ASSERT_OFF
  `ifndef CBB_SIMD_INT_ADD_ASSERT_OFF
    //`include "cbb_simd_int_add_assert.sv"
  `endif
`endif

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V3.0         | 2026-09-15 | CBB Team     | Replace runtime partitions with fixed independent lanes
// =====================================================================================================================
