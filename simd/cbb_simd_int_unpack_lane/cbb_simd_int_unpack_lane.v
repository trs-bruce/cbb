// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-15
// Description  : CBB_SIMD_INT_UNPACK_LANE - single-lane integer zero-extension and fixed left shift.
//                The source operand is first zero-extended to DST_WIDTH.
//                The extended result is then left-shifted by DST_WIDTH-SRC_WIDTH bits.
//                Low bits are filled with zero and bits beyond DST_WIDTH are discarded.
//                Purely combinational without clock, reset, handshake, reg, always or initial.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_UNPACK_LANE_V
`define CBB_SIMD_INT_UNPACK_LANE_V
module CBB_SIMD_INT_UNPACK_LANE
   #(
    parameter SRC_WIDTH                             = 8,
    parameter DST_WIDTH                             = 16
    )
    (
    input  wire    [SRC_WIDTH-1:0]                  data_i,
    output wire    [DST_WIDTH-1:0]                  z_o
    );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameters and Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
localparam EXT_WIDTH                                = DST_WIDTH - SRC_WIDTH;
localparam FIXED_SHIFT                              = DST_WIDTH - SRC_WIDTH;

wire               [DST_WIDTH-1:0]                  extended_data;

// ---------------------------------------------------------------------------------------------------------------------
// Zero Extension and Fixed Left Shift
// ---------------------------------------------------------------------------------------------------------------------
assign extended_data                                =
    {{EXT_WIDTH{1'b0}}, data_i};

assign z_o                                          =
    extended_data << FIXED_SHIFT;

endmodule

`endif // CBB_SIMD_INT_UNPACK_LANE_V

// =====================================================================================================================
// Modified history
// 2026-09-15  V1.0  Pure combinational zero-extension followed by fixed left shift.
// =====================================================================================================================