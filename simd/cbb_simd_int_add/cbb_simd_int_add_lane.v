// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Fixed-lane SIMD integer adder with per-lane truncation or saturation.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADD_LANE_V
`define CBB_SIMD_INT_ADD_LANE_V

module CBB_SIMD_INT_ADD_LANE
  #(
   parameter LANE_WIDTH                          = 8,                          // Lane data width
   parameter SAT_MODE                            = 1                           // 0: truncate, 1: saturate
   )
   (
   input           [LANE_WIDTH-1:0]              a,                            // Lane operand A
   input           [LANE_WIDTH-1:0]              b,                            // Lane operand B
   input                                         tc_mode,                      // 0: unsigned, 1: two's complement
   output          [LANE_WIDTH-1:0]              z                             // Lane sum
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal signals
// ---------------------------------------------------------------------------------------------------------------------
wire               [LANE_WIDTH:0]                sum_ext;
wire               [LANE_WIDTH-1:0]              z_trunc;
wire               [LANE_WIDTH-1:0]              z_unsigned_sat;
wire               [LANE_WIDTH-1:0]              z_signed_sat;

assign sum_ext          = {1'b0, a} + {1'b0, b};
assign z_trunc          = sum_ext[LANE_WIDTH-1:0];

generate
  if (SAT_MODE == 0)
  begin : TRUNCATION_BRANCH
    assign z            = z_trunc;
  end
  else if (SAT_MODE == 1)
  begin : SATURATION_BRANCH
    wire                                         positive_overflow;
    wire                                         negative_overflow;

    assign positive_overflow = (~a[LANE_WIDTH-1]) & (~b[LANE_WIDTH-1]) & z_trunc[LANE_WIDTH-1];
    assign negative_overflow = a[LANE_WIDTH-1] & b[LANE_WIDTH-1] & (~z_trunc[LANE_WIDTH-1]);
    assign z_unsigned_sat    = sum_ext[LANE_WIDTH] ? {LANE_WIDTH{1'b1}} : z_trunc;
    assign z_signed_sat      = positive_overflow ? {1'b0, {(LANE_WIDTH - 1){1'b1}}}
                             : negative_overflow ? {1'b1, {(LANE_WIDTH - 1){1'b0}}} : z_trunc;
    assign z                 = tc_mode ? z_signed_sat : z_unsigned_sat;
  end
endgenerate

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-15 | CBB Team     | Initial fixed-lane implementation
// =====================================================================================================================
