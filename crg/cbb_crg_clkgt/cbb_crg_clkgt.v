// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/08/13
// Description  : Unified ICG interface that implements clock gating through the standard cell CBB_CELL_ICG, with FPGA_EN_CG bypass control.
// =====================================================================================================================

`ifndef CBB_CRG_CLKGT_V
`define CBB_CRG_CLKGT_V

// ---------------------------------------------------------------------------------------------------------------------
// Functional overview
// ---------------------------------------------------------------------------------------------------------------------
// Module       : CBB_CRG_CLKGT
// Assumptions  : clk_en and test must satisfy the gating timing requirements of the selected clock resource; this module contains no CDC and no reset
// ---------------------------------------------------------------------------------------------------------------------
`ifndef FPGA_EN_CG
`define FPGA_EN_CG 0
`endif
module CBB_CRG_CLKGT
   (
   input wire                                    clk,                          // Input clock
   input wire                                    clk_en,                       // Functional clock enable, active high
   input wire                                    test,                         // Test clock enable, active high
   output wire                                   clk_out                       // Gated clock output
   );

CBB_CELL_ICG
#(
.NO_BYP                                ( `FPGA_EN_CG                           )
)
U_CBB_CELL_ICG
(
.CK                                    ( clk                                   ),
.E                                     ( clk_en                                ),
.TE                                    ( test                                  ),
.ECK                                   ( clk_out                               )
);

endmodule
`endif

// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-18 | CBB Team     | Column alignment and comment/internal signal naming convention cleanup (no functional change)
// V2.0         | 2026-09-24 | CBB Team     | Replaced with the CBB_CELL_ICG standard cell implementation, added the FPGA_EN_CG bypass macro
// V2.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
// End of file
// =====================================================================================================================
