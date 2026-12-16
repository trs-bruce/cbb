// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// SIMD fixed-point per-lane integer comparator (pure combinational).
// =====================================================================================================================
`ifndef CBB_SIMD_INT_CMP_V
`define CBB_SIMD_INT_CMP_V
module CBB_SIMD_INT_CMP
#(
   parameter int DATA_WIDTH                      = 32,                         // Total data width
   parameter int CH_NUM                          = 4                           // Number of lanes
)
(
   input logic     [DATA_WIDTH-1:0]              a,                            // Input vector A
   input logic     [DATA_WIDTH-1:0]              b,                            // Input vector B
   input logic     [2:0]                         cmp_mode,                     // Compare mode select
   input logic                                   signed_mode,                  // 0=unsigned, 1=signed
   output logic    [CH_NUM-1:0]                  z                             // Per-lane compare flag
);

// ----------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ----------------------------------------------------------------------------------------------------------------------
localparam int DW                                = DATA_WIDTH / CH_NUM;        // Lane data width

// ---- Per-Lane Compare (DS.CMP.FUNC.001) ----
// msb_bias = 2^(DW-1); signed compare uses (a^bias) < (b^bias) (order-preserving map).
// 6 modes by cmp_mode[2:0]: 000'<' 001'>' 010'==' 011'>=' 100'<=' 101'!='; 110/111 -> 0
genvar g;
generate
  for (g = 0; g < CH_NUM; g = g + 1)
  begin : LANE_CMP_LOOP
    wire           [DW-1:0]                      a_i;
    wire           [DW-1:0]                      b_i;
    wire           [DW-1:0]                      msb_bias;
    wire                                         lt;
    wire                                         eq;
    assign a_i          = a[g*DW +: DW];
    assign b_i          = b[g*DW +: DW];
    assign msb_bias     = {1'b1, {(DW-1){1'b0}}};
    assign lt           = signed_mode ? ((a_i ^ msb_bias) < (b_i ^ msb_bias)) : (a_i < b_i);
    assign eq           = (a_i == b_i);

    // 6:1 mode select; 110/111 reserved fall through to 1'b0.
    assign z[g]         = (cmp_mode == 3'b000) ? lt :
                          (cmp_mode == 3'b001) ? (!lt && !eq) :
                          (cmp_mode == 3'b010) ? eq :
                          (cmp_mode == 3'b011) ? !lt :
                          (cmp_mode == 3'b100) ? (lt || eq) :
                          (cmp_mode == 3'b101) ? !eq :
                          1'b0;   // 110/111 reserved
  end
endgenerate

endmodule
`endif
// ======================================================================================================================