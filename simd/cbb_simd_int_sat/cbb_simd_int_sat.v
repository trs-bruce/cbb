// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// SIMD fixed-point per-channel saturation wrapper with independent lane saturation.
// =====================================================================================================================
`ifndef CBB_SIMD_INT_SAT_V
`define CBB_SIMD_INT_SAT_V
`default_nettype none

module CBB_SIMD_INT_SAT
  #(
   parameter NUM_INPUTS                          = 8,                          // Number of SIMD lanes
   parameter INPUT_WIDTH                         = 32,                         // Input bit width per lane
   parameter OUTPUT_WIDTH                        = 16                          // Output bit width per lane
   )
   (
   input wire      [NUM_INPUTS*INPUT_WIDTH-1:0]  data_i,                       // Packed input, lane 0 at LSB
   input wire                                    tc_i,                         // 0: unsigned, 1: signed
   output wire     [NUM_INPUTS*OUTPUT_WIDTH-1:0] data_o,                       // Packed output, lane 0 at LSB
   output wire     [NUM_INPUTS-1:0]              sat_flag_o                    // Per-lane saturation flags
   );

// ----------------------------------------------------------------------------------------------------------------------
// Parameter Check
// ----------------------------------------------------------------------------------------------------------------------
genvar lane;
generate
  if (NUM_INPUTS < 1'd1)
  begin : NUM_INPUTS_ERROR_BRANCH
    `ifndef SYNTHESIS
    // synthesis translate_off
    initial
    begin : NUM_INPUTS_CHECK_PROC
      $display("ERROR CBB_SIMD_INT_SAT: NUM_INPUTS (%0d) must be >= 1", NUM_INPUTS);
      $finish;
    end
  // synthesis translate_on
    `endif
  end
  else
  begin : VALID_PARAM_BRANCH
// ----------------------------------------------------------------------------------------------------------------------
    // Per-Lane Saturation Unit Instantiation
// ----------------------------------------------------------------------------------------------------------------------
    for (lane = 0; lane < NUM_INPUTS; lane = lane + 1)
    begin : LANE_LOOP
      wire         [INPUT_WIDTH-1:0]             lane_data_i;
      wire         [OUTPUT_WIDTH-1:0]            lane_data_o;
      wire                                       lane_sat_flag_o;

      assign lane_data_i     = data_i[(lane+1)*INPUT_WIDTH-1:lane*INPUT_WIDTH];

      CBB_INT_SAT
      #(
      .INPUT_WIDTH                          ( INPUT_WIDTH                      ),
      .OUTPUT_WIDTH                         ( OUTPUT_WIDTH                     )
      )
      U_CBB_INT_SAT
      (
      .data_i                               ( lane_data_i                      ),
      .tc_i                                 ( tc_i                             ),
      .data_o                               ( lane_data_o                      ),
      .sat_flag_o                           ( lane_sat_flag_o                  )
      );

      assign data_o[(lane+1)*OUTPUT_WIDTH-1:lane*OUTPUT_WIDTH]  = lane_data_o;
      assign sat_flag_o[lane]                                   = lane_sat_flag_o;
    end
  end
endgenerate

// ----------------------------------------------------------------------------------------------------------------------
// Assertions
// ----------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_SIMD_INT_SAT_ASSERT_ON
    `include "cbb_simd_int_sat_assert.sv"
  `endif
`endif

endmodule

`default_nettype wire
`endif
// ======================================================================================================================
// Modified history
// ======================================================================================================================
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-11 | CBB Team          | Instantiate single-channel saturation units
// ======================================================================================================================