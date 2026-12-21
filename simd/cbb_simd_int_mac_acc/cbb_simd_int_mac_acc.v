// ======================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-07
// ======================================================================================================================

`ifndef CBB_SIMD_INT_MAC_ACC_V
`define CBB_SIMD_INT_MAC_ACC_V

module CBB_SIMD_INT_MAC_ACC
   #(
    parameter NUM_LANES                            = 8,
    parameter DATA_WIDTH                           = 8,
    parameter ACC_WIDTH                            = 32
    )
    (
    input           [NUM_LANES*DATA_WIDTH-1:0]     data_a_i,
    input           [NUM_LANES*DATA_WIDTH-1:0]     data_b_i,
    input           [NUM_LANES*ACC_WIDTH-1:0]      acc_i,
    input                                          tc_i,                          // 0=unsigned, 1=signed
    output          [NUM_LANES*ACC_WIDTH-1:0]      data_o                         // out = acc + a×b（lane0@LSB）
    );

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
localparam PRODUCT_WIDTH                           = 2 * DATA_WIDTH;

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
genvar i;
generate
  for (i = 0; i < NUM_LANES; i = i + 1)
  begin : gen_lane_loop
    wire [DATA_WIDTH-1:0]                          lane_a;
    wire [DATA_WIDTH-1:0]                          lane_b;
    wire [ACC_WIDTH-1:0]                           lane_acc;
    wire [PRODUCT_WIDTH-1:0]                       lane_product;
    wire [ACC_WIDTH-1:0]                           product_ext;

    assign lane_a   = data_a_i[i*DATA_WIDTH +: DATA_WIDTH];
    assign lane_b   = data_b_i[i*DATA_WIDTH +: DATA_WIDTH];
    assign lane_acc = acc_i[i*ACC_WIDTH +: ACC_WIDTH];

    CBB_INT_MULT
      #(
       .OPERAND_WIDTH                      (DATA_WIDTH                             )
       )
       U_MULT
       (
       .a                                  (lane_a                                 ),
       .b                                  (lane_b                                 ),
       .a_signed                           (tc_i                                   ),
       .b_signed                           (tc_i                                   ),
       .z                                  (lane_product                           )
       );

    assign product_ext =
      {{(ACC_WIDTH-PRODUCT_WIDTH){tc_i & lane_product[PRODUCT_WIDTH-1]}},
       lane_product};

    assign data_o[i*ACC_WIDTH +: ACC_WIDTH] = lane_acc + product_ext;
  end
endgenerate

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
endmodule
`endif
// ======================================================================================================================
// Modified history
// ======================================================================================================================
// 2026-09-07  bruce  Initial release
