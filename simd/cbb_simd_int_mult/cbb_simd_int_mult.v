// ======================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-07
// ======================================================================================================================

`ifndef CBB_SIMD_INT_MULT_V
`define CBB_SIMD_INT_MULT_V

module CBB_SIMD_INT_MULT
   #(
    parameter NUM_LANES                            = 8,
    parameter DATA_WIDTH                           = 8,
    parameter MODE                                 = 0
    )
    (
    input           [NUM_LANES*DATA_WIDTH-1:0]     data_a_i,
    input           [NUM_LANES*DATA_WIDTH-1:0]     data_b_i,
    input                                         tc_i,                           // 0=unsigned, 1=signed
    output          [NUM_LANES*(MODE==1?DATA_WIDTH:2*DATA_WIDTH)-1:0]  data_o,
    output          [NUM_LANES-1:0]                sat_flag_o
    );

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
localparam PRODUCT_WIDTH                           = 2 * DATA_WIDTH;
localparam LANE_OUT_WIDTH                          = (MODE == 1) ? DATA_WIDTH : PRODUCT_WIDTH;

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
wire               [NUM_LANES*PRODUCT_WIDTH-1:0]   product_flat;

// ----------------------------------------------------------------------------------------------------------------------
// ----------------------------------------------------------------------------------------------------------------------
genvar i;
generate
  for (i = 0; i < NUM_LANES; i = i + 1)
  begin : gen_lane_loop
    wire [DATA_WIDTH-1:0]                          lane_a;
    wire [DATA_WIDTH-1:0]                          lane_b;
    wire [PRODUCT_WIDTH-1:0]                       lane_product;

    assign lane_a = data_a_i[i*DATA_WIDTH +: DATA_WIDTH];
    assign lane_b = data_b_i[i*DATA_WIDTH +: DATA_WIDTH];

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

    assign product_flat[i*PRODUCT_WIDTH +: PRODUCT_WIDTH] = lane_product;
  end
endgenerate

generate
  if (MODE == 1)
  begin : gen_sat_branch
    genvar k;
    for (k = 0; k < NUM_LANES; k = k + 1)
    begin : gen_sat_loop
      wire [PRODUCT_WIDTH-1:0]                     lane_product;
      wire                                         lane_sat_unsigned;
      wire                                         lane_sat_signed;
      wire                                         lane_sat_hit;

      assign lane_product      = product_flat[k*PRODUCT_WIDTH +: PRODUCT_WIDTH];
      assign lane_sat_unsigned = |lane_product[PRODUCT_WIDTH-1:DATA_WIDTH];
      assign lane_sat_signed   = ~(&lane_product[PRODUCT_WIDTH-1:DATA_WIDTH-1]) &
                                 |lane_product[PRODUCT_WIDTH-1:DATA_WIDTH-1];
      assign lane_sat_hit      = tc_i ? lane_sat_signed : lane_sat_unsigned;

      assign sat_flag_o[k]                              = lane_sat_hit;
      assign data_o[k*LANE_OUT_WIDTH +: LANE_OUT_WIDTH] = lane_sat_hit ?
                                 (tc_i ? (lane_product[PRODUCT_WIDTH-1] ?
                                          {1'b1, {(DATA_WIDTH-1){1'b0}}} :
                                          {1'b0, {(DATA_WIDTH-1){1'b1}}})
                                       : {DATA_WIDTH{1'b1}})
                                 : lane_product[DATA_WIDTH-1:0];
    end
  end
  else
  begin : gen_nosat_branch
    assign data_o      = product_flat;
    assign sat_flag_o  = {NUM_LANES{1'b0}};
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
