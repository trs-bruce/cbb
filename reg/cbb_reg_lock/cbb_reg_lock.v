// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-09-06
// Description  : Single-bit controlled-write protection lock register: writing the unlock key clears lock, any other valid write sets lock, and no write holds the previous state.
// =====================================================================================================================
`ifndef CBB_REG_LOCK_V
`define CBB_REG_LOCK_V
module CBB_REG_LOCK
  #(
   parameter                                     DATA_WIDTH     = 32,               // Register bit width (>=1)
   parameter                                     DFLT_VALUE     = 1'b0,             // Default lock value (1: locked)
   parameter       [DATA_WIDTH-1:0]              UNLOCK_VALUE   = 32'h5A5A_5A5A     // Unlock key, sized to DATA_WIDTH
   )
   (
   input                                         clk,                          // Clock, rising edge
   input                                         rst_n,                        // Async reset (active low)
   input                                         wr_en,                        // Write enable (active high)
   input           [DATA_WIDTH-1:0]              wdata,                        // Write data
   output reg                                    lock                          // Lock indicator (1: locked, 0: unlocked)
   );

// ---------------------------------------------------------------------------------------------------------------------
// Main Logic: Lock Register + Unlock on Key Match
//   wr_en=1'b1 & wdata == UNLOCK_VALUE -> lock <= 1'b0 (unlock, allow rewrite)
//   wr_en=1'b1 & wdata != UNLOCK_VALUE -> lock <= 1'b1 (lock, forbid rewrite)
//   no write                              -> lock holds previous value
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : REG_LOCK_PROC
  if (rst_n == 1'b0)
    lock                <= DFLT_VALUE;
  else if (wr_en == 1'b1)
  begin
    if (wdata == UNLOCK_VALUE)
      lock              <= 1'b0;
    else
      lock              <= 1'b1;
  end
end

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_REG_LOCK_ASSERT_ON
    `include "cbb_reg_lock_assert.sv"
  `endif
`endif

endmodule
`endif
// =====================================================================================================================
// Modified history
// ---------------------------------------------------------------------------------------------------------------------
// Version      | Date       | Designer     | Description
// V1.0         | 2026-09-06 | CBB Team     | Initial version
// V1.1         | 2026-09-07 | CBB Team     | Add [DATA_WIDTH-1:0] width to UNLOCK_VALUE for parametric sizing
// V1.2         | 2026-11-03 | CBB Team     | Header template alignment: copyright, designer, project tag and non-template fields
// =====================================================================================================================
