// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/07/23
// Description  : Read-only register driven by hardware via hw_set, with combinational always-valid rdata output.
// =====================================================================================================================

`ifndef CBB_REG_RO_V
`define CBB_REG_RO_V
module CBB_REG_RO
  #(
   parameter                                     DATA_WIDTH     = 32,                    // Register bit width (>=1)
   parameter       [DATA_WIDTH-1:0]              DFLT_VALUE     = {DATA_WIDTH{1'b0}}     // Default value
   )
   (
   input                                         clk,                          // Clock, rising edge
   input                                         rst_n,                        // Async reset (active low)
   input                                         hw_set,                       // HW update pulse (active high)
   input           [DATA_WIDTH-1:0]              hw_set_data,                  // HW write data
   output          [DATA_WIDTH-1:0]              rdata                         // Read data (combinational)
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [DATA_WIDTH-1:0]              reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Main Logic: hw_set gated write
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : REG_RO_PROC
  if (rst_n == 1'b0)
    reg_q               <= DFLT_VALUE;
  else if (hw_set == 1'b1)
    reg_q               <= hw_set_data;
end

assign rdata            = reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_REG_RO_ASSERT_ON
    `include "cbb_reg_ro_assert.sv"
  `endif
`endif

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-07-23 | CBB Team     | Initial version
// V1.1         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
// End of file
// =====================================================================================================================
