// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Saturating absolute value of signed SIMD lanes or pass-through of unsigned lanes.
// =====================================================================================================================

`ifndef CBB_INT_ABS_SINGLE_LANE_V
`define CBB_INT_ABS_SINGLE_LANE_V


module CBB_INT_ABS_SINGLE_LANE
   #(
    parameter CBB_INT_ABS_DATA_WIDTH            = 8                     // Signed input and magnitude output width
    )
    (
    input  wire                                  tc_i,                   // 0: unsigned, 1: signed
    input  wire [CBB_INT_ABS_DATA_WIDTH-1:0]     din_i,                  // Input data
    output wire [CBB_INT_ABS_DATA_WIDTH-1:0]     abs_o                   // Unsigned absolute-value output
    );

// ---------------------------------------------------------------------------------------------------------------------
// Absolute-Value Logic
// ---------------------------------------------------------------------------------------------------------------------
wire [CBB_INT_ABS_DATA_WIDTH-1:0]                signed_min;
wire [CBB_INT_ABS_DATA_WIDTH-1:0]                signed_max;

assign signed_min                                = {1'b1, {(CBB_INT_ABS_DATA_WIDTH-1){1'b0}}};
assign signed_max                                = {1'b0, {(CBB_INT_ABS_DATA_WIDTH-1){1'b1}}};

assign abs_o                                     = (tc_i == 1'b0) ? din_i :
                                                  (din_i == signed_min) ? signed_max :
                                                  (din_i[CBB_INT_ABS_DATA_WIDTH-1] == 1'b1)
                                                 ? ((~din_i) +
                                                    {{(CBB_INT_ABS_DATA_WIDTH-1){1'b0}}, 1'b1})
                                                 : din_i;

endmodule

`endif

// ====================================================================================================================
// Modification History
// Version      Date          Designer            Description
// v1.1         2026/09/15    CBB Team       Added signed/unsigned control and minimum-negative saturation.
// v1.0         2026/09/04    CBB Team       Initial single-lane implementation.
// ====================================================================================================================
// End
// ====================================================================================================================
