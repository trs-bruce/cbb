// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026/07/23
// Description  : Read-write register with synchronous write via wr_en/wdata and registered always-valid rdata output.
// =====================================================================================================================
`ifndef CBB_REG_RW_V
`define CBB_REG_RW_V
module CBB_REG_RW
  #(
   parameter                                     DATA_WIDTH     = 32,                    // Register bit width (>=1)
   parameter       [DATA_WIDTH-1:0]              DFLT_VALUE     = {DATA_WIDTH{1'b0}}     // Default value
   )
   (
   input                                         clk,                          // Clock, rising edge
   input                                         rst_n,                        // Async reset (active low)
   input                                         wr_en,                        // Write enable (active high)
   input           [DATA_WIDTH-1:0]              wdata,                        // Write data
   output reg      [DATA_WIDTH-1:0]              rdata                         // Read data (register output)
   );

// ---------------------------------------------------------------------------------------------------------------------
// Main Logic: reg write update
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : REG_RW_PROC
  if (rst_n == 1'b0)
    rdata               <= DFLT_VALUE;
  else if (wr_en == 1'b1)
    rdata               <= wdata;
end

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_REG_RW_ASSERT_ON
    `include "cbb_reg_rw_assert.sv"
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
