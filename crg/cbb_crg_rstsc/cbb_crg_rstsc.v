// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/14
// Description  : Converts an active-low asynchronous reset into an active-low target-clock-domain reset with asynchronous assertion and parameterized synchronized de-assertion.
// =====================================================================================================================
`ifndef CBB_CRG_RSTSC_V
`define CBB_CRG_RSTSC_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_RSTSC
// Assumptions  : SYNC_STAGES must be no less than 2, each instance serves only one target clock domain
// ---------------------------------------------------------------------------------------------------------------------
module CBB_CRG_RSTSC
  #(
   parameter integer SYNC_STAGES                 = 3                           // Synchronized de-assertion stages, must be no less than 2
   )
   (
   input wire                                    clk,                          // Target clock domain clock
   input wire                                    rst_n,                        // Active-low asynchronous reset input
   output wire                                   rst_out_n                     // Active-low target clock domain reset output
   );

// ---------------------------------------------------------------------------------------------------------------------
// Dedicated synchronizer IP instantiation
// The reset input asserts asynchronously when low; after release, de-assertion completes with SYNC_STAGES stages of
// synchronization in the target clock domain.
// ---------------------------------------------------------------------------------------------------------------------
CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_n                                 ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( 1'b1                                  ),
.test                                  ( 1'b0                                  ),
.data_d                                ( rst_out_n                             )
);

endmodule
`endif

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | CBB Team     | Column alignment and comment/internal signal naming cleanup (no functional change)
// V1.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
