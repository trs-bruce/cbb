// ======================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-02
// Description  : SIMD fixed-point per-lane min/max selector (pure combinational)
//                z_min[i] = min(a,b); z_max[i] = max(a,b) per lane; DW = DATA_WIDTH/CH_NUM.
// Spec         : CBB_SIMD_INTF.md & CBB_SIMD_INT_MINMAX/requirements.md & doc/ug/CBB_SIMD_INT_MINMAX_ug.md
// NOTE         : Signed compare uses Scheme 1 (MSB-bias / sign-bit-invert) per total-spec 6.2.
// ======================================================================================================================
`ifndef CBB_SIMD_INT_MINMAX_V
`define CBB_SIMD_INT_MINMAX_V
module CBB_SIMD_INT_MINMAX
#(
   parameter int DATA_WIDTH                      = 32,                         // Total data width
   parameter int CH_NUM                          = 4                           // Number of lanes
)
(
   input logic     [DATA_WIDTH-1:0]              a,                            // Input vector A
   input logic     [DATA_WIDTH-1:0]              b,                            // Input vector B
   input logic                                   signed_mode,                  // 0=unsigned, 1=signed
   output logic    [DATA_WIDTH-1:0]              z_min,                        // Per-lane minimum
   output logic    [DATA_WIDTH-1:0]              z_max                         // Per-lane maximum
);

// ----------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ----------------------------------------------------------------------------------------------------------------------
localparam int DW                                = DATA_WIDTH / CH_NUM;        // Lane data width

// ---- Per-Lane Min/Max (DS.MINMAX.FUNC.001) ----
// msb_bias = 2^(DW-1); signed compare uses (a^bias) < (b^bias) (order-preserving map).
genvar g;
generate
  for (g = 0; g < CH_NUM; g = g + 1)
  begin : LANE_MM_LOOP
    wire           [DW-1:0]                      a_i;
    wire           [DW-1:0]                      b_i;
    wire           [DW-1:0]                      msb_bias;
    wire                                         a_lt_b;
    assign a_i               = a[g*DW +: DW];
    assign b_i               = b[g*DW +: DW];
    assign msb_bias          = {1'b1, {(DW-1){1'b0}}};
    assign a_lt_b            = signed_mode ? ((a_i ^ msb_bias) < (b_i ^ msb_bias)) : (a_i < b_i);
    assign z_min[g*DW +: DW] = a_lt_b ? a_i : b_i;
    assign z_max[g*DW +: DW] = a_lt_b ? b_i : a_i;
  end
endgenerate

endmodule
`endif
// ======================================================================================================================
// Revision History
// ----------------------------------------------------------------------------------------------------------------------
// Rev  Date         Author        Description
// v0.1 2026-09-02   <author>      Initial version (column grid 4/20/50/80)
// ======================================================================================================================
