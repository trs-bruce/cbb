// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Pure combinational SIMD integer add/subtract: lane-independent, runtime signedness, static saturation config.
// =====================================================================================================================

`ifndef CBB_SIMD_INT_ADDSUB_V
`define CBB_SIMD_INT_ADDSUB_V

module CBB_SIMD_INT_ADDSUB
  #(
   parameter integer NUM_INPUTS                  = 4,                          // Number of parallel lanes: 2..64
   parameter integer INPUT_WIDTH                 = 8,                          // Total lane width: 4, 8, 16, 32
   parameter integer SAT_MODE                    = 0                           // 0: truncation; 1: saturation
   )
   (
   input wire      [NUM_INPUTS*INPUT_WIDTH-1:0]  a,                            // lane 0 is at LSB
   input wire      [NUM_INPUTS*INPUT_WIDTH-1:0]  b,                            // lane 0 is at LSB
   input wire                                    tc_mode,                      // 0: unsigned; 1: two's-complement signed
   output wire     [NUM_INPUTS*INPUT_WIDTH-1:0]  z_add,                        // Per-lane addition result; handling decided by SAT_MODE and tc_mode
   output wire     [NUM_INPUTS*INPUT_WIDTH-1:0]  z_sub                         // Per-lane a-b result; handling decided by SAT_MODE and tc_mode
   );

// ---------------------------------------------------------------------------------------------------------------------
// Static lane unroll variables
// ---------------------------------------------------------------------------------------------------------------------
genvar                                           lane_idx;

// ---------------------------------------------------------------------------------------------------------------------
// Slice per lane -> independent units -> concatenate back in place
// ---------------------------------------------------------------------------------------------------------------------
generate
  for (lane_idx = 0; lane_idx < NUM_INPUTS; lane_idx = lane_idx + 1)
  begin : LANE_LOOP
    wire           [INPUT_WIDTH-1:0]             lane_a;
    wire           [INPUT_WIDTH-1:0]             lane_b;
    wire           [INPUT_WIDTH-1:0]             lane_z_add;
    wire           [INPUT_WIDTH-1:0]             lane_z_sub;

    assign lane_a[INPUT_WIDTH-1:0]                    = a[lane_idx*INPUT_WIDTH +: INPUT_WIDTH];
    assign lane_b[INPUT_WIDTH-1:0]                    = b[lane_idx*INPUT_WIDTH +: INPUT_WIDTH];
    assign z_add[lane_idx*INPUT_WIDTH +: INPUT_WIDTH] = lane_z_add[INPUT_WIDTH-1:0];
    assign z_sub[lane_idx*INPUT_WIDTH +: INPUT_WIDTH] = lane_z_sub[INPUT_WIDTH-1:0];

    CBB_SIMD_INT_ADDSUB_LANE
      #(
       .INPUT_WIDTH                    ( INPUT_WIDTH                           ),
       .SAT_MODE                       ( SAT_MODE                              )
       )
       U_CBB_SIMD_INT_ADDSUB_LANE
       (
       .a                              ( lane_a[INPUT_WIDTH-1:0]               ),
       .b                              ( lane_b[INPUT_WIDTH-1:0]               ),
       .tc_mode                        ( tc_mode                               ),
       .z_add                          ( lane_z_add[INPUT_WIDTH-1:0]           ),
       .z_sub                          ( lane_z_sub[INPUT_WIDTH-1:0]           )
       );
  end
endgenerate

endmodule
`endif
// =====================================================================================================================