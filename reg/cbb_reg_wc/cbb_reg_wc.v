// =====================================================================================================================
// Copyright 2026 TeraSilicon, Inc.（特瑞思）
// SPDX-License-Identifier: Apache-2.0
// Designer     : CBB Team
// Project      : cbb
// Create Date  : 2026-07-23
// Description  : Write-1-to-clear (W1C) register: software writes 1 to clear a bit and 0 to keep it, with higher-priority hardware set for interrupt flag and per-bit status clearing.
// =====================================================================================================================
`ifndef CBB_REG_WC_V
`define CBB_REG_WC_V
module CBB_REG_WC
  #(
   parameter                                     DATA_WIDTH     = 32,                    // Register width (>=1)
   parameter       [DATA_WIDTH-1:0]              DFLT_VALUE     = {DATA_WIDTH{1'b0}}     // Default value
   )
   (
   input                                         clk,                          // Clock, rising edge
   input                                         rst_n,                        // Async reset (active low)
   input                                         hw_set,                       // HW set pulse (active high)
   input           [DATA_WIDTH-1:0]              hw_set_data,                  // HW set data
   input                                         wr_en,                        // Write enable (active high)
   input           [DATA_WIDTH-1:0]              wdata,                        // Write data (1=clear, 0=keep)
   output          [DATA_WIDTH-1:0]              rdata                         // Read data (combinational output)
   );

// ---------------------------------------------------------------------------------------------------------------------
// Constant Parameter
// ---------------------------------------------------------------------------------------------------------------------

// ---------------------------------------------------------------------------------------------------------------------
// Internal Signals
// ---------------------------------------------------------------------------------------------------------------------
reg                [DATA_WIDTH-1:0]              reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Main Logic: Register + Write-1-to-Clear (W1C, per-bit independent)
//   hw_set=1   -> reg_q <= hw_set_data (HW set priority)
//   else wr_en -> reg_q <= reg_q & ~wdata (write 1 clears, write 0 keeps)
//   Per-bit: wdata bit handled independently; ~wdata builds the "clear mask" —
//     wdata[i]=1 -> mask bit 0 -> reg_q[i] & 0 = 0 (bit cleared)
//     wdata[i]=0 -> mask bit 1 -> reg_q[i] & 1 = reg_q[i] (bit kept)
//   No carry/borrow per bit; synthesized as inverter + AND gate.
// ---------------------------------------------------------------------------------------------------------------------
always @(posedge clk or negedge rst_n)
begin : REG_WC_PROC
  if (rst_n == 1'b0)
    reg_q               <= DFLT_VALUE;
  else if (hw_set == 1'b1)
    reg_q               <= hw_set_data;
  else if (wr_en == 1'b1)
    reg_q               <= reg_q & ~wdata;
end

assign rdata            = reg_q;

// ---------------------------------------------------------------------------------------------------------------------
// Assertions
// ---------------------------------------------------------------------------------------------------------------------
`ifdef SOC_ASSERT_ON
  `ifdef CBB_REG_WC_ASSERT_ON
    `include "cbb_reg_wc_assert.sv"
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
