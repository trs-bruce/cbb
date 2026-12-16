// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with direct per-lane carry input and output.
// =====================================================================================================================
`ifndef CBB_SIMD_INT_ADDC_V
`define CBB_SIMD_INT_ADDC_V
module CBB_SIMD_INT_ADDC
  #(
   parameter DATA_WIDTH                          = 32,                         // Total vector width
   parameter LANE_NUM                            = 4                           // Fixed lane count
   )
   (
   input           [DATA_WIDTH-1:0]              a,                            // Vector operand A
   input           [DATA_WIDTH-1:0]              b,                            // Vector operand B
   input           [LANE_NUM-1:0]                cin,                          // Per-lane carry inputs
   output          [DATA_WIDTH-1:0]              z,                            // Per-lane sum vector
   output          [LANE_NUM-1:0]                cout                          // Per-lane carry outputs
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
    wire                                         cin_lane;
    wire           [LANE_WIDTH-1:0]              z_lane;
    wire                                         cout_lane;

    assign a_lane                                     = a[lane_index*LANE_WIDTH +: LANE_WIDTH];
    assign b_lane                                     = b[lane_index*LANE_WIDTH +: LANE_WIDTH];
    assign cin_lane                                   = cin[lane_index];
    assign z[lane_index*LANE_WIDTH +: LANE_WIDTH]     = z_lane;
    assign cout[lane_index]                           = cout_lane;

    CBB_SIMD_INT_ADDC_LANE
      #(
   .LANE_WIDTH                         (LANE_WIDTH                             )
      )
      U_CBB_SIMD_INT_ADDC_LANE
      (
   .a                                  (a_lane                                 ),
   .b                                  (b_lane                                 ),
   .cin                                (cin_lane                               ),
   .z                                  (z_lane                                 ),
   .cout                               (cout_lane                              )
      );
  end
endgenerate

// ---------------------------------------------------------------------------------------------------------------------
// Parameter assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifndef SOC_ASSERT_OFF
  `ifndef CBB_SIMD_INT_ADDC_ASSERT_OFF
   // `include "cbb_simd_int_addc_assert.sv"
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
