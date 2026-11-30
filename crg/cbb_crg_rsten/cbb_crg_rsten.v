// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/20
// Description  : Aggregates an active-low source reset and five active-high local reset requests to generate an active-low reset for the target clock domain.
// =====================================================================================================================

`ifndef CBB_CRG_RSTEN_V
`define CBB_CRG_RSTEN_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_RSTEN
// Assumptions  : SYNC_STAGES must be no less than 2, RESET_MODE only accepts 0 or 1
// ---------------------------------------------------------------------------------------------------------------------
module CBB_CRG_RSTEN
  #(
   parameter integer SYNC_STAGES                 = 2,                          // Synchronizer stages for the source reset and requests
   parameter integer RESET_MODE                  = 0                           // 0 = asynchronous output assertion, 1 = synchronous output assertion
   )
   (
   input wire                                    clk,                          // Target clock domain clock
   input wire                                    rst_src_n,                    // Upstream active-low source reset
   input wire                                    req0,                         // Active-high local reset request 0
   input wire                                    req1,                         // Active-high local reset request 1
   input wire                                    req2,                         // Active-high local reset request 2
   input wire                                    req3,                         // Active-high local reset request 3
   input wire                                    req4,                         // Active-high local reset request 4
   output reg                                    out_rst_n                     // Active-low reset for the target clock domain
   );

// ---------------------------------------------------------------------------------------------------------------------
// Internal signal declarations
// ---------------------------------------------------------------------------------------------------------------------
wire                                             rst_src_sync_n;
wire                                             req0_idle;
wire                                             req1_idle;
wire                                             req2_idle;
wire                                             req3_idle;
wire                                             req4_idle;
wire                                             req0_idle_sync;
wire                                             req1_idle_sync;
wire                                             req2_idle_sync;
wire                                             req3_idle_sync;
wire                                             req4_idle_sync;
wire                                             req_all_idle_sync;
wire                                             release_allow;



// ---------------------------------------------------------------------------------------------------------------------
// Synchronized de-assertion of the source reset
// ---------------------------------------------------------------------------------------------------------------------
CBB_CRG_RSTSC
#(
.SYNC_STAGES                           ( SYNC_STAGES                           )
)
U_CBB_CRG_RSTSC
(
.clk                                   ( clk                                   ),
.rst_n                                 ( rst_src_n                             ),
.rst_out_n                             ( rst_src_sync_n                        )
);

// ---------------------------------------------------------------------------------------------------------------------
// Convert the five requests to active-high no-request states
// ---------------------------------------------------------------------------------------------------------------------
assign req0_idle        = ~req0;
assign req1_idle        = ~req1;
assign req2_idle        = ~req2;
assign req3_idle        = ~req3;
assign req4_idle        = ~req4;

// ---------------------------------------------------------------------------------------------------------------------
// Independently synchronize the five no-request states
// While rst_src_sync_n is asserted, the synchronization results are cleared to zero; the cleared value indicates that
// the no-request state has not yet been confirmed.
// ---------------------------------------------------------------------------------------------------------------------
CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL_0
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_src_sync_n                        ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( req0_idle                             ),
.test                                  ( 1'b0                                  ),
.data_d                                ( req0_idle_sync                        )
);

CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL_1
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_src_sync_n                        ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( req1_idle                             ),
.test                                  ( 1'b0                                  ),
.data_d                                ( req1_idle_sync                        )
);

CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL_2
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_src_sync_n                        ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( req2_idle                             ),
.test                                  ( 1'b0                                  ),
.data_d                                ( req2_idle_sync                        )
);

CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL_3
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_src_sync_n                        ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( req3_idle                             ),
.test                                  ( 1'b0                                  ),
.data_d                                ( req3_idle_sync                        )
);

CBB_CDC_LVL
#(
.STAGES                                ( SYNC_STAGES                           )
)
U_CBB_CDC_LVL_4
(
.clk_d                                 ( clk                                   ),
.rst_d_n                               ( rst_src_sync_n                        ),
.init_d_n                              ( 1'b1                                  ),
.data_s                                ( req4_idle                             ),
.test                                  ( 1'b0                                  ),
.data_d                                ( req4_idle_sync                        )
);

// ---------------------------------------------------------------------------------------------------------------------
// Output de-assertion allowance condition
// ---------------------------------------------------------------------------------------------------------------------
assign req_all_idle_sync     = req0_idle_sync
                               & req1_idle_sync
                               & req2_idle_sync
                               & req3_idle_sync
                               & req4_idle_sync;
assign release_allow    = req_all_idle_sync;

// ---------------------------------------------------------------------------------------------------------------------
// Output reset mode selection
// release_allow already embeds the source-reset inhibit condition through the reset value of the request
// synchronization chain, so the reset network is not reused as an ordinary data network.
// ---------------------------------------------------------------------------------------------------------------------
generate
  if (RESET_MODE == 0)
  begin : ASYNC_OUTPUT_BRANCH
    always @(posedge clk or negedge rst_src_sync_n)
    begin : OUT_RST_PROC
      if (rst_src_sync_n == 1'b0)
      begin
        out_rst_n       <= 1'b0;
      end
      else
      begin
        out_rst_n       <= release_allow;
      end
    end
  end
  else
  begin : SYNC_OUTPUT_BRANCH
    always @(posedge clk)
    begin : OUT_RST_PROC
      out_rst_n         <= release_allow;
    end
  end
endgenerate

endmodule
`endif

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | CBB Team     | Column alignment and comment/internal signal naming cleanup (no functional change)
// V1.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
