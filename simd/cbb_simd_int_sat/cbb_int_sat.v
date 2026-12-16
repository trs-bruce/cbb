// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// SIMD fixed-point per-channel saturation wrapper with independent lane saturation.
// =====================================================================================================================
`ifndef CBB_INT_SAT_V
`define CBB_INT_SAT_V
`default_nettype none

module CBB_INT_SAT
  #(
   parameter INPUT_WIDTH                         = 32,                         // Input bit width
   parameter OUTPUT_WIDTH                        = 16                          // Output bit width
   )
   (
   input wire      [INPUT_WIDTH-1:0]             data_i,                       // Input data
   input wire                                    tc_i,                         // 0: unsigned, 1: signed
   output wire     [OUTPUT_WIDTH-1:0]            data_o,                       // Saturated output data
   output wire                                   sat_flag_o                    // 1: output is clamped
   );

// ----------------------------------------------------------------------------------------------------------------------
// Parameter Check and Saturation Logic
// ----------------------------------------------------------------------------------------------------------------------
generate
  if (INPUT_WIDTH < 1'd1)
  begin : INPUT_WIDTH_ERROR_BRANCH
    `ifndef SYNTHESIS
    // synthesis translate_off
    initial
    begin : INPUT_WIDTH_CHECK_PROC
      $display("ERROR CBB_INT_SAT: INPUT_WIDTH (%0d) must be >= 1", INPUT_WIDTH);
      $finish;
    end
  // synthesis translate_on
    `endif
  end
  else if (OUTPUT_WIDTH < 1'd1)
  begin : OUTPUT_WIDTH_ERROR_BRANCH
    `ifndef SYNTHESIS
    // synthesis translate_off
    initial
    begin : OUTPUT_WIDTH_CHECK_PROC
      $display("ERROR CBB_INT_SAT: OUTPUT_WIDTH (%0d) must be >= 1", OUTPUT_WIDTH);
      $finish;
    end
  // synthesis translate_on
    `endif
  end
  else if (OUTPUT_WIDTH > INPUT_WIDTH)
  begin : WIDTH_RELATION_ERROR_BRANCH
    `ifndef SYNTHESIS
    // synthesis translate_off
    initial
    begin : WIDTH_RELATION_CHECK_PROC
      $display("ERROR CBB_INT_SAT: OUTPUT_WIDTH (%0d) must be <= INPUT_WIDTH (%0d)",
      OUTPUT_WIDTH, INPUT_WIDTH);
      $finish;
    end
  // synthesis translate_on
    `endif
  end
  else if (OUTPUT_WIDTH == INPUT_WIDTH)
  begin : PASSTHROUGH_BRANCH
    assign data_o       = data_i[OUTPUT_WIDTH-1:0];
    assign sat_flag_o   = 1'b0;
  end
  else
  begin : SATURATION_BRANCH
    wire           [INPUT_WIDTH-OUTPUT_WIDTH-1:0]     high_unsigned;
    wire           [INPUT_WIDTH-OUTPUT_WIDTH:0]       high_signed;
    wire                                              ovf_unsigned;
    wire                                              ovf_signed;
    wire           [OUTPUT_WIDTH-1:0]                 sat_unsigned_val;
    wire           [OUTPUT_WIDTH-1:0]                 sat_signed_val;

    assign high_unsigned     = data_i[INPUT_WIDTH-1:OUTPUT_WIDTH];
    assign high_signed       = data_i[INPUT_WIDTH-1:OUTPUT_WIDTH-1];

    // Unsigned overflow:
    // Any discarded high bit is 1, so the value is larger than
    // the maximum unsigned value representable by OUTPUT_WIDTH.
    assign ovf_unsigned = |high_unsigned;

    // Signed overflow:
    // Include the retained sign bit in high_signed.
    // A representable signed value must have this field either all 0 or all 1.
    assign ovf_signed   = (~(&high_signed)) & (|high_signed);

    // Unsigned saturation value: 11...1
    assign sat_unsigned_val  = {OUTPUT_WIDTH{1'b1}};

    // Signed saturation values:
    // Positive overflow -> 01...1
    // Negative overflow -> 10...0
    assign sat_signed_val    = (data_i[INPUT_WIDTH-1] == 1'b0)
                               ? {1'b0, {(OUTPUT_WIDTH-1){1'b1}}}
                               : {1'b1, {(OUTPUT_WIDTH-1){1'b0}}};

    // Select signed or unsigned saturation behavior.
    assign data_o       = (tc_i == 1'b1)
                          ? ((ovf_signed == 1'b1)   ? sat_signed_val   : data_i[OUTPUT_WIDTH-1:0])
                          : ((ovf_unsigned == 1'b1) ? sat_unsigned_val : data_i[OUTPUT_WIDTH-1:0]);

    assign sat_flag_o   = (tc_i == 1'b1) ? ovf_signed : ovf_unsigned;
  end
endgenerate

// ----------------------------------------------------------------------------------------------------------------------
// Assertions
// ----------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_INT_SAT_ASSERT_ON
    `include "cbb_int_sat_assert.sv"
  `endif
`endif

endmodule

`default_nettype wire
`endif
// ======================================================================================================================
// Modified history
// ======================================================================================================================
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-11 | CBB Team          | Initial single-channel saturation module
// ======================================================================================================================