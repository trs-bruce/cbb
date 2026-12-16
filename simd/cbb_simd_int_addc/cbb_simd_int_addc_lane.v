// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with direct per-lane carry input and output.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADDC_LANE_V
`define CBB_SIMD_INT_ADDC_LANE_V

module CBB_SIMD_INT_ADDC_LANE
  #(
   parameter LANE_WIDTH                          = 8                           // Lane data width
   )
   (
   input           [LANE_WIDTH-1:0]              a,                            // Lane operand A
   input           [LANE_WIDTH-1:0]              b,                            // Lane operand B
   input                                         cin,                          // Lane carry input
   output          [LANE_WIDTH-1:0]              z,                            // Lane sum
   output                                        cout                          // Lane carry output
   );

// ---------------------------------------------------------------------------------------------------------------------
// Extended lane addition
// ---------------------------------------------------------------------------------------------------------------------
wire               [LANE_WIDTH:0]                sum_ext;

assign sum_ext          = {1'b0, a} + {1'b0, b} + {{LANE_WIDTH{1'b0}}, cin};
assign z                = sum_ext[LANE_WIDTH-1:0];
assign cout             = sum_ext[LANE_WIDTH];

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-15 | CBB Team     | Initial fixed-lane implementation
// =====================================================================================================================
